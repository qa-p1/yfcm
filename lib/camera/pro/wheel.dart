import 'dart:math';

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../colours.dart';

/// A wheel seen from its edge. It follows the finger, goes on with its speed, and comes to rest on a step. Each step is a
/// small knock.
class Wheel extends StatefulWidget {
  const Wheel({
    super.key,
    required this.label,
    required this.steps,
    required this.value,
    required this.says,
    required this.onChanged,
    this.long,
    this.held = true,
  });

  final String label;
  final List<double> steps;
  final double value;
  final String Function(double) says;
  final ValueChanged<double> onChanged;

  /// Whether a step has a long line and its number. Without it every third has one.
  final bool Function(int step)? long;

  /// The person holds it. Else it shows what the device does by itself.
  final bool held;

  /// Pixels from one step to the next.
  static const gap = 11.0;

  static int nearest(List<double> steps, double v) {
    var best = 0;
    for (var i = 1; i < steps.length; i++) {
      // Light goes in halves and doubles, so far below 1 the parts count.
      double off(double s) => s > 0 && v > 0 && steps.first > 0 ? (log(s / v)).abs() : (s - v).abs();
      if (off(steps[i]) < off(steps[best])) best = i;
    }
    return best;
  }

  @override
  State<Wheel> createState() => _WheelState();
}

class _WheelState extends State<Wheel> with SingleTickerProviderStateMixin {
  late final _at = AnimationController.unbounded(vsync: this, value: _want.toDouble());
  bool _turning = false;
  int _told = -1;
  bool _focus = false;

  int get _want => Wheel.nearest(widget.steps, widget.value);
  double get _last => widget.steps.length - 1;

  @override
  void initState() {
    super.initState();
    _told = _want;
    _at.addListener(_knock);
  }

  @override
  void didUpdateWidget(Wheel old) {
    super.didUpdateWidget(old);
    if (_turning || _at.isAnimating) return;
    final to = _want;
    if ((to - _at.value).abs() < 0.01) return;
    _told = to;
    if (context.yfCalm) {
      _at.value = to.toDouble();
    } else {
      _at.animateTo(to.toDouble(), duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  /// While a finger or its speed turns the wheel, each step it passes is told.
  void _knock() {
    if (!_turning) return;
    final now = _at.value.round().clamp(0, widget.steps.length - 1);
    if (now == _told) return;
    _told = now;
    HapticFeedback.selectionClick();
    widget.onChanged(widget.steps[now]);
  }

  void _step(int by) {
    final to = (_told + by).clamp(0, widget.steps.length - 1);
    if (to == _told) return;
    _told = to;
    HapticFeedback.selectionClick();
    widget.onChanged(widget.steps[to]);
    _at.animateTo(to.toDouble(), duration: const Duration(milliseconds: 120), curve: Curves.easeOut);
  }

  Future<void> _leave(double speed) async {
    // Where it would come to rest by itself, and from there the nearest step.
    final rest = FrictionSimulation(0.02, _at.value, -speed / Wheel.gap).finalX;
    final to = rest.roundToDouble().clamp(0.0, _last);
    await _at
        .animateWith(
          SpringSimulation(
            SpringDescription.withDampingRatio(mass: 1, stiffness: 120, ratio: 1),
            _at.value,
            to,
            -speed / Wheel.gap,
            tolerance: const Tolerance(distance: 0.005, velocity: 0.05),
          ),
        )
        .orCancel
        .catchError((Object _) {});
    if (!mounted || !_turning || _at.isAnimating) return;
    _at.value = to;
    _turning = false;
  }

  @override
  Widget build(BuildContext context) {
    final i = _want;
    String say(int i) => widget.says(widget.steps[i.clamp(0, widget.steps.length - 1)]);
    return Semantics(
      slider: true,
      container: true,
      label: YfWords.of(widget.label),
      value: YfWords.of(say(i)),
      increasedValue: say(i + 1),
      decreasedValue: say(i - 1),
      onIncrease: () => _step(1),
      onDecrease: () => _step(-1),
      excludeSemantics: true,
      child: FocusableActionDetector(
        onShowFocusHighlight: (f) => setState(() => _focus = f),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowRight): _Turn(1),
          SingleActivator(LogicalKeyboardKey.arrowLeft): _Turn(-1),
        },
        actions: {
          _Turn: CallbackAction<_Turn>(
            onInvoke: (t) {
              _step(t.by);
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragDown: (_) => _at.stop(),
          onHorizontalDragStart: (_) => _turning = true,
          onHorizontalDragUpdate: (d) {
            final to = _at.value - d.delta.dx / Wheel.gap;
            // Past its ends it gets heavy.
            final over = to < 0 || to > _last;
            _at.value = over ? _at.value - d.delta.dx / Wheel.gap * 0.25 : to;
          },
          onHorizontalDragEnd: (d) => _leave(d.primaryVelocity ?? 0),
          onHorizontalDragCancel: () => _leave(0),
          // A tap beside the middle turns it there.
          onTapUp: (d) {
            final by = ((d.localPosition.dx - context.size!.width / 2) / Wheel.gap).round();
            if (by != 0) _step(by.clamp(-6, 6));
          },
          child: Container(
            height: 34 + MediaQuery.textScalerOf(context).scale(13).clamp(13, 20),
            foregroundDecoration: _focus
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.yf.accentText, width: 2),
                  )
                : null,
            child: AnimatedBuilder(
              animation: _at,
              builder: (_, _) => CustomPaint(
                size: Size.infinite,
                painter: _WheelPainter(
                  at: _at.value,
                  steps: widget.steps,
                  says: widget.says,
                  long: widget.long ?? (i) => i % 3 == 0,
                  held: widget.held,
                  scale: MediaQuery.textScalerOf(context).scale(11).clamp(11, 16),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Turn extends Intent {
  const _Turn(this.by);
  final int by;
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter({
    required this.at,
    required this.steps,
    required this.says,
    required this.long,
    required this.held,
    required this.scale,
  });
  final double at;
  final List<double> steps;
  final String Function(double) says;
  final bool Function(int) long;
  final bool held;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.width / 2;
    // The edge of a wheel: lines come closer together and go dim towards its sides.
    final r = max(middle, 1.0);
    final far = (r / Wheel.gap * 1.4).ceil();
    final base = scale + 10;
    var free = -1e9;
    for (var i = max(0, at.floor() - far); i <= min(steps.length - 1, at.ceil() + far); i++) {
      final a = (i - at) * Wheel.gap / r;
      if (a.abs() >= pi / 2) continue;
      final x = middle + sin(a) * r;
      final near = cos(a);
      final big = long(i);
      canvas.drawLine(
        Offset(x, base + (big ? 0 : 5)),
        Offset(x, size.height - 4),
        Paint()
          ..color = CameraColours.ink.withValues(alpha: (big ? 0.95 : 0.5) * near * near)
          ..strokeWidth = big ? 1.5 : 1
          ..strokeCap = StrokeCap.round,
      );
      if (!big) continue;
      final p = TextPainter(
        text: TextSpan(
          text: says(steps[i]),
          style: YfType.small.copyWith(
            fontSize: scale,
            color: CameraColours.ink.withValues(alpha: near * near),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final left = x - p.width / 2;
      // Numbers never touch each other.
      if (left > free && near > 0.45) {
        p.paint(canvas, Offset(left, 2));
        free = left + p.width + 6;
      }
      p.dispose();
    }
    canvas.drawLine(
      Offset(middle, base - 4),
      Offset(middle, size.height - 1),
      Paint()
        ..color = held ? CameraColours.lamp : CameraColours.ink
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.at != at || old.held != held || old.steps != steps || old.scale != scale;
}
