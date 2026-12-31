import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/look/pieces.dart';
import '../core/paper.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';
import 'layouts.dart';

/// Papers to choose from, and any other colour with three sliders.
class ColourRow extends StatefulWidget {
  const ColourRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.colours = Paper.papers,
    this.first,
  });
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final Map<String, String> colours;

  /// The word for no colour, or null when there is always one.
  final String? first;

  @override
  State<ColourRow> createState() => _ColourRowState();
}

String hexOf(Color c) =>
    '#${[c.r, c.g, c.b].map((v) => (v * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0')).join()}';

class _ColourRowState extends State<ColourRow> {
  /// Kept here, because black has no hue.
  HSVColor? _mix;

  void _put(HSVColor c) {
    setState(() => _mix = c);
    widget.onChanged(hexOf(c.toColor()));
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    final own = v != null && !widget.colours.containsKey(v);
    final mix = _mix;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Dots(
                label: widget.label,
                colours: {if (own) v: ('Your own', Paper.read(v)), ...Dots.of(widget.colours)},
                selected: v,
                first: widget.first,
                onTap: (c) {
                  setState(() => _mix = null);
                  widget.onChanged(c);
                },
              ),
            ),
            Tap(
              label: '${widget.label}, your own colour',
              selected: mix != null,
              onTap: () => setState(() => _mix = mix != null ? null : HSVColor.fromColor(Paper.read(v ?? '#e2684a'))),
              child: Icon(Ph.eyedropper, size: 20, color: mix != null ? context.yf.accentText : context.yf.ink),
            ),
          ],
        ),
        if (mix != null) ...[
          Rail(
            label: 'Hue',
            value: mix.hue,
            max: 360,
            usual: 0,
            says: (v) => '${v.round()}',
            colours: [for (var h = 0; h <= 360; h += 45) HSVColor.fromAHSV(1, h % 360, 0.8, 0.95).toColor()],
            onChanged: (h) => _put(mix.withHue(h % 360)),
          ),
          Rail(
            label: 'Strength',
            value: mix.saturation,
            colours: [mix.withSaturation(0).toColor(), mix.withSaturation(1).toColor()],
            onChanged: (s) => _put(mix.withSaturation(s)),
          ),
          Rail(
            label: 'Light',
            value: mix.value,
            usual: 1,
            colours: [Paper.black, mix.withValue(1).toColor()],
            onChanged: (l) => _put(mix.withValue(l)),
          ),
        ],
      ],
    );
  }
}

/// A round button with a word, for what a tool can do.
class DoChip extends StatelessWidget {
  const DoChip(this.icon, this.word, this.onTap, {super.key, this.label, this.on = false});
  final IconData icon;
  final String word;
  final String? label;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final ink = onTap == null
        ? p.inkFaint
        : on
        ? p.accentText
        : p.ink;
    return Tap(
      label: label ?? word,
      round: 14,
      tip: false,
      selected: on ? true : null,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: on ? p.accentSoft : p.ink.withValues(alpha: 0.08),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Icon(icon, size: 18, color: ink),
            Flexible(
              child: YfText(word, style: YfType.strong.copyWith(color: ink)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A layout as a small drawing.
class LayoutThumb extends StatelessWidget {
  const LayoutThumb(this.layout, {super.key, required this.ratio, required this.on, required this.onTap, this.name});
  final Layout layout;
  final double ratio;
  final bool on;
  final VoidCallback onTap;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final size = applyBoxFit(BoxFit.contain, Size(ratio, 1), const Size(48, 52)).destination;
    return Tap(
      label: name ?? 'Layout ${layout.id.split('-').last}, for ${layout.count}',
      selected: on,
      round: 12,
      tip: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: pace(context, 160),
        width: 60,
        height: 64,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: on ? p.accentSoft : p.ink.withValues(alpha: 0.06),
          border: Border.all(color: on ? p.accent : p.accent.withValues(alpha: 0), width: 2),
        ),
        child: CustomPaint(size: size, painter: _ThumbPainter(layout, on ? p.accentText : p.inkSoft, p.surface)),
      ),
    );
  }
}

class _ThumbPainter extends CustomPainter {
  const _ThumbPainter(this.layout, this.ink, this.ground);
  final Layout layout;
  final Color ink;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = ink;
    final rim = Paint()
      ..color = ground
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final w in layout.panes) {
      final r = Rect.fromLTWH(
        w.box.left * size.width,
        w.box.top * size.height,
        w.box.width * size.width,
        w.box.height * size.height,
      );
      final path = Path();
      switch (w.shape) {
        case 'print':
          final wide = w.box.width * size.shortestSide;
          canvas
            ..save()
            ..translate(w.box.center.dx * size.width, w.box.center.dy * size.height)
            ..rotate(w.turn * 0.0174533)
            ..drawRect(Rect.fromCenter(center: Offset.zero, width: wide, height: wide * 1.22), fill)
            ..drawRect(Rect.fromCenter(center: Offset.zero, width: wide, height: wide * 1.22), rim)
            ..restore();
          continue;
        case 'points':
          path.addPolygon([for (final c in w.corners!) Offset(c.dx * size.width, c.dy * size.height)], true);
        case 'oval':
          path.addOval(w.over ? Rect.fromLTWH(r.left, r.top, r.shortestSide, r.shortestSide) : r.deflate(1));
        case 'arch':
          path.addRRect(
            RRect.fromRectAndCorners(
              r.deflate(1),
              topLeft: Radius.circular(r.width / 2),
              topRight: Radius.circular(r.width / 2),
            ),
          );
        case 'heart':
          double x(double v) => r.left + v / 100 * r.width;
          double y(double v) => r.top + v / 100 * r.height;
          path
            ..moveTo(x(50), y(98))
            ..cubicTo(x(10), y(66), x(2), y(48), x(2), y(28))
            ..cubicTo(x(2), y(-2), x(42), y(-6), x(50), y(18))
            ..cubicTo(x(58), y(-6), x(98), y(-2), x(98), y(28))
            ..cubicTo(x(98), y(48), x(90), y(66), x(50), y(98));
        default:
          path.addRect(r);
      }
      canvas
        ..drawPath(path, fill)
        ..drawPath(path, rim);
    }
  }

  @override
  bool shouldRepaint(_ThumbPainter old) => old.layout != layout || old.ink != ink || old.ground != ground;
}
