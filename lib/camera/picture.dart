import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/capture/capture.dart';
import '../core/film/choices.dart' show readOn;
import '../core/film/films.dart';
import '../core/live.dart';
import '../core/modes.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';
import 'film/over.dart';
import 'film/reading_over.dart';
import 'grid.dart';
import 'helpers.dart';
import 'modes/long.dart';
import 'pro/points.dart';
import 'pro/pro_tools.dart' show apartSetting;
import 'pro/scopes.dart';
import 'prints.dart';

/// The live picture with everything that lies on it, and what fingers do on it.
class LiveArea extends ConsumerStatefulWidget {
  const LiveArea({super.key, required this.onUp, this.onSide, this.small = false});

  /// It stands small above an editor for a moment. Then it keeps the pixels that it has.
  final bool small;

  /// A pull upwards.
  final VoidCallback onUp;

  /// A swipe to the side: 1 to the next, -1 to the one before.
  final ValueChanged<int>? onSide;

  @override
  ConsumerState<LiveArea> createState() => _LiveAreaState();
}

enum _Doing { nothing, zoom, light, pull, square, circle }

class _LiveAreaState extends ConsumerState<LiveArea> {
  var _doing = _Doing.nothing;
  double _from = 1;
  Offset _way = Offset.zero;
  Size _size = Size.zero;

  Shooter get _shooter => ref.read(shooterProvider.notifier);

  (double, double) _place(Offset at) => ((at.dx / _size.width).clamp(0.0, 1.0), (at.dy / _size.height).clamp(0.0, 1.0));

  void _start(ScaleStartDetails d) {
    _way = Offset.zero;
    _from = ref.read(shooterProvider).zoom;
    _doing = d.pointerCount > 1 ? _Doing.zoom : _Doing.nothing;
    if (d.pointerCount == 1) {
      // A finger on one of the two places takes it along.
      final s = ref.read(shooterProvider), apart = ref.read(settingsProvider).pick(apartSetting);
      _doing = switch (apart ? pointUnder(d.localFocalPoint, _size, s) : null) {
        Point.square => _Doing.square,
        Point.circle => _Doing.circle,
        null => _doing,
      };
    }
  }

  void _move(ScaleUpdateDetails d) {
    if (d.pointerCount > 1 && _doing != _Doing.zoom) {
      _from = ref.read(shooterProvider).zoom / d.scale;
      _doing = _Doing.zoom;
    }
    if (_doing == _Doing.zoom) {
      if (d.pointerCount > 1) _shooter.zoom(_from * d.scale);
      return;
    }
    if (_doing == _Doing.square || _doing == _Doing.circle) {
      final to = _place(d.localFocalPoint);
      // The lens looks again for each place, so small steps are left out.
      final was = _doing == _Doing.square ? ref.read(shooterProvider).at : ref.read(shooterProvider).lightAt;
      if (was != null && (was.$1 - to.$1).abs() + (was.$2 - to.$2).abs() < 0.012) return;
      _doing == _Doing.square ? _shooter.focus(to) : _shooter.measure(to);
      return;
    }
    _way += d.focalPointDelta;
    if (_doing == _Doing.nothing && _way.distance > 12) {
      final box = ref.read(shooterProvider).at != null;
      _doing = box && _way.dy.abs() > _way.dx.abs() ? _Doing.light : _Doing.pull;
    }
    if (_doing == _Doing.light) {
      _shooter.light(ref.read(shooterProvider).ev - d.focalPointDelta.dy / _size.height * 6);
    }
  }

  void _end(ScaleEndDetails d) {
    if (_doing == _Doing.pull) {
      final v = d.velocity.pixelsPerSecond;
      if (_way.dy < -50 && _way.dy.abs() > _way.dx.abs()) widget.onUp();
      if (_way.dx.abs() > 50 && _way.dx.abs() > _way.dy.abs() && v.dx * _way.dx >= 0) {
        widget.onSide?.call(_way.dx < 0 ? 1 : -1);
      }
    }
    _doing = _Doing.nothing;
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(shooterProvider.select((s) => s.live));
    final runs = ref.watch(shooterProvider.select((s) => s.capture.runs));
    final grid = ref.setting(gridSetting);
    final level = ref.setting(levelSetting) && ref.watch(shooterProvider.select((s) => s.canTilt));
    return LayoutBuilder(
      builder: (context, box) {
        _size = box.biggest;
        final sharp = _size.width * MediaQuery.devicePixelRatioOf(context);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !widget.small) _shooter.sharpFor(sharp);
        });
        return Listener(
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) {
              _shooter.zoom(ref.read(shooterProvider).zoom * (1 - e.scrollDelta.dy / 800));
            }
          },
          child: Semantics(
            label: YfWords.of('Live picture'),
            hint: YfWords.of('Tap for focus and light. Pull up for the controls.'),
            image: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: runs
                  ? (d) {
                      HapticFeedback.selectionClick();
                      final at = _place(d.localPosition);
                      _shooter.focus(at);
                      if (ref.read(settingsProvider).pick(apartSetting)) {
                        if (ref.read(shooterProvider).lightAt == null) _shooter.measure(besideOf(at));
                      } else if (ref.read(shooterProvider).lightAt != null) {
                        _shooter.measure(null);
                      }
                    }
                  : null,
              onLongPressStart: runs
                  ? (d) {
                      HapticFeedback.mediumImpact();
                      _shooter.focus(_place(d.localPosition), lock: true);
                    }
                  : null,
              onScaleStart: _start,
              onScaleUpdate: _move,
              onScaleEnd: _end,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: CameraColours.ground,
                    child: live == null
                        ? null
                        : AnimatedOpacity(opacity: runs ? 1 : 0.35, duration: pace(context), child: LiveView(live)),
                  ),
                  const HelpLayer(),
                  if (!widget.small) const ScopeLayer(),
                  if (grid != 'off') IgnorePointer(child: CustomPaint(painter: GridPainter(grid))),
                  if (level && runs) const IgnorePointer(child: _Level()),
                  const IgnorePointer(child: BurstCount()),
                  // A film that came out of a held shutter, in a mode that takes photos.
                  if (!ref.watch(modeProvider).films && ref.watch(filmingProvider))
                    const IgnorePointer(child: FilmOver()),
                  if (runs && !widget.small)
                    if (ref.watch(modeProvider).over case final over?)
                      IgnorePointer(key: ValueKey(ref.watch(modeProvider).id), child: over(context)),
                  if (runs) const LightCircle(),
                  if (runs && !widget.small && ref.watch(finderProvider).film && ref.setting(readOn))
                    const ReadingOver(),
                  if (runs) const BothCorner(),
                  if (runs && !widget.small) const NightOver(),
                  if (runs) const _FocusBox(),
                  if (runs) const LockWords(),
                  const IgnorePointer(child: _Blink()),
                  const IgnorePointer(child: _Countdown()),
                  if (!widget.small) ...const [BesideLayer(), PrintsLayer()],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Level extends ConsumerStatefulWidget {
  const _Level();
  @override
  ConsumerState<_Level> createState() => _LevelState();
}

class _LevelState extends ConsumerState<_Level> {
  StreamSubscription<double>? _tilt;
  final _degrees = ValueNotifier<double>(0);
  bool _straight = false;

  @override
  void initState() {
    super.initState();
    _tilt = ref.read(captureProvider).tilt.listen((d) {
      // Calm it a little, and let it stay straight until the hand really moves.
      final now = _degrees.value + (d - _degrees.value) * 0.35;
      final straight = now.abs() < (_straight ? 1.0 : 0.5);
      if (straight && !_straight) HapticFeedback.selectionClick();
      _straight = straight;
      _degrees.value = now;
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    unawaited(_tilt?.cancel());
    _degrees.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _degrees,
    builder: (_, d, _) => CustomPaint(painter: LevelPainter(_straight ? 0 : d, straight: _straight)),
  );
}

/// The box where a finger asked for focus, with the sun beside it.
class _FocusBox extends ConsumerWidget {
  const _FocusBox();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(shooterProvider.select((s) => (at: s.at, ev: s.ev, locked: s.locked)));
    final at = s.at;
    if (at == null) return const SizedBox();
    return LayoutBuilder(
      builder: (context, box) {
        const size = 76.0;
        final x = (at.$1 * box.maxWidth).clamp(size / 2, box.maxWidth - size / 2);
        final y = (at.$2 * box.maxHeight).clamp(size / 2, box.maxHeight - size / 2);
        final right = x + size / 2 + 34 < box.maxWidth;
        return IgnorePointer(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: x - size / 2,
                top: y - size / 2,
                child: TweenAnimationBuilder(
                  key: ValueKey(at),
                  tween: Tween<double>(begin: context.yfCalm ? 1 : 1.35, end: 1),
                  duration: pace(context, 260),
                  curve: YfMotion.curve,
                  builder: (_, v, child) => Transform.scale(scale: v, child: child),
                  child: const CustomPaint(size: Size.square(size), painter: _BoxPainter()),
                ),
              ),
              Positioned(
                left: right ? x + size / 2 + 6 : x - size / 2 - 30,
                top: y - 60,
                height: 120,
                width: 24,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (s.ev != 0) Container(width: 1, color: CameraColours.lamp),
                    Align(
                      alignment: Alignment(0, -s.ev / 3),
                      child: const Icon(Ph.sun, size: 24, color: CameraColours.lamp),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BoxPainter extends CustomPainter {
  const _BoxPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = CameraColours.lamp
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final box = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4));
    // A soft shadow, so that it can be seen on a yellow wall.
    canvas
      ..drawRRect(
        box,
        Paint()
          ..color = CameraColours.shade
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      )
      ..drawRRect(box, paint);
    final c = size.center(Offset.zero);
    for (final (from, by) in [
      (Offset(c.dx, 0), const Offset(0, 6)),
      (Offset(c.dx, size.height), const Offset(0, -6)),
      (Offset(0, c.dy), const Offset(6, 0)),
      (Offset(size.width, c.dy), const Offset(-6, 0)),
    ]) {
      canvas.drawLine(from, from + by, paint);
    }
  }

  @override
  bool shouldRepaint(_BoxPainter old) => false;
}

/// The picture goes dark for a moment with each photo.
class _Blink extends ConsumerStatefulWidget {
  const _Blink();
  @override
  ConsumerState<_Blink> createState() => _BlinkState();
}

class _BlinkState extends ConsumerState<_Blink> with SingleTickerProviderStateMixin {
  late final _dark = AnimationController(vsync: this, duration: const Duration(milliseconds: 160));

  @override
  void dispose() {
    _dark.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(shooterProvider.select((s) => s.presses), (_, _) {
      _dark.value = 1;
      unawaited(_dark.reverse());
    });
    return FadeTransition(
      opacity: _dark,
      child: const ColoredBox(color: CameraColours.ground),
    );
  }
}

class _Countdown extends ConsumerWidget {
  const _Countdown();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(shooterProvider.select((s) => s.countdown));
    if (n == 0) return const SizedBox();
    final turned = ref.watch(shooterProvider.select((s) => s.capture.turned));
    return Center(
      child: Turned(
        quarters: turned,
        child: AnimatedSwitcher(
          duration: pace(context, 240),
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: context.yfCalm
                ? child
                : SlideTransition(
                    position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(a),
                    child: child,
                  ),
          ),
          child: YfText(
            '$n',
            key: ValueKey(n),
            semanticsLabel: '$n seconds',
            textScaler: TextScaler.noScaling,
            style: YfType.big.copyWith(
              fontSize: 132,
              color: CameraColours.ink,
              shadows: const [Shadow(color: CameraColours.shade, blurRadius: 24)],
            ),
          ),
        ),
      ),
    );
  }
}

/// Says in plain words why there is no picture, and what helps.
class NoPicture extends ConsumerWidget {
  const NoPicture({super.key, required this.status, required this.settings});
  final CaptureStatus status;
  final VoidCallback settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (what, out, button, does) = switch (status) {
      CaptureStatus.refused => (
        'yfcm may not use the camera.',
        'Allow it in the settings. Pictures stay on this device.',
        'Open settings',
        settings,
      ),
      CaptureStatus.limited => (
        'The camera is locked on this device.',
        'Screen time or a rule of your company keeps it closed.',
        null,
        null,
      ),
      CaptureStatus.taken => (
        'Another app is using the camera.',
        'Close it, then try again.',
        'Try again',
        ref.read(shooterProvider.notifier).open,
      ),
      CaptureStatus.missing => (
        'No camera was found.',
        'Connect one, then try again.',
        'Try again',
        ref.read(shooterProvider.notifier).open,
      ),
      _ => ('The camera did not start.', 'Try again.', 'Try again', ref.read(shooterProvider.notifier).open),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Ph.cameraSlash, size: 40, color: CameraColours.inkSoft),
            const SizedBox(height: 16),
            YfText(
              what,
              textAlign: TextAlign.center,
              style: YfType.title.copyWith(color: CameraColours.ink),
            ),
            const SizedBox(height: 6),
            YfText(
              out,
              textAlign: TextAlign.center,
              style: YfType.body.copyWith(color: CameraColours.inkSoft),
            ),
            if (button != null) ...[const SizedBox(height: 20), YfPrimaryButton(label: button, onTap: () => does!())],
          ],
        ),
      ),
    );
  }
}
