import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/depth.dart';
import '../../core/look/extras.dart';
import '../../core/paper.dart';
import '../../core/recipe.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/rail.dart';
import '../stage.dart';
import 'colour_tools.dart' show Hint;
import 'knobs.dart';

/// What a finger does on the photo while the portrait tool is open.
enum PortraitHand {
  /// A tap says who is sharp.
  focus('Focus', Ph.crosshairSimple),

  /// It paints what stands in front.
  near('Near', Ph.paintBrush),

  /// It paints what belongs to the ground behind.
  far('Far', Ph.eraser);

  const PortraitHand(this.word, this.icon);
  final String word;
  final IconData icon;
}

/// Blur, its shape and the ground behind, for any photo. Where the camera knew nothing of depth, an oval and a brush say it.
class PortraitTool extends StatelessWidget {
  const PortraitTool({
    super.key,
    required this.recipe,
    required this.hand,
    required this.size,
    required this.busy,
    required this.onHand,
    required this.onSize,
    required this.onPart,
    required this.onMarks,
    required this.onAway,
  });
  final Recipe recipe;
  final PortraitHand hand;

  /// Radius of the brush in parts of the long side.
  final double size;
  final bool busy;
  final ValueChanged<PortraitHand> onHand;
  final ValueChanged<double> onSize;

  /// What is changed, and the words with their new numbers. Null takes a word away.
  final void Function(String what, Map<String, Object?> to) onPart;

  /// The marks are other ones, so depth is made anew.
  final void Function(String what, Part marks) onMarks;
  final VoidCallback onAway;

  @override
  Widget build(BuildContext context) {
    final d = recipe.depth ?? const <String, Object?>{};
    final f = (d['f'] as num?)?.toDouble();
    final marks = (d['marks'] as Map?)?.cast<String, Object?>() ?? const <String, Object?>{};
    final oval = (marks['oval'] as List?)?.map((v) => (v as num).toDouble()).toList();
    final lines = (marks['lines'] as List?) ?? const [];
    final shape = d['shape'] as String? ?? 'round', colour = d['colour'] as String?;
    Widget chips(List<Widget> all) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(spacing: 6, children: all),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Hint(switch (hand) {
          PortraitHand.focus => 'Tap who should be sharp.',
          PortraitHand.near => 'Paint over what stands in front.',
          PortraitHand.far => 'Paint over what belongs to the ground.',
        }),
        chips([
          for (final h in PortraitHand.values) ToolButton(h.icon, h.word, on: h == hand, onTap: () => onHand(h)),
          if (lines.isNotEmpty)
            ToolButton(
              Ph.trash,
              'Take the paint away',
              onTap: () => onMarks('Paint taken away', {...marks}..remove('lines')),
            ),
          if (recipe.depth != null) ToolButton(Ph.x, 'No portrait', onTap: onAway),
        ]),
        if (hand != PortraitHand.focus)
          Rail(
            label: 'Width of the brush',
            value: size,
            min: 0.01,
            max: 0.15,
            says: (v) => '${(v * 100).round()}',
            onChanged: onSize,
          ),
        if (hand == PortraitHand.focus && oval != null)
          Rail(
            label: 'Size of the oval',
            value: oval[3].clamp(0.05, 0.6),
            min: 0.05,
            max: 0.6,
            says: (v) => '${(v * 100).round()}',
            onChanged: (v) => onMarks('Oval', {
              ...marks,
              'oval': [oval[0], oval[1], tidy(v * oval[2] / oval[3]), tidy(v)],
            }),
          ),
        chips([
          ToolButton(Ph.circleDashed, 'Sharp', on: f == null, onTap: () => onPart('No blur', const {'f': null})),
          for (final a in apertures)
            ToolButton(
              Ph.aperture,
              apertureName(a),
              on: f != null && (f - a).abs() < 0.01,
              onTap: () => onPart('Blur ${apertureName(a)}', {'f': a}),
            ),
        ]),
        if (f != null)
          chips([
            for (final MapEntry(key: k, value: (word, icon)) in blurWords.entries)
              ToolButton(
                icon,
                word,
                on: k == shape,
                onTap: () => onPart('Lights as ${word.toLowerCase()}', {'shape': k}),
              ),
          ]),
        Rail(
          label: 'Darker behind',
          value: d.number('darker'),
          min: 0,
          says: signed,
          onChanged: (v) => onPart('Darker behind', {'darker': tidy(v)}),
        ),
        Rail(
          label: 'Less colour behind',
          value: d.number('grey'),
          min: 0,
          says: signed,
          onChanged: (v) => onPart('Less colour behind', {'grey': tidy(v)}),
        ),
        Rail(
          label: 'Light of a flash falls off',
          value: d.number('fall'),
          min: 0,
          says: signed,
          onChanged: (v) => onPart('Light falls off', {'fall': tidy(v)}),
        ),
        chips([
          ToolButton(
            Ph.prohibit,
            'No colour behind',
            on: colour == null,
            onTap: () => onPart('No colour behind', const {'colour': null}),
          ),
          for (final MapEntry(key: hex, value: name) in Paper.papers.entries)
            Tap(
              label: 'Behind, $name',
              selected: hex == colour,
              round: 22,
              tip: false,
              onTap: () => onPart('$name behind', {'colour': hex, 'much': 1.0}),
              child: SizedBox.square(
                dimension: 44,
                child: Center(
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Paper.read(hex),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: hex == colour ? context.yf.accent : context.yf.line,
                        width: hex == colour ? 3 : 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
        if (busy) const Hint('Looking at near and far.'),
      ],
    );
  }
}

/// The point that is sharp, the oval, and the brush on the photo.
class PortraitLayer extends StatefulWidget {
  const PortraitLayer({
    super.key,
    required this.lay,
    required this.recipe,
    required this.hand,
    required this.size,
    required this.ratio,
    required this.onFocus,
    required this.onLine,
  });
  final Lay lay;
  final Recipe recipe;
  final PortraitHand hand;
  final double size;
  final double ratio;

  /// A place in the upright negative.
  final ValueChanged<Offset> onFocus;

  /// x, y, x, y of a line that was painted.
  final ValueChanged<List<double>> onLine;

  @override
  State<PortraitLayer> createState() => _PortraitLayerState();
}

class _PortraitLayerState extends State<PortraitLayer> {
  List<double> _line = const [];

  void _paint(Offset p) {
    final n = widget.lay.toNegative(p);
    double short(double v) => (v * 10000).round() / 10000;
    setState(() => _line = [..._line, short(n.dx), short(n.dy)]);
  }

  void _lift() {
    if (_line.isNotEmpty) widget.onLine(_line);
    setState(() => _line = const []);
  }

  @override
  Widget build(BuildContext context) {
    final paints = widget.hand != PortraitHand.focus;
    return MouseRegion(
      cursor: SystemMouseCursors.precise,
      child: OneFinger(
        onStart: paints ? _paint : null,
        onMove: paints ? _paint : null,
        onEnd: paints ? _lift : null,
        onCancel: () => setState(() => _line = const []),
        onTap: (p) {
          if (!widget.lay.hole.contains(p)) return;
          if (!paints) return widget.onFocus(widget.lay.toNegative(p));
          _line = const [];
          _paint(p);
          _lift();
        },
        child: CustomPaint(
          size: Size.infinite,
          painter: _PortraitPainter(widget.lay, widget.recipe.depth, _line, widget.size, widget.ratio, paints: paints),
        ),
      ),
    );
  }
}

class _PortraitPainter extends CustomPainter {
  const _PortraitPainter(this.lay, this.depth, this.line, this.size, this.ratio, {required this.paints});
  final Lay lay;
  final Part? depth;
  final List<double> line;
  final double size;
  final double ratio;
  final bool paints;

  Offset _at(double x, double y) => lay.toScreen(Offset(x, y));

  @override
  void paint(Canvas canvas, Size box) {
    final d = depth;
    Paint pen(double wide, Color c) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = wide
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = c;
    if (d != null && !paints) {
      final at = _at((d['x'] as num?)?.toDouble() ?? 0.5, (d['y'] as num?)?.toDouble() ?? 0.5);
      final marks = d['marks'] as Map?;
      final oval = (marks?['oval'] as List?)?.map((v) => (v as num).toDouble()).toList();
      for (final (wide, colour) in [
        (3.0, Paper.black.withValues(alpha: 0.35)),
        (1.4, Paper.white.withValues(alpha: 0.9)),
      ]) {
        canvas.drawCircle(at, 14, pen(wide, colour));
        if (oval == null) continue;
        final path = Path();
        for (var i = 0; i <= 48; i++) {
          final a = i / 48 * 2 * pi;
          final p = _at(oval[0] + cos(a) * oval[2], oval[1] + sin(a) * oval[3]);
          i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, pen(wide * 0.8, colour));
      }
    }
    if (line.isEmpty) return;
    // A hundredth of the long side, along the width of the negative.
    final step = Offset(0.01 / min(1, ratio), 0);
    final wide = (lay.toScreen(step) - lay.toScreen(Offset.zero)).distance * 200 * size;
    final path = Path()..moveTo(_at(line[0], line[1]).dx, _at(line[0], line[1]).dy);
    for (var i = 2; i + 1 < line.length; i += 2) {
      path.lineTo(_at(line[i], line[i + 1]).dx, _at(line[i], line[i + 1]).dy);
    }
    if (line.length == 2) path.relativeLineTo(0.1, 0);
    canvas.drawPath(path, pen(wide, Paper.white.withValues(alpha: 0.35)));
  }

  @override
  bool shouldRepaint(_PortraitPainter old) => true;
}
