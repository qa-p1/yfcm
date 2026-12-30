import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:yf_kit/yf_kit.dart';

import 'colours.dart';

/// What a part is made of.
enum Stuff {
  gloss,
  brushed,
  steel,
  satin,
  pearl,
  plastic,
  rubber,
  metal,
  matte,
  card,
  clear,
  leather,
  wood; //

  static Stuff of(String name) => values.asNameMap()[name] ?? plastic;
}

Path box(double l, double t, double w, double h, [double r = 0]) => r <= 0
    ? (Path()..addRect(Rect.fromLTWH(l, t, w, h)))
    : (Path()..addRSuperellipse(RSuperellipse.fromLTRBR(l, t, l + w, t + h, Radius.circular(min(r, min(w, h) / 2)))));

/// A box whose upper and lower corners are not the same.
Path box2(double l, double t, double w, double h, double top, double bottom) => Path()
  ..addRSuperellipse(
    RSuperellipse.fromLTRBAndCorners(
      l,
      t,
      l + w,
      t + h, //
      topLeft: Radius.circular(top),
      topRight: Radius.circular(top),
      bottomLeft: Radius.circular(bottom),
      bottomRight: Radius.circular(bottom),
    ),
  );

Path disc(Offset at, double r) => Path()..addOval(Rect.fromCircle(center: at, radius: r));
Path oval(Rect r) => Path()..addOval(r);
Path poly(List<double> xy) =>
    Path()..addPolygon([for (var i = 0; i < xy.length; i += 2) Offset(xy[i], xy[i + 1])], true);

/// A shape with straight sides and round corners.
Path soft(List<double> xy, double r) {
  final p = [for (var i = 0; i < xy.length; i += 2) Offset(xy[i], xy[i + 1])], path = Path();
  for (var i = 0; i < p.length; i++) {
    final at = p[i], from = p[(i - 1 + p.length) % p.length] - at, to = p[(i + 1) % p.length] - at;
    final a = at + from / from.distance * min(r, from.distance / 2),
        b = at + to / to.distance * min(r, to.distance / 2);
    i == 0 ? path.moveTo(a.dx, a.dy) : path.lineTo(a.dx, a.dy);
    path.quadraticBezierTo(at.dx, at.dy, b.dx, b.dy);
  }
  return path..close();
}

/// A line through points without corners.
Path flow(List<double> xy) {
  final p = [for (var i = 0; i < xy.length; i += 2) Offset(xy[i], xy[i + 1])], path = Path()..moveTo(p[0].dx, p[0].dy);
  for (var i = 0; i < p.length - 1; i++) {
    final a = p[max(0, i - 1)], b = p[i], c = p[i + 1], d = p[min(p.length - 1, i + 2)];
    final u = b + (c - a) / 6, v = c - (d - b) / 6;
    path.cubicTo(u.dx, u.dy, v.dx, v.dy, c.dx, c.dy);
  }
  return path;
}

Path cut(Path a, Path b) => Path.combine(PathOperation.difference, a, b);
Path join(Path a, Path b) => Path.combine(PathOperation.union, a, b);
Path both(Path a, Path b) => Path.combine(PathOperation.intersect, a, b);
Offset turn(Offset at, double r, double angle) => at + Offset(cos(angle), sin(angle)) * r;

/// Draws matter in light that comes from the upper left. One unit is about a millimetre of the camera, [px] says how many
/// pixels it gets: what would be smaller than a pixel is left out.
class Pen {
  Pen(this.c, this.px, int seed) : dice = Random(seed);

  Canvas c;
  final double px;
  final Random dice;

  bool sees(double units, [double pixels = 1]) => units * px >= pixels;
  double wild(double a, double b) => a + (b - a) * dice.nextDouble();

  Paint _p(Color color) => Paint()
    ..color = color
    ..isAntiAlias = true;

  static ui.Gradient _line(
    Rect r,
    List<Color> colours, [
    List<double>? stops,
    Alignment a = Alignment.topLeft,
    Alignment b = Alignment.bottomRight,
  ]) => ui.Gradient.linear(
    a.withinRect(r),
    b.withinRect(r),
    colours,
    stops ?? [for (var i = 0; i < colours.length; i++) i / (colours.length - 1)],
  );

  static const _w = BodyColours.light;
  static const _k = BodyColours.deep;

  // ---- the simplest things

  void flat(Path p, Color color) => c.drawPath(p, _p(color));

  void line(Path p, double width, Color color, {StrokeCap cap = StrokeCap.round, double blur = 0}) => c.drawPath(
    p,
    _p(color)
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = cap
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = blur > 0 ? MaskFilter.blur(BlurStyle.normal, blur) : null,
  );

  void stroke(Offset a, Offset b, double width, Color color, {double blur = 0}) => line(
    Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy),
    width,
    color,
    blur: blur,
  );

  /// Colours from one side to the other.
  void sweep(
    Path p,
    List<Color> colours, {
    List<double>? stops,
    Alignment from = Alignment.topLeft,
    Alignment to = Alignment.bottomRight,
    Rect? over,
    double blur = 0,
  }) => c.drawPath(
    p,
    Paint()
      ..shader = _line(over ?? p.getBounds(), colours, stops, from, to)
      ..maskFilter = blur > 0 ? MaskFilter.blur(BlurStyle.normal, blur) : null,
  );

  void glow(Offset at, double r, Color color, {double strength = 1}) => c.drawCircle(
    at,
    r,
    Paint()
      ..blendMode = BlendMode.plus
      ..shader = ui.Gradient.radial(
        at,
        r,
        [color.at(0.75 * strength), color.at(0.22 * strength), color.at(0)],
        [0, 0.35, 1],
      ),
  );

  void inside(Path p, void Function() draw) {
    c.save();
    c.clipPath(p);
    draw();
    c.restore();
  }

  /// A part of the drawing turned around a point.
  void turned(Offset at, double angle, void Function() draw, {double scale = 1}) {
    c.save();
    c.translate(at.dx, at.dy);
    c.rotate(angle);
    if (scale != 1) c.scale(scale);
    draw();
    c.restore();
  }

  // ---- light and shadow

  /// The shadow that a part throws on what is under it.
  void cast(Path p, {double high = 1.5, double dark = 0.5}) => c.drawPath(
    p.shift(Offset(high * 0.5, high)),
    _p(_k.at(dark))..maskFilter = MaskFilter.blur(BlurStyle.normal, max(0.35, high * 0.7)),
  );

  /// The shadow on the ground, so that the camera stands and does not hang.
  void ground(double x, double y, double w, {double dark = 0.5}) {
    for (final (k, h, d) in [(1.08, 5.0, 0.42), (0.94, 2.0, 0.6)]) {
      c.drawOval(
        Rect.fromCenter(center: Offset(x + 1, y + 0.4), width: w * k, height: h),
        _p(_k.at(dark * d))..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.36),
      );
    }
  }

  /// Rounded edges: light where they look to the lamp, dark where they look away. [sunk] turns that around.
  void edge(Path p, double w, {double light = 0.5, double dark = 0.45, bool sunk = false}) {
    final r = p.getBounds();
    final a = sunk ? _k.at(dark) : _w.at(light), b = sunk ? _w.at(light * 0.6) : _k.at(dark);
    inside(p, () {
      c.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 2
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.45)
          ..shader = _line(
            r,
            [a, a.at(a.a * 0.35), a.at(0), b.at(0), b.at(b.a * 0.5), b],
            [0, 0.3, 0.5, 0.52, 0.78, 1],
          ),
      );
      if (!sees(0.25, 0.7)) return;
      final n = sunk ? 0.5 : 1.0;
      c.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.55
          ..shader = _line(
            r,
            [_w.at(light * 1.25 * n), _w.at(light * 0.4 * n), _w.at(0.02), _w.at(light * 0.28)],
            [0, 0.35, 0.62, 1],
          ),
      );
    });
  }

  /// Something cut into a part.
  void hole(Path p, {Color color = BodyColours.black, double deep = 1, double light = 0.4}) {
    line(p.shift(const Offset(0.18, 0.24)), 0.5, _w.at(light));
    sweep(p, [down(color, 0.65), color], from: Alignment.topCenter, to: Alignment.bottomCenter);
    edge(p, deep, sunk: true, dark: 0.8, light: 0.12);
  }

  /// A line between two parts: dark, with a light lip on the side away from the lamp.
  void seam(Path p, {double w = 0.32, double dark = 0.6, double light = 0.28}) {
    if (!sees(w, 0.4)) return;
    line(p.shift(Offset(w * 0.7, w * 0.9)), w, _w.at(light), cap: StrokeCap.butt);
    line(p, w, _k.at(dark), cap: StrokeCap.butt);
  }

  void seamLine(
    double x0,
    double y0,
    double x1,
    double y1, {
    double w = 0.32,
    double dark = 0.6,
    double light = 0.28,
  }) => seam(
    Path()
      ..moveTo(x0, y0)
      ..lineTo(x1, y1),
    w: w,
    dark: dark,
    light: light,
  );

  // ---- matter

  /// A part of [stuff] in [color], with its light, its grain and its edges.
  void fill(
    Path p,
    Stuff stuff,
    Color color, {
    double bevel = 1.2,
    double grain = 1,
    bool shine = true,
    bool upright = false,
  }) {
    final r = p.getBounds();
    inside(p, () {
      switch (stuff) {
        case Stuff.gloss:
          sweep(
            p,
            [up(color, 0.24), up(color, 0.06), down(color, 0.1), down(color, 0.36), down(color, 0.22)],
            stops: [0, 0.3, 0.62, 0.93, 1],
            from: Alignment.topLeft,
            to: const Alignment(0.25, 1),
          );
          _side(p, r, 0.24);
          if (shine) _coat(r);
        case Stuff.pearl:
          sweep(
            p,
            [up(color, 0.55), up(color, 0.18), color, down(color, 0.14), up(color, 0.1)],
            stops: [0, 0.3, 0.55, 0.86, 1],
            from: Alignment.topLeft,
            to: const Alignment(0.3, 1),
          );
          c.drawPath(
            p,
            Paint()
              ..blendMode = BlendMode.softLight
              ..shader = _line(
                r,
                [
                  for (final x in [...BodyColours.pearls, ...BodyColours.pearls]) mix(x, color, 0.1).at(0.8),
                ],
                null,
                const Alignment(-1, -0.4),
                const Alignment(1, 0.7),
              ),
          );
          _band(p, 0.36, at: 0.2, wide: 0.16);
          _side(p, r, 0.13);
          _glitter(r, 0.5 * grain);
        case Stuff.satin:
          sweep(
            p,
            [up(color, 0.3), up(color, 0.42), up(color, 0.06), color, down(color, 0.2), down(color, 0.3)],
            stops: [0, 0.12, 0.42, 0.6, 0.9, 1],
            from: Alignment.topLeft,
            to: const Alignment(0.15, 1),
          );
          _side(p, r, 0.2);
          _dust(r, 0.05 * grain, 0.35);
        case Stuff.steel:
          sweep(
            p,
            [
              up(color, 0.62),
              up(color, 0.2),
              color,
              down(color, 0.17),
              up(color, 0.3),
              up(color, 0.05),
              down(color, 0.3),
            ],
            stops: [0, 0.18, 0.44, 0.5, 0.53, 0.74, 1],
            from: const Alignment(-0.1, -1),
            to: const Alignment(0.1, 1),
          );
          _side(p, r, 0.24);
          _hair(r, 0.05 * grain, 0.5, upright);
          _band(p, 0.5, at: 0.22, wide: 0.12);
        case Stuff.brushed:
          sweep(
            p,
            [up(color, 0.34), up(color, 0.08), color, down(color, 0.16), down(color, 0.26)],
            stops: [0, 0.28, 0.52, 0.84, 1],
            from: const Alignment(-0.4, -1),
            to: const Alignment(0.4, 1),
          );
          _side(p, r, 0.16);
          _hair(r, 0.17 * grain, 0.26, upright);
          _band(p, 0.42, at: 0.3, wide: 0.24);
          _band(p, 0.16, at: 0.74, wide: 0.12);
        case Stuff.metal:
          sweep(
            p,
            [up(color, 0.34), up(color, 0.14), color, down(color, 0.28), down(color, 0.42)],
            stops: [0, 0.16, 0.46, 0.88, 1],
            from: const Alignment(-0.3, -1),
            to: const Alignment(0.3, 1),
          );
          _side(p, r, 0.24);
          _band(p, 0.2, at: 0.2, wide: 0.2);
          _dust(r, 0.09 * grain, 0.42);
        case Stuff.plastic:
          sweep(
            p,
            [up(color, 0.24), up(color, 0.08), color, down(color, 0.2), down(color, 0.32)],
            stops: [0, 0.14, 0.45, 0.88, 1],
            from: const Alignment(-0.3, -1),
            to: const Alignment(0.3, 1),
          );
          _side(p, r, 0.17);
          _dust(r, 0.1 * grain, 0.5);
          _band(p, 0.14, at: 0.16, wide: 0.1);
        case Stuff.matte:
          sweep(
            p,
            [up(color, 0.15), up(color, 0.07), color, down(color, 0.25)],
            stops: [0, 0.3, 0.6, 1],
            from: const Alignment(-0.5, -1),
            to: const Alignment(0.5, 1),
          );
          _side(p, r, 0.1);
          _dust(r, 0.13 * grain, 0.36);
        case Stuff.rubber:
          sweep(
            p,
            [up(color, 0.16), up(color, 0.04), color, down(color, 0.22), down(color, 0.3)],
            stops: [0, 0.2, 0.5, 0.9, 1],
            from: const Alignment(-0.4, -1),
            to: const Alignment(0.4, 1),
          );
          _side(p, r, 0.2);
          _studs(r, color, 0.7 * grain);
        case Stuff.card:
          sweep(p, [up(color, 0.16), up(color, 0.05), color, down(color, 0.13)], stops: [0, 0.3, 0.7, 1]);
          _side(p, r, 0.1);
          _fibres(r, grain);
        case Stuff.leather:
          sweep(
            p,
            [up(color, 0.1), color, down(color, 0.3), down(color, 0.42)],
            stops: [0, 0.4, 0.86, 1],
            from: const Alignment(-0.4, -1),
            to: const Alignment(0.4, 1),
          );
          _pebbles(r, color, grain);
          // The light runs over the grain and not under it, so that it is as strong in the shade.
          sweep(
            p,
            [_w.at(0.1), _w.at(0), _k.at(0.24), _k.at(0.36)],
            stops: [0, 0.36, 0.86, 1],
            from: const Alignment(-0.4, -1),
            to: const Alignment(0.4, 1),
          );
          _side(p, r, 0.3);
          _band(p, 0.1, at: 0.2, wide: 0.2);
        case Stuff.wood:
          sweep(
            p,
            [up(color, 0.18), color, down(color, 0.16), down(color, 0.36)],
            stops: [0, 0.35, 0.7, 1],
            from: const Alignment(-0.4, -1),
            to: const Alignment(0.4, 1),
          );
          _rings(r, color, grain, upright);
          _side(p, r, 0.2);
          if (shine) _band(p, 0.22, at: 0.22, wide: 0.13);
        case Stuff.clear:
          sweep(
            p,
            [up(color, 0.7).at(0.42), color.at(0.2), color.at(0.3), down(color, 0.3).at(0.5)],
            stops: [0, 0.35, 0.7, 1],
          );
          _coat(r, strength: 0.8);
          line(p, 3.2, color.at(0.35), blur: 1);
          line(p, 1.1, up(color, 0.6).at(0.55));
      }
    });
    final soft = stuff == Stuff.matte || stuff == Stuff.rubber || stuff == Stuff.card;
    // Dark things need the light on their edges more than bright ones, else they melt into a dark page.
    final night = 1 - color.lightness.clamp(0, 0.5) * 2;
    edge(p, bevel, light: (soft ? 0.24 : 0.5) + 0.1 * night, dark: soft ? 0.35 : 0.5);
  }

  /// Darker to the left and right, as if the part were a little round.
  void _side(Path p, Rect r, double dark) => c.drawPath(
    p,
    Paint()
      ..shader = _line(
        r,
        [_k.at(dark * 0.45), _k.at(0), _k.at(0), _k.at(dark)],
        [0, 0.12, 0.68, 1],
        Alignment.centerLeft,
        Alignment.centerRight,
      ),
  );

  /// A soft bar of light across.
  void _band(Path p, double light, {required double at, required double wide}) {
    final r = p.getBounds();
    c.drawPath(
      p,
      Paint()
        ..shader = _line(
          r,
          [_w.at(0), _w.at(light), _w.at(0)],
          [max(0, at - wide), at, min(1, at + wide)],
          const Alignment(-1, -0.6),
          const Alignment(1, 0.6),
        ),
    );
  }

  /// The room in the clear lacquer: a bright window above, a thin light below.
  void _coat(Rect r, {double strength = 1}) {
    final i = min(r.shortestSide * 0.07, 2.2);
    final top = Path()
      ..moveTo(r.left + i, r.top + i * 0.8)
      ..lineTo(r.right - i, r.top + i * 0.8)
      ..lineTo(r.right - i, r.top + r.height * 0.2)
      ..quadraticBezierTo(r.left + r.width * 0.5, r.top + r.height * 0.3, r.left + i, r.top + r.height * 0.5)
      ..close();
    sweep(
      top,
      [_w.at(0.46 * strength), _w.at(0.07 * strength)],
      from: Alignment.topLeft,
      to: const Alignment(0.3, 1),
      blur: 0.25,
    );
    final low = Rect.fromLTRB(r.left, r.bottom - r.height * 0.16, r.right, r.bottom);
    c.drawRect(
      low,
      Paint()
        ..shader = _line(low, [_w.at(0), _w.at(0.16 * strength)], null, Alignment.topCenter, Alignment.bottomCenter),
    );
  }

  /// Fine lines of a brush.
  void _hair(Rect r, double strength, double pitch, bool upright) {
    if (!sees(pitch, 0.7) || strength <= 0) return;
    final step = max(pitch, 0.9 / px);
    for (final (color, a) in [(_w, 1.0), (_k, 0.8), (_w, 0.5), (_k, 0.45)]) {
      final long = upright ? r.height : r.width, side = upright ? r.width : r.height;
      final n = (side / step).ceil();
      final xy = Float32List(n * 4);
      for (var i = 0; i < n; i++) {
        final s = i * step + wild(0, step), a = wild(-0.5, 0.8) * long, b = a + wild(0.3, 1) * long;
        xy.setAll(
          i * 4,
          upright ? [r.left + s, r.top + a, r.left + s, r.top + b] : [r.left + a, r.top + s, r.left + b, r.top + s],
        );
      }
      c.drawRawPoints(ui.PointMode.lines, xy, _p(color.at(strength * a))..strokeWidth = step * 0.55);
    }
  }

  void _points(int n, double size, Color color, Offset Function(int) at) {
    final xy = Float32List(n * 2);
    for (var i = 0; i < n; i++) {
      final o = at(i);
      xy[i * 2] = o.dx;
      xy[i * 2 + 1] = o.dy;
    }
    c.drawRawPoints(
      ui.PointMode.points,
      xy,
      _p(color)
        ..strokeWidth = size
        ..strokeCap = StrokeCap.round,
    );
  }

  /// The fine skin of a mould or of powder paint.
  void _dust(Rect r, double strength, double pitch) {
    if (!sees(pitch, 1.1) || strength <= 0) return;
    final n = min(9000, (r.width * r.height / (pitch * pitch) * 0.55).round());
    Offset at(int _) => Offset(wild(r.left, r.right), wild(r.top, r.bottom));
    _points(n, pitch * 0.62, _k.at(strength), at);
    _points(n, pitch * 0.55, _w.at(strength * 0.8), at);
  }

  void _glitter(Rect r, double strength) {
    if (!sees(0.3, 0.6)) return;
    final n = (r.width * r.height * 0.5 * strength).round();
    Offset at(int _) => Offset(wild(r.left, r.right), wild(r.top, r.bottom));
    _points(n, 0.3, _w.at(0.55), at);
    _points(n ~/ 3, 0.42, _w.at(0.8), at);
  }

  /// Small round studs in rows.
  void _studs(Rect r, Color color, double strength) {
    const pitch = 1.9;
    if (!sees(pitch, 3) || strength <= 0) return;
    final cols = (r.width / pitch).ceil() + 1, rows = (r.height / (pitch * 0.87)).ceil() + 1;
    Offset at(int i) =>
        Offset(r.left + (i % cols + (i ~/ cols).isOdd.half) * pitch, r.top + (i ~/ cols) * pitch * 0.87);
    _points(cols * rows, 1.15, _k.at(0.42 * strength), (i) => at(i) + const Offset(0.18, 0.24));
    _points(cols * rows, 0.95, up(color, 0.09), at);
    _points(cols * rows, 0.4, _w.at(0.22 * strength), (i) => at(i) - const Offset(0.18, 0.2));
  }

  void _fibres(Rect r, double strength) {
    if (!sees(0.3, 0.6)) return;
    final n = min(900, (r.width * r.height * 0.22 * strength).round());
    for (final color in [_k.at(0.09), _w.at(0.16)]) {
      final xy = Float32List(n * 4);
      for (var i = 0; i < n; i++) {
        final x = wild(r.left, r.right), y = wild(r.top, r.bottom);
        xy.setAll(i * 4, [x, y, x + wild(-1, 1), y + wild(-0.35, 0.35)]);
      }
      c.drawRawPoints(ui.PointMode.lines, xy, _p(color)..strokeWidth = 0.2);
    }
  }

  /// The grain of leather: round cushions with dark valleys between them, never in a perfect row.
  void _pebbles(Rect r, Color color, double strength) {
    const pitch = 1.12;
    if (!sees(pitch, 1.9) || strength <= 0) return;
    c.drawRect(r, _p(down(color, 0.52 - 0.2 * color.lightness)));
    final cols = (r.width / pitch).ceil() + 1, rows = (r.height / (pitch * 0.85)).ceil() + 1;
    final at = [
      for (var i = 0; i < cols * rows; i++)
        Offset(
          r.left + (i % cols + (i ~/ cols).isOdd.half) * pitch + wild(-0.2, 0.2),
          r.top + (i ~/ cols) * pitch * 0.85 + wild(-0.18, 0.18),
        ),
    ];
    final hill = up(color, 0.03 + 0.05 * (1 - color.lightness));
    _points(at.length, 1.06, hill.at(0.92), (i) => at[i]);
    _points(at.length, 0.75, up(color, 0.13).at(0.6), (i) => at[i] - const Offset(0.1, 0.12));
    if (sees(0.3, 0.9))
      _points(at.length, 0.3, _w.at(0.12 + 0.12 * color.lightness), (i) => at[i] - const Offset(0.2, 0.24));
  }

  /// Year rings of a board, running around one or two knots.
  void _rings(Rect r, Color color, double strength, bool upright) {
    c.save();
    c.translate(r.left, r.top);
    if (upright) {
      c.translate(r.width, 0);
      c.rotate(pi / 2);
    }
    final w = upright ? r.height : r.width, h = upright ? r.width : r.height;
    final knots = [
      for (var i = 0; i < 2; i++) (wild(0.1, 0.9) * w, wild(0.15, 0.85) * h, wild(3, 6), wild(w * 0.1, w * 0.22)),
    ];
    final waves = (wild(0.02, 0.05), wild(0, 6), wild(0.4, 1.1));
    final step = max(0.62, 1.2 / px);
    for (var y = -4.0; y < h + 4; y += step * wild(0.6, 1.5)) {
      final path = Path();
      for (var i = 0; i <= 26; i++) {
        final x = w * i / 26;
        var v = y + sin(x * waves.$1 + waves.$2 + y * 0.05) * waves.$3;
        for (final (kx, ky, high, wide) in knots) {
          final d = y - ky;
          v += d.sign * high * exp(-pow((x - kx) / wide, 2)) * exp(-pow(d / (high * 1.7), 2));
        }
        i == 0 ? path.moveTo(x, v) : path.lineTo(x, v);
      }
      line(path, wild(0.14, 0.5), down(color, 0.75).at(wild(0.1, 0.42) * strength));
      if (dice.nextInt(3) == 0) line(path.shift(const Offset(0, 0.3)), 0.25, up(color, 0.4).at(0.2 * strength));
    }
    if (sees(0.2, 0.7)) {
      final n = (w * h * 0.12).round(), xy = Float32List(n * 4);
      for (var i = 0; i < n; i++) {
        final x = wild(0, w), y = wild(0, h);
        xy.setAll(i * 4, [x, y, x + wild(0.6, 2.4), y]);
      }
      c.drawRawPoints(ui.PointMode.lines, xy, _p(down(color, 0.85).at(0.3 * strength))..strokeWidth = 0.16);
    }
    c.restore();
  }

  // ---- words

  TextPainter _say(String s, double size, Color color, double weight, double width, double space) => TextPainter(
    text: TextSpan(
      text: s,
      style: YfType.make(size, weight, width: width, height: 1, tracking: space).copyWith(color: color),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  /// A small neutral engraving. [at] is its middle.
  void word(
    String s,
    Offset at,
    double size,
    Color color, {
    double weight = 620,
    double width = 90,
    double space = 0.1,
    double angle = 0,
    double cutIn = 0,
  }) {
    if (!sees(size, 4.2)) return;
    final t = _say(s, size, color, weight, width, space);
    turned(at, angle, () {
      final o = Offset(-t.width / 2, -t.height / 2);
      if (cutIn > 0) {
        final under = _say(s, size, _w.at(cutIn), weight, width, space);
        under.paint(c, o + Offset(size * 0.04, size * 0.06));
        under.dispose();
      }
      t.paint(c, o);
    });
    t.dispose();
  }

  /// Words around a ring, their middle at [angle] (up is -90 degrees).
  void around(
    String s,
    Offset at,
    double r,
    double size,
    Color color, {
    double angle = -pi / 2,
    double space = 0.35,
    double weight = 560,
    bool inwards = false,
  }) {
    if (!sees(size, 4)) return;
    final letters = [for (final l in s.split('')) _say(l, size, color, weight, 95, 0)];
    double wide(TextPainter t) => t.width + space * size * 0.4;
    final whole = letters.fold(0.0, (v, t) => v + wide(t)) / r;
    var a = angle - (inwards ? -whole : whole) / 2;
    for (final t in letters) {
      final step = wide(t) / r * (inwards ? -1 : 1);
      a += step / 2;
      turned(turn(at, r, a), a + (inwards ? -pi / 2 : pi / 2), () => t.paint(c, Offset(-t.width / 2, -t.height / 2)));
      a += step / 2;
      t.dispose();
    }
  }
}

extension on bool {
  double get half => this ? 0.5 : 0;
}
