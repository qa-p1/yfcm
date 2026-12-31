import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/bridge/api/easel.dart' as rust;
import '../../core/edits.dart';
import '../../core/look/extras.dart';
import '../../core/look/pieces.dart';
import '../../core/paper.dart';
import '../../core/recipe.dart';
import '../../core/widgets/glass.dart';
import 'knobs.dart';

const _names = {'all': 'All', 'red': 'Red', 'green': 'Green', 'blue': 'Blue', 'bright': 'Brightness'};

/// Lines from what goes in to what comes out. A tap makes a point, a finger moves it, and pulling it out takes it away.
class CurveTool extends StatefulWidget {
  const CurveTool({super.key, required this.recipe, required this.touch, required this.image});
  final Recipe recipe;
  final Touch touch;

  /// What is on the screen, for the mountains behind the line.
  final ui.Image? image;

  @override
  State<CurveTool> createState() => _CurveToolState();
}

class _CurveToolState extends State<CurveTool> {
  String _line = 'all';
  int? _point;
  List<List<double>>? _hills;
  ui.Image? _hillsOf;

  static const _straight = [Offset.zero, Offset(1, 1)];

  Part get _curves => widget.recipe.edit.inner('curves') ?? const {};
  List<Offset> _points(String line) {
    final p = _curves[line];
    if (p is! List || p.length < 2) return _straight;
    return [for (final v in p) Offset(((v as List)[0] as num).toDouble(), (v[1] as num).toDouble())];
  }

  void _put(List<Offset> points) {
    final flat = points.length == 2 && points[0] == _straight[0] && points[1] == _straight[1];
    widget.touch(
      'Curve, ${_names[_line]!.toLowerCase()}',
      widget.recipe.withEdit(
        'curves',
        _curves.with_(
          _line,
          flat
              ? null
              : [
                  for (final p in points) [tidy(p.dx), tidy(p.dy)],
                ],
        ),
      ),
    );
  }

  @override
  void didUpdateWidget(CurveTool old) {
    super.didUpdateWidget(old);
    _count();
  }

  @override
  void initState() {
    super.initState();
    _count();
  }

  /// How many pixels have each brightness.
  Future<void> _count() async {
    final image = widget.image;
    if (image == null || image == _hillsOf) return;
    _hillsOf = image;
    final Uint8List px;
    try {
      final data = await image.toByteData();
      if (data == null || !mounted) return;
      px = data.buffer.asUint8List();
    } on Object {
      // The picture was replaced while it was read. The next one comes.
      return;
    }
    final hills = [for (var i = 0; i < 4; i++) Float64List(64)];
    for (var i = 0; i + 3 < px.length; i += 4 * 13) {
      final r = px[i], g = px[i + 1], b = px[i + 2];
      hills[0][r >> 2]++;
      hills[1][g >> 2]++;
      hills[2][b >> 2]++;
      hills[3][(r * 54 + g * 183 + b * 19) >> 10]++;
    }
    for (final h in hills) {
      // Black and white can be so many that nothing else would be seen.
      final sorted = [...h]..sort();
      final top = max(sorted[59], 1.0);
      for (var i = 0; i < 64; i++) {
        h[i] = min(h[i] / top, 1);
      }
    }
    if (mounted) setState(() => _hills = hills);
  }

  void _add(Offset at) {
    final p = _points(_line);
    final x = at.dx.clamp(0.02, 0.98);
    final i = p.indexWhere((q) => q.dx > x);
    final line = rust.curveLine(
      points: [
        for (final q in p) ...[q.dx, q.dy],
      ],
      steps: 101,
    );
    final to = [...p]..insert(i < 0 ? p.length - 1 : i, Offset(x, line[(x * 100).round()]));
    setState(() => _point = i < 0 ? p.length - 1 : i);
    _put(to);
  }

  void _move(int i, Offset to) {
    final p = [..._points(_line)];
    final low = i == 0 ? 0.0 : p[i - 1].dx + 0.02, high = i == p.length - 1 ? 1.0 : p[i + 1].dx - 0.02;
    // Far outside, it is thrown away. The two ends stay.
    if (i > 0 && i < p.length - 1 && (to.dy < -0.18 || to.dy > 1.18)) return _away(i);
    p[i] = Offset(to.dx.clamp(low, high), to.dy.clamp(0, 1));
    _put(p);
  }

  void _away(int i) {
    HapticFeedback.selectionClick();
    setState(() => _point = null);
    _put([..._points(_line)]..removeAt(i));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final points = _points(_line);
    final open = _point != null && _point! < points.length ? _point : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Chips<String>(
          label: 'Line',
          values: _names,
          selected: _line,
          lit: {
            _line,
            for (final n in _names.keys)
              if (_curves[n] != null) n,
          },
          onTap: (l) => setState(() {
            _line = l;
            _point = null;
          }),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 210),
            child: AspectRatio(
              aspectRatio: 1.7,
              child: LayoutBuilder(
                builder: (context, box) {
                  final size = box.biggest;
                  Offset place(Offset at) => Offset(at.dx / size.width, 1 - at.dy / size.height);
                  int? near(Offset at) {
                    var best = 30.0;
                    int? i;
                    for (final (n, q) in points.indexed) {
                      final d = (Offset(q.dx * size.width, (1 - q.dy) * size.height) - at).distance;
                      if (d < best) (best, i) = (d, n);
                    }
                    return i;
                  }

                  return Focus(
                    onKeyEvent: (_, e) {
                      if (e is KeyUpEvent || open == null) return KeyEventResult.ignored;
                      final by = switch (e.logicalKey) {
                        LogicalKeyboardKey.arrowUp => const Offset(0, 0.02),
                        LogicalKeyboardKey.arrowDown => const Offset(0, -0.02),
                        LogicalKeyboardKey.arrowLeft => const Offset(-0.02, 0),
                        LogicalKeyboardKey.arrowRight => const Offset(0.02, 0),
                        _ => null,
                      };
                      if (by == null) return KeyEventResult.ignored;
                      _move(open, points[open] + by);
                      return KeyEventResult.handled;
                    },
                    child: Builder(
                      builder: (context) => Semantics(
                        label: 'Curve for ${_names[_line]!.toLowerCase()}, ${points.length} points',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (d) {
                            Focus.of(context).requestFocus();
                            final i = near(d.localPosition);
                            i == null ? _add(place(d.localPosition)) : setState(() => _point = i);
                          },
                          onPanDown: (d) {
                            final i = near(d.localPosition);
                            if (i != null) setState(() => _point = i);
                          },
                          onPanStart: (d) {
                            if (near(d.localPosition) == null) _add(place(d.localPosition));
                          },
                          onPanUpdate: (d) {
                            if (_point case final i?) _move(i, place(d.localPosition));
                          },
                          child: CustomPaint(
                            size: size,
                            painter: _CurvePainter(
                              lines: {
                                for (final n in _names.keys)
                                  if (n == _line || _curves[n] != null)
                                    n: rust.curveLine(
                                      points: [
                                        for (final q in _points(n)) ...[q.dx, q.dy],
                                      ],
                                      steps: 96,
                                    ),
                              },
                              line: _line,
                              points: points,
                              open: open,
                              grid: p.ink.withValues(alpha: 0.14),
                              ground: p.raised,
                              hills:
                                  _hills?[switch (_line) {
                                    'red' => 0,
                                    'green' => 1,
                                    'blue' => 2,
                                    _ => 3,
                                  }],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            ToolButton(Ph.plus, 'Point', onTap: points.length > 12 ? null : () => _add(Offset(_free(points), 0.5))),
            ToolButton(
              Ph.minus,
              'Remove point',
              onTap: open == null || open == 0 || open == points.length - 1 ? null : () => _away(open),
            ),
            ToolButton(
              Ph.arrowCounterClockwise,
              'Straight',
              onTap: _curves[_line] == null ? null : () => _put(_straight),
            ),
          ],
        ),
      ],
    );
  }

  /// The middle of the widest gap, for a point that comes from a button.
  static double _free(List<Offset> p) {
    var (best, at) = (0.0, 0.5);
    for (var i = 1; i < p.length; i++) {
      final d = p[i].dx - p[i - 1].dx;
      if (d > best) (best, at) = (d, (p[i].dx + p[i - 1].dx) / 2);
    }
    return at;
  }
}

class _CurvePainter extends CustomPainter {
  const _CurvePainter({
    required this.lines,
    required this.line,
    required this.points,
    required this.open,
    required this.grid,
    required this.ground,
    this.hills,
  });
  final Map<String, List<double>> lines;
  final String line;
  final List<Offset> points;
  final int? open;
  final Color grid;
  final Color ground;
  final List<double>? hills;

  @override
  void paint(Canvas canvas, Size size) {
    final round = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12));
    canvas
      ..drawRRect(round, Paint()..color = ground)
      ..save()
      ..clipRRect(round);
    final colour = Paper.lines[line]!;
    if (hills case final h?) {
      final path = Path()..moveTo(0, size.height);
      for (final (i, v) in h.indexed) {
        path.lineTo((i + 0.5) / h.length * size.width, size.height * (1 - v * 0.82));
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = colour.withValues(alpha: 0.16));
    }
    final thin = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in const [0.25, 0.5, 0.75]) {
      canvas
        ..drawLine(Offset(v * size.width, 0), Offset(v * size.width, size.height), thin)
        ..drawLine(Offset(0, v * size.height), Offset(size.width, v * size.height), thin);
    }
    canvas.drawLine(Offset(0, size.height), Offset(size.width, 0), thin);
    for (final e in lines.entries) {
      final path = Path();
      for (final (i, v) in e.value.indexed) {
        final p = Offset(i / (e.value.length - 1) * size.width, (1 - v) * size.height);
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = e.key == line ? 2.5 : 1.5
          ..color = Paper.lines[e.key]!.withValues(alpha: e.key == line ? 1 : 0.45),
      );
    }
    canvas.restore();
    for (final (i, q) in points.indexed) {
      final c = Offset(q.dx * size.width, (1 - q.dy) * size.height);
      canvas
        ..drawCircle(c, i == open ? 9 : 6.5, Paint()..color = Paper.black.withValues(alpha: 0.5))
        ..drawCircle(c, i == open ? 7.5 : 5, Paint()..color = i == open ? colour : Paper.white);
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) => true;
}
