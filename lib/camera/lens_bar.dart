import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/film/films.dart';
import '../core/shooter.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';

/// `.5`, `1`, `1.4`, `5`: short, as on the lens buttons.
String zoomWords(double z) {
  final s = z < 9.95 ? z.toStringAsFixed(1) : z.toStringAsFixed(0);
  return (s.endsWith('.0') ? s.substring(0, s.length - 2) : s).replaceFirst(RegExp('^0'), '');
}

/// The steps that have a button: every lens, and twice where the middle of the sensor gives a clean one.
List<double> lensSteps(Shooting s) {
  final own = {for (final l in s.here) l.factor}.toList()..sort();
  if (own.isEmpty) return const [];
  if (own.contains(1) && !own.any((f) => f > 1 && f < 2.5) && s.most >= 2) own.add(2);
  return own..sort();
}

/// The capsule at the lower edge of the picture. Holding it, or pulling it to the side, opens the round dial.
class LensBar extends ConsumerStatefulWidget {
  const LensBar({super.key});

  @override
  ConsumerState<LensBar> createState() => _LensBarState();
}

class _LensBarState extends ConsumerState<LensBar> {
  bool _dial = false;
  Timer? _away;
  double _pulled = 0;
  double _from = 1;
  int _focal = 0;

  /// Pixels under the finger for twice the zoom.
  static const _octave = 118.0;

  Shooter get _shooter => ref.read(shooterProvider.notifier);

  @override
  void dispose() {
    _away?.cancel();
    super.dispose();
  }

  void _open() {
    _away?.cancel();
    if (ref.read(filmingProvider)) ref.read(filmsProvider.notifier).stopGlide();
    _from = ref.read(shooterProvider).zoom;
    _pulled = 0;
    if (!_dial) setState(() => _dial = true);
  }

  void _pull(double dx) {
    _pulled -= dx;
    _shooter.zoom(_from * pow(2, _pulled / _octave));
    final s = ref.read(shooterProvider);
    // A small knock at each real focal length.
    final near = focalsOf(s).where((f) => (s.zoom * _base(s) / f - 1).abs() < 0.02).firstOrNull ?? 0;
    if (near != 0 && near != _focal) HapticFeedback.selectionClick();
    _focal = near;
  }

  void _leave() {
    _away?.cancel();
    _away = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _dial = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(shooterProvider.select((s) => (lenses: s.here, zoom: s.zoom, turned: s.capture.turned)));
    final now = ref.read(shooterProvider);
    final steps = lensSteps(now);
    if (steps.isEmpty) return const SizedBox();
    // The button of the lens in use is the last one that is not above the zoom.
    final here = steps.lastWhere((f) => f <= s.zoom + 0.005, orElse: () => steps.first);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: YfWords.of('Zoom'),
      onLongPress: _open,
      child: GestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onLongPressStart: (_) {
          HapticFeedback.mediumImpact();
          _open();
        },
        // It tells the whole way since the start, so take off what was done.
        onLongPressMoveUpdate: (d) => _pull(d.localOffsetFromOrigin.dx + _pulled),
        onLongPressEnd: (_) => _leave(),
        onHorizontalDragStart: (_) => _open(),
        onHorizontalDragUpdate: (d) => _pull(d.delta.dx),
        onHorizontalDragEnd: (_) => _leave(),
        child: AnimatedSwitcher(
          duration: pace(context, 200),
          layoutBuilder: (now, before) => Stack(alignment: Alignment.bottomCenter, children: [...before, ?now]),
          child: _dial
              ? const ZoomDial(key: ValueKey('dial'))
              : Padding(
                  key: const ValueKey('bar'),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Glass(
                    radius: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final f in steps)
                          Tap(
                            label: 'Zoom ${zoomWords(f)}',
                            selected: f == here,
                            tip: false,
                            onTap: () => ref.read(filmingProvider)
                                ? ref.read(filmsProvider.notifier).glide(f)
                                : _shooter.zoom(f),
                            child: AnimatedContainer(
                              duration: pace(context, 200),
                              curve: YfMotion.curve,
                              width: f == here ? 40 : 32,
                              height: f == here ? 40 : 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: f == here ? CameraColours.shade : CameraColours.clear,
                              ),
                              child: Turned(
                                quarters: s.turned,
                                child: YfText(
                                  f == here ? '${zoomWords(s.zoom)}×' : zoomWords(f),
                                  textScaler: TextScaler.noScaling,
                                  style: YfType.small.copyWith(
                                    color: f == here ? CameraColours.lamp : CameraColours.ink,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

double _base(Shooting s) {
  final usual = s.here.where((l) => l.factor == 1).firstOrNull ?? s.here.firstOrNull;
  return usual == null ? 24 : usual.focal35 / usual.factor;
}

/// The focal lengths on the dial that this side of the device reaches.
List<int> focalsOf(Shooting s) => [
  for (final f in const [13, 24, 28, 35, 50, 77, 120, 200, 300])
    if (f / _base(s) >= s.least * 0.97 && f / _base(s) <= s.most * 1.01) f,
];

/// A round dial with real focal lengths. The lens bar turns it.
class ZoomDial extends ConsumerWidget {
  const ZoomDial({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(shooterProvider.select((s) => s.zoom));
    final s = ref.read(shooterProvider);
    final style = YfType.small;
    return Semantics(
      slider: true,
      label: YfWords.of('Zoom'),
      value: YfWords.of('${zoomWords(s.zoom)} times, ${(s.zoom * _base(s)).round()} millimetres'),
      child: ClipRect(
        child: SizedBox(
          height: 118,
          width: double.infinity,
          child: CustomPaint(
            painter: _DialPainter(
              zoom: s.zoom,
              base: _base(s),
              least: s.least,
              most: s.most,
              focals: focalsOf(s),
              style: style,
            ),
          ),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.zoom,
    required this.base,
    required this.least,
    required this.most,
    required this.focals,
    required this.style,
  });
  final double zoom;
  final double base;
  final double least;
  final double most;
  final List<int> focals;
  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final r = max(size.width * 0.56, 190.0);
    final c = Offset(size.width / 2, r + 4);
    canvas.drawCircle(c, r, Paint()..color = CameraColours.shade);
    // One doubling is as far around the dial as it is under the finger.
    final octave = _LensBarState._octave / r;
    double angle(double z) => log(z / zoom) / ln2 * octave;
    void tick(double z, double long, Color colour, double wide) {
      final a = angle(z);
      if (a.abs() > 1.1) return;
      final way = Offset(sin(a), -cos(a));
      canvas.drawLine(
        c + way * (r - 8),
        c + way * (r - 8 - long),
        Paint()
          ..color = colour
          ..strokeWidth = wide
          ..strokeCap = StrokeCap.round,
      );
    }

    // Ten small steps for each doubling.
    final first = (log(least) / ln2 * 10).ceil(), last = (log(most) / ln2 * 10).floor();
    for (var i = first; i <= last; i++) {
      tick(pow(2, i / 10).toDouble(), 6, CameraColours.line, 1);
    }
    void write(String text, Offset at, double turn, Color colour, {double? size}) {
      final p = TextPainter(
        text: TextSpan(
          text: text,
          style: style.copyWith(color: colour, fontSize: size),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(turn);
      p.paint(canvas, Offset(-p.width / 2, -p.height / 2));
      canvas.restore();
      p.dispose();
    }

    for (final f in focals) {
      final z = f / base, a = angle(z);
      if (a.abs() > 1.1) continue;
      tick(z, 12, CameraColours.ink, 1.6);
      // Under the needle the words stand larger, in the middle.
      if (a.abs() > 0.13) write('$f', c + Offset(sin(a), -cos(a)) * (r - 34), a, CameraColours.inkSoft);
    }
    canvas.drawLine(
      c - Offset(0, r - 4),
      c - Offset(0, r - 24),
      Paint()
        ..color = CameraColours.lamp
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    write('${zoomWords(zoom)}×', c - Offset(0, r - 46), 0, CameraColours.lamp, size: 19);
    write('${(zoom * base).round()} mm', c - Offset(0, r - 68), 0, CameraColours.ink);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.zoom != zoom || old.least != least || old.most != most;
}
