import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// A slider with its name and number. It starts from its usual value, which is the middle for things that go both ways,
/// holds on to it for a moment when a finger passes, and goes back there with two taps.
class Rail extends StatefulWidget {
  const Rail({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onEnd,
    this.usual = 0,
    this.min = 0,
    this.max = 1,
    this.says,
    this.colours,
  });

  final String label;
  final double value;
  final ValueChanged<double>? onChanged;

  /// The finger left. For work that is too much to do on the way.
  final ValueChanged<double>? onEnd;
  final double usual;
  final double min;
  final double max;
  final String Function(double)? says;

  /// Colours along the rail, for warmth, tint and hues.
  final List<Color>? colours;

  @override
  State<Rail> createState() => _RailState();
}

class _RailState extends State<Rail> {
  double _raw = 0;
  bool _focus = false;

  double get _span => widget.max - widget.min;
  double _part(double v) => ((v - widget.min) / _span).clamp(0.0, 1.0);

  String _say(double v) => widget.says?.call(v) ?? '${(v * 100).round()}';

  void _put(double v) {
    var to = v.clamp(widget.min, widget.max).toDouble();
    if ((to - widget.usual).abs() < _span * 0.018) to = widget.usual;
    if (to == widget.value) return;
    if (to == widget.usual) HapticFeedback.selectionClick();
    widget.onChanged!(to);
  }

  void _step(int by) {
    _put(widget.value + by * _span / 40);
    widget.onEnd?.call(widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final can = widget.onChanged != null;
    final v = widget.value;
    return Semantics(
      slider: true,
      container: true,
      enabled: can,
      label: YfWords.of(widget.label),
      value: YfWords.of(_say(v)),
      increasedValue: _say((v + _span / 40).clamp(widget.min, widget.max).toDouble()),
      decreasedValue: _say((v - _span / 40).clamp(widget.min, widget.max).toDouble()),
      onIncrease: can ? () => _step(1) : null,
      onDecrease: can ? () => _step(-1) : null,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: can,
        onShowFocusHighlight: (f) => setState(() => _focus = f),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowRight): _StepIntent(1),
          SingleActivator(LogicalKeyboardKey.arrowLeft): _StepIntent(-1),
        },
        actions: {
          _StepIntent: CallbackAction<_StepIntent>(
            onInvoke: (i) {
              _step(i.by);
              return null;
            },
          ),
        },
        child: LayoutBuilder(
          builder: (context, box) {
            const edge = 12.0;
            final wide = box.maxWidth - edge * 2;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: can
                  ? () {
                      HapticFeedback.selectionClick();
                      widget.onChanged!(widget.usual);
                      widget.onEnd?.call(widget.usual);
                    }
                  : null,
              onHorizontalDragStart: can ? (_) => _raw = v : null,
              onHorizontalDragUpdate: can ? (d) => _put(_raw += d.delta.dx / wide * _span) : null,
              onHorizontalDragEnd: can ? (_) => widget.onEnd?.call(widget.value) : null,
              child: SizedBox(
                // Large words need more room.
                height: 34 + MediaQuery.textScalerOf(context).scale(18),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: YfText(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: YfType.caption.copyWith(color: _focus ? p.accentText : p.ink),
                          ),
                        ),
                        YfText(
                          _say(v),
                          style: YfType.numberSmall.copyWith(color: v == widget.usual ? p.inkSoft : p.accentText),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    CustomPaint(
                      size: Size(box.maxWidth, 22),
                      painter: _RailPainter(
                        at: _part(v),
                        from: _part(widget.usual),
                        line: p.ink.withValues(alpha: 0.18),
                        fill: p.accent,
                        knob: can ? p.ink : p.inkFaint,
                        colours: widget.colours,
                        edge: edge,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _StepIntent extends Intent {
  const _StepIntent(this.by);
  final int by;
}

class _RailPainter extends CustomPainter {
  const _RailPainter({
    required this.at,
    required this.from,
    required this.line,
    required this.fill,
    required this.knob,
    required this.edge,
    this.colours,
  });
  final double at;
  final double from;
  final Color line;
  final Color fill;
  final Color knob;
  final double edge;
  final List<Color>? colours;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    double x(double part) => edge + (size.width - edge * 2) * part;
    final all = RRect.fromLTRBR(edge, y - 2, size.width - edge, y + 2, const Radius.circular(2));
    if (colours case final c?) {
      canvas.drawRRect(all, Paint()..shader = LinearGradient(colors: c).createShader(all.outerRect));
    } else {
      canvas
        ..drawRRect(all, Paint()..color = line)
        ..drawRRect(
          RRect.fromLTRBR(x(at < from ? at : from), y - 2, x(at < from ? from : at), y + 2, const Radius.circular(2)),
          Paint()..color = fill,
        );
    }
    if (from > 0 && from < 1) canvas.drawCircle(Offset(x(from), y), 3, Paint()..color = line.withValues(alpha: 0.6));
    canvas.drawCircle(Offset(x(at), y), 9, Paint()..color = knob);
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.at != at || old.from != from || old.line != line || old.fill != fill || old.knob != knob;
}
