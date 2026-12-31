import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/place.dart';

/// From places on the earth to a flat square of 4096 units, as sailors draw it.
abstract final class Flat {
  static const side = 4096.0;
  static double x(double east) => (east + 180) / 360 * side;
  static double y(double north) {
    final n = north.clamp(-84.0, 84.0) * pi / 180;
    return (1 - log(tan(n) + 1 / cos(n)) / pi) / 2 * side;
  }

  static Offset at(Spot s) => Offset(x(s.east), y(s.north));
  static Spot back(Offset o) {
    final n = pi * (1 - 2 * o.dy / side);
    return Spot(180 / pi * atan((exp(n) - exp(-n)) / 2), o.dx / side * 360 - 180);
  }
}

/// Which part of the world is seen: the point in the middle, and how many pixels one unit has.
@immutable
class Eye {
  const Eye(this.middle, this.scale);

  /// Shows all of these places with room around them.
  factory Eye.over(Iterable<Offset> places, Size size) {
    if (places.isEmpty) return Eye(Flat.at(const Spot(20, 20)), size.width / Flat.side * 1.4);
    var box = Rect.fromCircle(center: places.first, radius: 0.001);
    for (final o in places) {
      box = box.expandToInclude(Rect.fromCircle(center: o, radius: 0.001));
    }
    final fit = min((size.width - 120) / box.width, (size.height - 260) / box.height);
    return Eye(box.center, fit).within(size);
  }

  final Offset middle;
  final double scale;

  /// One pixel is about 8 metres at the closest, so that photos of one street come apart.
  static const most = 1200.0;

  Offset see(Offset flat, Size size) => (flat - middle) * scale + size.center(Offset.zero);
  Offset place(Offset seen, Size size) => (seen - size.center(Offset.zero)) / scale + middle;

  /// No emptiness beside the world.
  Eye within(Size size) {
    final s = scale.clamp(max(size.width, size.height * 0.7) / Flat.side, most).toDouble();
    double keep(double v, double seen) {
      final half = seen / 2 / s;
      return half * 2 >= Flat.side ? Flat.side / 2 : v.clamp(half, Flat.side - half);
    }

    return Eye(Offset(keep(middle.dx, size.width), keep(middle.dy, size.height)), s);
  }

  /// Closer or farther, with the point under the finger staying there.
  Eye zoom(double by, Offset at, Size size) {
    final s = (scale * by).clamp(0.01, most).toDouble();
    final under = place(at, size);
    return Eye(under - (at - size.center(Offset.zero)) / s, s).within(size);
  }

  Eye move(Offset by, Size size) => Eye(middle - by / scale, scale).within(size);

  static Eye lerp(Eye a, Eye b, double t) {
    final s = exp(ui.lerpDouble(log(a.scale), log(b.scale), t)!);
    // The middle goes with the scale, so that a flight does not swing to the side.
    final way = (1 / a.scale - 1 / b.scale).abs() < 1e-9 ? t : (1 / a.scale - 1 / s) / (1 / a.scale - 1 / b.scale);
    return Eye(Offset.lerp(a.middle, b.middle, way)!, s);
  }

  @override
  bool operator ==(Object other) => other is Eye && other.middle == middle && other.scale == scale;
  @override
  int get hashCode => Object.hash(middle, scale);
}

/// The lines of the small map, made ready once.
class WorldPaths {
  WorldPaths(World world) {
    for (final e in world.ways.entries) {
      ways[e.key] = [for (final w in e.value) _Way(w)];
    }
    towns = [for (final t in world.towns) (t, Flat.at(t.at))];
  }
  final ways = <MapLine, List<_Way>>{};
  late final List<(Town, Offset)> towns;
}

class _Way {
  _Way(MapWay w)
    : box = Rect.fromLTRB(Flat.x(w.left), Flat.y(w.high), Flat.x(w.right), Flat.y(w.low)),
      points = w.points;
  final Rect box;
  final Float32List points;
  ui.Path? _path;
  ui.Path path({required bool closed}) => _path ??= () {
    final p = ui.Path()..moveTo(Flat.x(points[0]), Flat.y(points[1]));
    for (var i = 2; i < points.length; i += 2) {
      p.lineTo(Flat.x(points[i]), Flat.y(points[i + 1]));
    }
    if (closed) p.close();
    return p;
  }();
}

/// Land, water, borders and the names of towns, as many as fit.
class WorldPainter extends CustomPainter {
  WorldPainter(this.paths, this.eye, this.colours, this.words, {this.covered = const []});
  final WorldPaths paths;
  final Eye eye;
  final YfPalette colours;
  final TextScaler words;

  /// Where photos stand, so that no name disappears under one.
  final List<Rect> covered;

  static final _names = <(String, double, Color, double), TextPainter>{};

  @override
  void paint(Canvas canvas, Size size) {
    final p = colours;
    canvas
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = p.bg)
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(eye.scale)
      ..translate(-eye.middle.dx, -eye.middle.dy);
    final seen = Rect.fromPoints(eye.place(Offset.zero, size), eye.place(size.bottomRight(Offset.zero), size));
    final near = eye.scale > 0.7;
    final land = Paint()..color = p.surface;
    Paint line(Color c, double wide) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = wide / eye.scale
      ..strokeJoin = StrokeJoin.round
      ..color = c;
    void draw(MapLine kind, List<Paint> with_, {bool closed = false}) {
      for (final w in paths.ways[kind] ?? const <_Way>[]) {
        if (!w.box.overlaps(seen) && !w.box.inflate(0.01).overlaps(seen)) continue;
        // What is smaller than two pixels is only noise.
        if (w.box.longestSide * eye.scale < 2 && !closed) continue;
        for (final how in with_) {
          canvas.drawPath(w.path(closed: closed), how);
        }
      }
    }

    draw(near ? MapLine.land : MapLine.far, [land, line(p.line, 1)], closed: true);
    if (near) {
      draw(MapLine.lake, [Paint()..color = p.bg, line(p.line, 0.6)], closed: true);
      if (eye.scale > 6) draw(MapLine.river, [line(p.line, 1.2)]);
      if (eye.scale > 5) draw(MapLine.state, [line(p.line, 0.7)]);
      draw(MapLine.border, [line(p.inkFaint, 0.9)]);
      _dots(canvas, seen, line(p.inkFaint, 0.9));
    }
    canvas.restore();
    _towns(canvas, size, seen);
  }

  /// A border that people do not agree on.
  void _dots(Canvas canvas, Rect seen, Paint how) {
    final step = 5 / eye.scale;
    for (final w in paths.ways[MapLine.openBorder] ?? const <_Way>[]) {
      if (!w.box.overlaps(seen)) continue;
      for (final m in w.path(closed: false).computeMetrics()) {
        final most = min(m.length, step * 600);
        for (var d = 0.0; d < most; d += step * 2) {
          canvas.drawPath(m.extractPath(d, d + step), how);
        }
      }
    }
  }

  void _towns(Canvas canvas, Size size, Rect seen) {
    // A town is named when the map is close enough for its size.
    final least = switch (eye.scale) {
      < 1 => 9,
      < 2.5 => 8,
      < 6 => 7,
      < 12 => 6,
      < 25 => 5,
      < 50 => 3,
      _ => 0,
    };
    final taken = [...covered];
    var n = 0;
    final dot = Paint()..color = colours.inkSoft;
    for (final (t, at) in paths.towns) {
      if (t.size < least || n >= 60) break;
      if (!seen.contains(at)) continue;
      final o = eye.see(at, size);
      final name = _name(t);
      final box = Rect.fromLTWH(o.dx + 7, o.dy - name.height / 2, name.width, name.height);
      final all = box.expandToInclude(Rect.fromCircle(center: o, radius: 4));
      if (box.right > size.width || taken.any((r) => r.overlaps(all.inflate(3)))) continue;
      taken.add(all);
      canvas.drawCircle(o, t.size > 6 ? 3 : 2.2, dot);
      name.paint(canvas, box.topLeft);
      n++;
    }
  }

  TextPainter _name(Town t) {
    final large = t.size > 6;
    final key = (t.name, large ? 13.0 : 12.0, colours.inkSoft, words.scale(1));
    if (_names.length > 600) _names.clear();
    return _names[key] ??= TextPainter(
      text: TextSpan(
        text: t.name,
        style: (large ? YfType.caption.weight(620) : YfType.small).copyWith(color: colours.inkSoft),
      ),
      textDirection: TextDirection.ltr,
      textScaler: words.clamp(maxScaleFactor: 1.4),
      maxLines: 1,
    )..layout(maxWidth: 200);
  }

  @override
  bool shouldRepaint(WorldPainter old) =>
      !listEquals(old.covered, covered) || old.eye != eye || old.colours != colours || old.paths != paths;
}
