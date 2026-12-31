import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/burst.dart';
import '../core/film/films.dart';
import '../core/modes.dart';
import '../core/capture/pro.dart';
import '../core/pro/by_hand.dart';
import '../core/pro/steady.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/shots.dart';
import 'colours.dart';
import 'shutter_row.dart' show ShutterRing;

/// What a finger on the shutter is doing after the first moment.
enum Held { no, films, burst }

class HeldNow extends Notifier<({Held how, double way})> {
  static const _none = (how: Held.no, way: 0.0);
  @override
  ({Held how, double way}) build() => _none;

  /// `way` goes from 0 to 1 while the finger slides to the lock.
  void put(Held how, [double way = 0]) => state = (how: how, way: way);
  void end() => state = _none;
}

final heldProvider = NotifierProvider<HeldNow, ({Held how, double way})>(HeldNow.new);

/// The shutter. A photo is taken when the finger lands. Held, it films as long as the finger stays; slid to the right, it
/// goes on filming without the finger; slid to the left, it takes one photo after the other.
class Shutter extends ConsumerStatefulWidget {
  const Shutter({super.key, this.size = 76, this.axis = Axis.horizontal});
  final double size;

  /// How the row runs that it stands in. The finger slides along it.
  final Axis axis;

  /// How long a finger rests before it films, and how far the lock is.
  static const rest = Duration(milliseconds: 380);
  static const far = 72.0;

  @override
  ConsumerState<Shutter> createState() => _ShutterState();
}

class _ShutterState extends ConsumerState<Shutter> {
  bool _down = false;
  Offset _from = Offset.zero;
  Timer? _rest;

  /// The photo of the moment when the finger landed. A film or a burst takes its place.
  Future<Shot?>? _landed;
  Future<void>? _begins;

  Shooter get _shooter => ref.read(shooterProvider.notifier);
  HeldNow get _held => ref.read(heldProvider.notifier);

  @override
  void dispose() {
    _rest?.cancel();
    super.dispose();
  }

  void _press() {
    HapticFeedback.mediumImpact();
    _shooter.press();
  }

  /// Only one photo at once can become something else. A timer, or a mode with a shutter of its own, stays as it is.
  bool get _canHold {
    final s = ref.read(settingsProvider);
    return ref.read(modeProvider).press == null &&
        s.pick(timerSetting) == 0 &&
        !steadies(s) &&
        ref.read(askProvider).kind != PhotoKind.night &&
        !ref.read(runProvider).busy &&
        ref.read(shooterProvider).countdown == 0;
  }

  void _land(PointerDownEvent e) {
    setState(() => _down = true);
    if (!_canHold) return _press();
    HapticFeedback.mediumImpact();
    _from = e.position;
    _landed = _shooter.shoot();
    _rest = Timer(Shutter.rest, _film);
  }

  double _way(Offset at) => widget.axis == Axis.horizontal ? at.dx - _from.dx : at.dy - _from.dy;

  void _move(PointerMoveEvent e) {
    if (_landed == null) return;
    final way = _way(e.position);
    switch (ref.read(heldProvider).how) {
      case Held.no when way < -28:
        _rest?.cancel();
        _burst();
      case Held.films:
        final part = (way / Shutter.far).clamp(0.0, 1.0);
        if (part == 1 && ref.read(heldProvider).way < 1) unawaited(HapticFeedback.mediumImpact());
        _held.put(Held.films, part);
      default:
    }
  }

  /// What the landing finger took is not wanted when more comes of it.
  Future<void> _drop() async {
    final shot = await _landed;
    if (shot != null && mounted) await ref.read(shotsProvider.notifier).remove([shot]);
  }

  void _film() {
    HapticFeedback.heavyImpact();
    _held.put(Held.films);
    final films = ref.read(filmsProvider.notifier);
    _begins = films.begin().then((_) {
      if (mounted && ref.read(filmingProvider)) unawaited(_drop());
    });
  }

  void _burst() {
    HapticFeedback.heavyImpact();
    _held.put(Held.burst);
    unawaited(ref.read(burstProvider.notifier).begin());
    unawaited(_drop());
  }

  void _lift(PointerEvent _) {
    setState(() => _down = false);
    _rest?.cancel();
    if (_landed == null) return;
    _landed = null;
    final held = ref.read(heldProvider);
    _held.end();
    if (held.how == Held.burst) return unawaited(ref.read(burstProvider.notifier).end());
    // Slid to the lock, it goes on until somebody stops it.
    if (held.how != Held.films || held.way == 1) return;
    unawaited(_begins?.then((_) => ref.read(filmsProvider.notifier).end()));
  }

  @override
  Widget build(BuildContext context) {
    final can = ref.watch(shooterProvider.select((s) => s.capture.runs));
    final counting = ref.watch(shooterProvider.select((s) => s.countdown > 0));
    final run = ref.watch(runProvider);
    final mode = ref.watch(modeProvider);
    final (:how, :way) = ref.watch(heldProvider);
    final closing = ref.watch(filmsProvider.select((f) => f.closing));
    final films = mode.films || run.busy && ref.watch(filmingProvider);
    // A square says that the next press ends what is on its way.
    final stops = (counting || run.busy && run.ends) && how == Held.no;
    final wide = stops ? 28.0 : widget.size - (_down ? 20 : 14);
    return Semantics(
      container: true,
      button: true,
      enabled: can && !closing,
      label: YfWords.of(
        counting
            ? 'Stop the timer'
            : run.busy && !run.ends
            ? 'Hold still'
            : _says(mode, run, films),
      ),
      onTap: can ? _press : null,
      child: Listener(
        // The photo is taken when the finger lands, not when it leaves.
        onPointerDown: can && !closing ? _land : null,
        onPointerMove: _move,
        onPointerUp: _lift,
        onPointerCancel: _lift,
        child: CustomPaint(
          foregroundPainter: ShutterRing(run),
          child: SizedBox.square(
            dimension: widget.size,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: can ? CameraColours.ink : CameraColours.line, width: 4),
              ),
              child: Transform.translate(
                offset: how != Held.films
                    ? Offset.zero
                    : widget.axis == Axis.horizontal
                    ? Offset(way * Shutter.far, 0)
                    : Offset(0, way * Shutter.far),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 110),
                    curve: Curves.easeOut,
                    width: wide,
                    height: wide,
                    decoration: BoxDecoration(
                      color: !can || closing
                          ? CameraColours.line
                          : films
                          ? CameraColours.record
                          : CameraColours.ink,
                      borderRadius: BorderRadius.circular(stops ? 6 : widget.size / 2),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _says(ShootMode mode, ModeRun run, bool films) {
    if (!mode.films && films) return 'Stop filming';
    return mode.says?.call(run) ?? 'Take a photo';
  }
}
