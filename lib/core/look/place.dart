import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../paper.dart';
import 'extras.dart';
import 'pieces.dart';

/// The thing that a finger moves: where it is, how large and how it is turned. Null for what it does not have.
@immutable
class Spot {
  const Spot(this.x, this.y, {this.size, this.angle, this.kind = SpotKind.ring, this.letters});
  final double x;
  final double y;
  final double? size;

  /// Degrees.
  final double? angle;
  final SpotKind kind;

  /// How many letters stand in the longest line of words, for the size of the box around them.
  final int? letters;

  /// The one with the name that editors aim at, or null when there is none.
  static Spot? of(String? target, Part? glass, Part? stamp, Part? frame) {
    if (target == null) return null;
    final name = target.split(' ');
    Part? one(String list) {
      final all = frame?[list];
      final i = name.length > 1 ? int.tryParse(name[1]) ?? -1 : -1;
      return all is List && i >= 0 && i < all.length ? all[i] as Part : null;
    }

    double at(Part p, int i, double usual) => (((p['at'] as List?)?[i] as num?) ?? usual).toDouble();
    switch (name.first) {
      case 'prism' || 'mirrors' || 'tilt':
        final p = glass?.inner(name.first);
        if (p == null) return null;
        return Spot(
          p.number('x', 0.5),
          p.number('y', 0.5),
          angle: p.number('angle'),
          size: name.first == 'tilt' ? p.number('wide', 0.16) : null,
          kind: name.first != 'tilt'
              ? SpotKind.ring
              : p['kind'] == 'circle'
              ? SpotKind.circle
              : SpotKind.lines,
        );
      case 'graded':
        final p = glass?.inner('graded');
        return p == null ? null : Spot(0.5, p.number('at', 0.45), angle: p.number('angle'), kind: SpotKind.line);
      case 'stamp':
        if (stamp == null || stamp['off'] == true || stamp['style'] == 'tape') return null;
        return Spot(at(stamp, 0, 0.8), at(stamp, 1, 0.93), size: stamp.number('size', 1), kind: SpotKind.box);
      case 'sticker' || 'words':
        final p = one(name.first == 'sticker' ? 'stickers' : 'words');
        if (p == null) return null;
        return Spot(
          at(p, 0, 0.5),
          at(p, 1, 0.5),
          size: p.number('size', name.first == 'sticker' ? 0.16 : 0.09),
          angle: p.number('angle'),
          kind: name.first == 'sticker' ? SpotKind.circle : SpotKind.box,
          letters: name.first == 'sticker'
              ? null
              : '${p['text']}'.split('\n').map((l) => l.length).fold<int>(1, (a, b) => max(a, b)),
        );
    }
    return null;
  }

  /// Puts a moved spot back into its part.
  static (Extra, Part)? put(String target, Spot s, Part? glass, Part? stamp, Part? frame) {
    final name = target.split(' ');
    double r(double v) => (v * 10000).round() / 10000;
    final where = {'x': r(s.x), 'y': r(s.y)};
    switch (name.first) {
      case 'prism' || 'mirrors' || 'tilt':
        final p = glass?.inner(name.first);
        if (p == null) return null;
        return (
          Extra.glass,
          glass!.with_(name.first, {
            ...p,
            ...where,
            'angle': r(s.angle ?? 0),
            if (name.first == 'tilt') 'wide': r(s.size!.clamp(0.02, 0.5)),
          }),
        );
      case 'graded':
        final p = glass?.inner('graded');
        if (p == null) return null;
        return (Extra.glass, glass!.with_('graded', {...p, 'at': r(s.y), 'angle': r(s.angle ?? 0)}));
      case 'stamp':
        if (stamp == null) return null;
        return (
          Extra.stamp,
          {
            ...stamp,
            'at': [r(s.x), r(s.y)],
            'size': r(s.size!.clamp(0.4, 4)),
          },
        );
      case 'sticker' || 'words':
        final list = name.first == 'sticker' ? 'stickers' : 'words';
        final all = [...?(frame?[list] as List?)];
        final i = int.tryParse(name.last) ?? -1;
        if (i < 0 || i >= all.length) return null;
        all[i] = {
          ...(all[i] as Part),
          'at': [r(s.x), r(s.y)],
          'size': r(s.size!.clamp(0.03, 1.2)),
          'angle': r(s.angle ?? 0),
        };
        return (Extra.frame, frame!.with_(list, all));
    }
    return null;
  }
}

enum SpotKind { ring, circle, lines, line, box }

/// Lies over a picture and moves the thing that the open editor is about: one finger moves it, two make it larger and turn
/// it. Every one of these is a slider in the editor as well. With `ink` a finger writes.
class PlaceLayer extends ConsumerStatefulWidget {
  const PlaceLayer({super.key, required this.glass, required this.stamp, required this.frame, required this.onChanged});
  final Part? glass;
  final Part? stamp;
  final Part? frame;
  final void Function(Extra, Part) onChanged;

  /// What can only be placed on the whole framed picture.
  static bool onPaper(String? target) =>
      target != null && (target == 'ink' || target.startsWith('sticker') || target.startsWith('words'));

  @override
  ConsumerState<PlaceLayer> createState() => _PlaceLayerState();
}

class _PlaceLayerState extends ConsumerState<PlaceLayer> {
  Spot? _from;
  Offset _way = Offset.zero;
  Offset _last = Offset.zero;
  Offset _down = Offset.zero;
  int _fingers = 1;
  List<double> _ink = const [];
  Size _size = Size.zero;

  Spot? _spot(String? target) => Spot.of(target, widget.glass, widget.stamp, widget.frame);

  void _move(String target, ScaleUpdateDetails d) {
    final s = _from;
    if (s == null) return;
    final two = d.pointerCount > 1;
    // A finger more or less does not make it jump.
    if (d.pointerCount == _fingers) _way += d.localFocalPoint - _last;
    _last = d.localFocalPoint;
    _fingers = d.pointerCount;
    final to = Spot(
      (s.x + _way.dx / _size.width).clamp(0.0, 1.0),
      (s.y + _way.dy / _size.height).clamp(0.0, 1.0),
      size: s.size == null ? null : s.size! * (two ? d.scale : 1),
      angle: s.angle == null ? null : ((s.angle! + (two ? d.rotation * 180 / pi : 0) + 540) % 360) - 180,
      kind: s.kind,
    );
    final put = Spot.put(target, to, widget.glass, widget.stamp, widget.frame);
    if (put != null) widget.onChanged(put.$1, put.$2);
  }

  void _write(Offset at) {
    final x = (at.dx / _size.width).clamp(0.0, 1.0), y = (at.dy / _size.height).clamp(0.0, 1.0);
    setState(() => _ink = [..._ink, (x * 10000).round() / 10000, (y * 10000).round() / 10000]);
  }

  void _lift() {
    final f = widget.frame ?? const {'kind': 'none'};
    if (_ink.length >= 2) {
      final pen = ref.read(penProvider);
      widget.onChanged(Extra.frame, {
        ...f,
        'strokes': [
          ...?(f['strokes'] as List?),
          {
            'ink': pen.ink,
            'wide': pen.wide,
            'points': _ink.length == 2 ? [..._ink, ..._ink] : _ink,
          },
        ],
      });
    }
    setState(() => _ink = const []);
  }

  @override
  Widget build(BuildContext context) {
    final target = ref.watch(targetProvider);
    if (target == null) return const SizedBox();
    final writes = target == 'ink';
    final spot = _spot(target);
    if (!writes && spot == null) return const SizedBox();
    final pen = ref.watch(penProvider);
    return LayoutBuilder(
      builder: (context, box) {
        _size = box.biggest;
        return Semantics(
          label: YfWords.of(writes ? 'Write on the picture' : 'Move it on the picture'),
          child: Listener(
            // It moves with the finger from where the finger came down, not from where it was first understood.
            onPointerDown: (e) => _down = e.localPosition,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: writes
                  ? (d) {
                      _write(d.localPosition);
                      _lift();
                    }
                  : (d) {
                      HapticFeedback.selectionClick();
                      _from = Spot(
                        d.localPosition.dx / _size.width,
                        d.localPosition.dy / _size.height,
                        size: spot!.size,
                        angle: spot.angle,
                        kind: spot.kind,
                      );
                      _way = _last = Offset.zero;
                      _fingers = 0;
                      _move(target, ScaleUpdateDetails(pointerCount: 1));
                    },
              onScaleStart: writes
                  ? (d) => _write(_down)
                  : (d) {
                      _from = spot;
                      _way = Offset.zero;
                      _last = d.pointerCount == 1 ? _down : d.localFocalPoint;
                      _fingers = d.pointerCount;
                    },
              onScaleUpdate: writes
                  ? (d) {
                      if (d.pointerCount == 1) _write(d.localFocalPoint);
                    }
                  : (d) => _move(target, d),
              onScaleEnd: writes ? (_) => _lift() : null,
              child: CustomPaint(
                size: Size.infinite,
                painter: writes ? _InkPainter(_ink, Paper.read(pen.ink), pen.wide) : _SpotPainter(spot!),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The pen in the hand: its colour and how wide it writes, in parts of the width.
@immutable
class Pen {
  const Pen({this.ink = '#1c2236', this.wide = 0.008});
  final String ink;
  final double wide;
}

class PenState extends Notifier<Pen> {
  @override
  Pen build() => const Pen();
  void take(Pen p) => state = p;
}

final penProvider = NotifierProvider<PenState, Pen>(PenState.new);

class _InkPainter extends CustomPainter {
  const _InkPainter(this.points, this.ink, this.wide);
  final List<double> points;
  final Color ink;
  final double wide;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final path = Path()..moveTo(points[0] * size.width, points[1] * size.height);
    for (var i = 2; i + 1 < points.length; i += 2) {
      path.lineTo(points[i] * size.width, points[i + 1] * size.height);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = wide * size.width,
    );
  }

  @override
  bool shouldRepaint(_InkPainter old) => old.points != points;
}

/// Thin white lines with a soft dark rim, so that they are seen on every picture.
class _SpotPainter extends CustomPainter {
  const _SpotPainter(this.spot);
  final Spot spot;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(spot.x * size.width, spot.y * size.height);
    final path = Path();
    switch (spot.kind) {
      case SpotKind.ring:
        path
          ..addOval(Rect.fromCircle(center: c, radius: 22))
          ..moveTo(c.dx + 22, c.dy)
          ..lineTo(c.dx + 34, c.dy);
      case SpotKind.circle:
        final r = max(18.0, (spot.size ?? 0.1) * size.width * (spot.angle == null ? 1 : 0.62));
        path.addOval(Rect.fromCircle(center: c, radius: r));
      case SpotKind.lines || SpotKind.line:
        final off = spot.kind == SpotKind.line ? const [0.0] : [-spot.size! * size.width, spot.size! * size.width];
        for (final d in off) {
          path
            ..moveTo(c.dx - size.longestSide, c.dy + d)
            ..lineTo(c.dx + size.longestSide, c.dy + d);
        }
        path.addOval(Rect.fromCircle(center: c, radius: 9));
      case SpotKind.box:
        final n = spot.letters;
        final one = (spot.size ?? 0.09) * size.width;
        final w = n == null ? size.width * 0.34 : max(44.0, one * 0.52 * n + 20);
        final h = n == null ? 44.0 : max(36.0, one * 1.2);
        path.addRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: w, height: h), const Radius.circular(8)),
        );
    }
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(c.dx, c.dy)
      ..rotate((spot.angle ?? 0) * pi / 180)
      ..translate(-c.dx, -c.dy)
      ..drawPath(
        path,
        Paint()
          ..color = Paper.black.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5,
      )
      ..drawPath(
        path,
        Paint()
          ..color = Paper.white.withValues(alpha: 0.95)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_SpotPainter old) => old.spot != spot;
}
