import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/widgets.dart' show IconData;

import '../core/cameras.dart';
import 'colours.dart';
import 'layout.dart';
import 'pen.dart';

export 'dart:math' show pi, cos, sin, tan, sqrt, min, max;

export 'package:flutter/painting.dart';

export 'colours.dart';
export 'layout.dart';
export 'pen.dart';

/// How a ring of a lens is made.
enum Ring { metal, black, cup, knurl, ribs, gloss, words, paint, grooves }

/// A ring: how far out it reaches (1 is the whole lens), how it is made, and its colour.
typedef Hoop = (double, Ring, Color);

/// The parts of a camera. Everything is drawn with the [Pen], so everything stands in the same light.
class Kit extends Pen {
  Kit(Canvas c, double px, this.look, {this.id = '', this.flashes = true, this.ratio = 0.75})
    : super(c, px, _seed('$id${look.special}'));

  final String id;
  final BodyLook look;

  /// A camera that somebody made: it takes the shape, but not what is written on the camera the shape comes from.
  bool get own => id.isEmpty;

  /// Whether the camera has a flash.
  final bool flashes;

  /// Width to height of its pictures when the phone stands upright.
  final double ratio;

  late final Color a = Color(look.main), b = Color(look.second);
  late final Stuff stuff = Stuff.of(look.material);

  /// Set by a drawing that has a switch for the flash and a key for all cameras.
  bool hasBoth = false;

  /// A camera without a flash gets a key for all cameras where the switch would be, and the other way round.
  BodyUse fitting(BodyUse use) => switch (use) {
    BodyUse.flash when !flashes => BodyUse.cameras,
    BodyUse.cameras when flashes && !hasBoth => BodyUse.flash,
    _ => use,
  };

  /// Working parts, drawn after everything else because they move.
  final moving = <void Function(BodyState)>[];
  final controls = <BodyControl>[];
  Rect picture = Rect.zero;
  double pictureRound = 0;

  /// The largest picture of this camera in a room of [w] by [h], its upper edge at [top].
  Rect fitted(double top, {double w = 84, double h = 112, double x = 50}) {
    final wide = min(w, h * ratio);
    return Rect.fromLTWH(x - wide / 2, top, wide, wide / ratio);
  }

  /// The outline of the last body, for what must stay on it.
  Path? shell;

  static int _seed(String s) => s.codeUnits.fold(7, (v, u) => (v * 31 + u) & 0x3FFFFFFF);

  static const _w = BodyColours.light;
  static const _k = BodyColours.deep;

  /// Ink that can be read on a colour.
  Color inkOn(Color c) => c.lightness > 0.27 ? down(c, 0.82) : up(c, 0.72);

  // ---- shells

  /// A body seen from the front and a little from above: its top lies behind [face] as a lighter strip.
  void block(
    Path face, {
    Stuff? of,
    Color? color,
    Color? top,
    double deep = 2.6,
    double bevel = 1.2,
    bool shine = true,
    bool upright = false,
  }) {
    final m = of ?? stuff, k = color ?? a;
    shell = face;
    if (deep > 0) {
      final behind = Path();
      for (var i = 0.0; i <= deep; i += 0.65) {
        behind.addPath(face, Offset(0, -i));
      }
      final r = behind.getBounds();
      sweep(
        behind,
        [up(top ?? k, 0.5), up(top ?? k, 0.22), down(top ?? k, 0.12)],
        from: Alignment.topLeft,
        to: const Alignment(1, -0.4),
        over: r,
      );
      inside(behind, () => line(face.shift(Offset(0, -deep)), 0.5, _w.at(0.5)));
      cast(face.shift(const Offset(0, -1.2)), high: 0.4, dark: 0.35);
    }
    fill(face, m, k, bevel: bevel, shine: shine, upright: upright);
  }

  /// A part that lies on another one.
  void plate(
    Path p, {
    Stuff? of,
    Color? color,
    double high = 1,
    double bevel = 0.8,
    bool shine = true,
    double dark = 0.5,
    bool upright = false,
  }) {
    cast(p, high: high, dark: dark);
    fill(p, of ?? stuff, color ?? a, bevel: bevel, shine: shine, upright: upright);
  }

  /// Ribs next to each other, for a thumb.
  void ribs(
    Rect r,
    int n,
    Color color, {
    bool upright = true,
    double gap = 0.35,
    Stuff of = Stuff.plastic,
    double round = 0.8,
  }) {
    final step = (upright ? r.width : r.height) / n;
    for (var i = 0; i < n; i++) {
      final q = upright
          ? Rect.fromLTWH(r.left + i * step + step * gap / 2, r.top, step * (1 - gap), r.height)
          : Rect.fromLTWH(r.left, r.top + i * step + step * gap / 2, r.width, step * (1 - gap));
      final p = box(q.left, q.top, q.width, q.height, round);
      cast(p, high: 0.5, dark: 0.5);
      sweep(
        p,
        [up(color, 0.42), up(color, 0.05), down(color, 0.38)],
        from: upright ? Alignment.centerLeft : Alignment.topCenter,
        to: upright ? Alignment.centerRight : Alignment.bottomCenter,
      );
    }
  }

  /// Thin cuts, for a sound or for warm air.
  void slits(Rect r, int n, {bool upright = false}) {
    if (!sees((upright ? r.width : r.height) / n, 2)) return;
    for (var i = 0; i < n; i++) {
      final step = (upright ? r.width : r.height) / n;
      final p = upright
          ? box(r.left + i * step + step * 0.25, r.top, step * 0.5, r.height, 9)
          : box(r.left, r.top + i * step + step * 0.25, r.width, step * 0.5, 9);
      hole(p, deep: 0.3);
    }
  }

  /// A field of small round holes.
  void grille(Rect r, int cols, int rows, {double size = 0.34, bool round = false}) {
    if (!sees(size, 0.7)) return;
    for (var y = 0; y < rows; y++) {
      for (var x = 0; x < cols; x++) {
        final u = cols == 1 ? 0.0 : x / (cols - 1) * 2 - 1, v = rows == 1 ? 0.0 : y / (rows - 1) * 2 - 1;
        if (round && u * u + v * v > 1.08) continue;
        final o = Offset(r.center.dx + u * r.width / 2, r.center.dy + v * r.height / 2);
        flat(disc(o + const Offset(0.1, 0.14), size), _w.at(0.3));
        flat(disc(o, size), _k.at(0.85));
      }
    }
  }

  void screw(Offset at, double r, {Color color = BodyColours.steel, double angle = 0.6, bool cross = false}) {
    if (!sees(r, 1)) return;
    flat(disc(at + Offset(r * 0.12, r * 0.18), r * 1.15), _k.at(0.45));
    _hoop(at, r, Ring.metal, color);
    for (final x in cross ? [angle, angle + pi / 2] : [angle]) {
      stroke(
        turn(at, r * 0.72, x) + Offset(0, r * 0.12),
        turn(at, -r * 0.72, x) + Offset(0, r * 0.12),
        r * 0.3,
        _w.at(0.4),
      );
      stroke(turn(at, r * 0.72, x), turn(at, -r * 0.72, x), r * 0.3, _k.at(0.8));
    }
  }

  void rivet(Offset at, double r, Color color) {
    if (!sees(r, 0.8)) return;
    cast(disc(at, r), high: r * 0.6);
    c.drawCircle(
      at,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          at - Offset(r * 0.35, r * 0.4),
          r * 1.5,
          [up(color, 0.75), color, down(color, 0.6)],
          [0, 0.45, 1],
        ),
    );
  }

  /// A cord or a strap along a line.
  void cord(Path p, double w, Color color, {bool flatStrap = false, bool stitched = false}) {
    line(p.shift(Offset(w * 0.25, w * 0.5)), w, _k.at(0.35), blur: w * 0.35);
    line(p, w, down(color, 0.5));
    line(p.shift(Offset(-w * 0.06, -w * 0.06)), w * 0.74, color);
    line(p.shift(Offset(-w * 0.16, -w * 0.18)), w * 0.24, up(color, flatStrap ? 0.16 : 0.45).at(0.8));
    if (stitched && sees(0.3, 0.6)) {
      for (final m in p.computeMetrics()) {
        for (var d = 0.0; d < m.length; d += 1.9) {
          line(m.extractPath(d, d + 1.1), 0.3, up(color, 0.6).at(0.8));
        }
      }
    }
  }

  /// Stitches of thread along a line.
  void stitches(Path p, Color color, {double pitch = 2, double w = 0.36}) {
    if (!sees(w, 0.7)) return;
    for (final m in p.computeMetrics()) {
      for (var d = 0.4; d < m.length; d += pitch) {
        final s = m.extractPath(d, d + pitch * 0.62);
        line(s.shift(const Offset(0.12, 0.2)), w, _k.at(0.55));
        line(s, w, color);
      }
    }
  }

  /// A ring for the strap, at the side of a body.
  void lug(Offset at, {double r = 1.9, Color color = BodyColours.chrome}) {
    line(disc(at + const Offset(0.3, 0.6), r), 0.75, _k.at(0.4), blur: 0.4);
    line(disc(at, r), 0.8, down(color, 0.45));
    line(Path()..addArc(Rect.fromCircle(center: at, radius: r), pi * 0.75, pi), 0.5, up(color, 0.6));
  }

  /// A rope of twisted strands.
  void rope(Path p, double w, Color color) {
    cord(p, w, color);
    if (!sees(w, 3)) return;
    for (final m in p.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += w * 0.5) {
        final t = m.getTangentForOffset(d);
        if (t == null) continue;
        final n = Offset(-t.vector.dy, t.vector.dx) * w * 0.42, on = t.vector * w * 0.4;
        stroke(t.position - n - on, t.position + n + on, 0.22, _k.at(0.4));
        stroke(
          t.position - n - on + const Offset(0.25, 0.25),
          t.position + n + on + const Offset(0.25, 0.25),
          0.18,
          _w.at(0.4),
        );
      }
    }
  }

  /// Spots where the paint is gone and metal shines through. Each has a place and a size.
  void worn(List<(double, double, double)> spots, Color metal) {
    for (final (x, y, size) in spots) {
      final n = 15, p = Path(), wide = wild(1.1, 1.9);
      for (var i = 0; i < n; i++) {
        final a = i * 2 * pi / n, r = size * wild(0.55, 1);
        final o = Offset(x + cos(a) * r * wide, y + sin(a) * r * 0.62);
        i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
      }
      p.close();
      // Only where the body is: the paint cannot be gone in the air.
      final on = shell == null ? p : both(p, shell!);
      line(on, 0.7, down(metal, 0.7).at(0.6));
      sweep(on, [up(metal, 0.6), metal, down(metal, 0.3)]);
      if (sees(0.3)) {
        inside(shell ?? p, () {
          for (var i = 0; i < 5; i++) {
            final o = Offset(x + wild(-size, size) * 2, y + wild(-size, size));
            stroke(o, o + Offset(wild(0.6, 2.6), wild(-0.4, 0.4)), 0.22, up(metal, 0.3).at(0.8));
          }
        });
      }
    }
  }

  /// The leaf of an oak.
  void leaf(Offset at, double r, Color color) {
    final p = Path()..moveTo(at.dx, at.dy + r);
    for (final side in [-1.0, 1.0]) {
      p.moveTo(at.dx, at.dy + r);
      for (var i = 0; i < 4; i++) {
        final y = at.dy + r * (0.62 - i * 0.44), w = r * [0.42, 0.66, 0.6, 0.3][i];
        p.quadraticBezierTo(at.dx + side * w * 1.5, y + r * 0.1, at.dx + side * w * 0.45, y - r * 0.3);
      }
      p.lineTo(at.dx, at.dy - r);
    }
    line(p, 0.6, _w.at(0.4));
    line(p.shift(const Offset(-0.15, -0.2)), 0.5, color);
    stroke(at + Offset(0, r * 1.05), at - Offset(0, r * 0.7), 0.4, color);
  }

  /// A strip of sticky tape.
  void tape(Offset at, double w, double h, double angle, {Color color = BodyColours.tape}) => turned(at, angle, () {
    final p = Path()..moveTo(-w / 2, -h / 2);
    for (var i = 0; i <= 6; i++) {
      p.lineTo(w / 2 + (i.isEven ? 0.35 : -0.25), -h / 2 + h * i / 6);
    }
    for (var i = 6; i >= 0; i--) {
      p.lineTo(-w / 2 + (i.isEven ? 0.3 : -0.3), -h / 2 + h * i / 6);
    }
    p.close();
    cast(p, high: 0.5, dark: 0.5);
    sweep(
      p,
      [up(color, 0.26), up(color, 0.05), up(color, 0.16), color],
      stops: [0, 0.35, 0.5, 1],
      from: Alignment.topLeft,
      to: Alignment.bottomRight,
    );
    if (sees(0.3)) {
      inside(p, () {
        for (var i = 0; i < 5; i++) {
          final x = wild(-w / 2, w / 2);
          stroke(Offset(x, -h / 2), Offset(x + wild(-1, 1), h / 2), 0.22, _w.at(0.13));
        }
      });
    }
  });

  /// A round lamp.
  void lamp(Offset at, double r, Color color, {bool on = true}) {
    flat(disc(at + Offset(r * 0.15, r * 0.25), r * 1.3), _w.at(0.25));
    flat(disc(at, r * 1.25), down(color, 0.85));
    c.drawCircle(
      at,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          at - Offset(r * 0.3, r * 0.35),
          r * 1.5,
          [up(color, on ? 0.75 : 0.3), on ? color : down(color, 0.4), down(color, 0.65)],
          [0, 0.4, 1],
        ),
    );
    if (on) glow(at, r * 3.2, color, strength: 0.7);
    flat(oval(Rect.fromCenter(center: at - Offset(r * 0.3, r * 0.4), width: r * 0.7, height: r * 0.4)), _w.at(0.75));
  }

  /// A round body, or with [flat] only a pillow.
  void ball(Offset at, double r, Color color, {bool flat = false}) {
    c.drawCircle(
      at,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          at - Offset(r * 0.34, r * 0.42),
          r * 1.55,
          flat
              ? [up(color, 0.32), color, down(color, 0.22), down(color, 0.35)]
              : [up(color, 0.6), up(color, 0.12), down(color, 0.3), down(color, 0.68)],
          [0, 0.36, 0.78, 1],
        ),
    );
    if (!flat) {
      c.drawOval(
        Rect.fromCenter(center: at - Offset(r * 0.36, r * 0.52), width: r * 0.62, height: r * 0.36),
        Paint()
          ..color = _w.at(0.7)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.07),
      );
      line(
        Path()..addArc(Rect.fromCircle(center: at, radius: r * 0.94), 0.1, pi * 0.6),
        r * 0.05,
        _w.at(0.22),
        blur: r * 0.03,
      );
    }
    edge(disc(at, r), min(1.2, r * 0.12), light: 0.4, dark: 0.35);
  }

  /// A small toothed wheel.
  void gear(Offset at, double r, Color color, int teeth) {
    final p = Path()
      ..addPolygon([for (var i = 0; i < teeth * 4; i++) turn(at, i % 4 < 2 ? r : r * 0.84, i * pi / teeth / 2)], true);
    cast(p, high: 0.9);
    sweep(p, [up(color, 0.6), color, down(color, 0.5)]);
    line(disc(at, r * 0.62), r * 0.08, _k.at(0.35));
    for (var i = 0; i < 4; i++) {
      flat(disc(turn(at, r * 0.42, i * pi / 2 + 0.4), r * 0.13), _k.at(0.6));
    }
    rivet(at, r * 0.18, up(color, 0.3));
  }

  // ---- lenses

  ui.Gradient _round(Offset at, Color k, {double strength = 1, bool cup = false}) {
    final lit = up(k, 0.62 * strength), half = up(k, 0.26 * strength), dark = down(k, 0.5 * strength);
    // The angle 45 degrees looks to the lower right, 225 to the lamp.
    return ui.Gradient.sweep(
      at,
      cup
          ? [k, lit, k, down(k, 0.3), down(k, 0.55), down(k, 0.65), down(k, 0.35), k]
          : [k, half, k, dark, k, lit, k, dark, k],
      cup ? [0, 0.125, 0.27, 0.42, 0.56, 0.66, 0.85, 1] : [0, 0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875, 1],
    );
  }

  void _hoop(Offset at, double r, Ring kind, Color k) {
    final p = disc(at, r);
    void shade(ui.Gradient g) => c.drawCircle(at, r, Paint()..shader = g);
    switch (kind) {
      case Ring.metal:
        shade(_round(at, k));
      case Ring.gloss:
        shade(_round(at, k, strength: 0.55));
        if (sees(r * 0.1))
          line(
            Path()..addArc(Rect.fromCircle(center: at, radius: r * 0.955), pi * 1.08, pi * 0.42),
            r * 0.035,
            _w.at(0.6),
            blur: 0.12,
          );
      case Ring.paint:
        shade(_round(at, k, strength: 0.4));
      case Ring.words || Ring.black:
        shade(_round(at, k, strength: 0.28));
      case Ring.cup:
        shade(_round(at, k, cup: true, strength: 0.8));
      case Ring.grooves:
        shade(_round(at, k, cup: true, strength: 0.7));
        if (sees(r * 0.05, 1.3)) {
          for (var i = 1; i <= 7; i++) {
            line(disc(at, r * (1 - i * 0.045)), r * 0.012, _k.at(0.5));
            line(
              Path()..addArc(Rect.fromCircle(center: at, radius: r * (0.985 - i * 0.045)), -0.3, pi * 0.7),
              r * 0.01,
              _w.at(0.2),
            );
          }
        }
      case Ring.knurl || Ring.ribs:
        shade(_round(at, k, strength: 0.5));
        final n = kind == Ring.knurl ? (r * 9).round() : (r * 2.6).round();
        if (sees(2 * pi * r / n, 1.7)) {
          final deep = r * (kind == Ring.knurl ? 0.075 : 0.1), w = 2 * pi * r / n;
          for (var i = 0; i < n; i++) {
            final x = i * 2 * pi / n + spin;
            final lit = (cos(x - pi * 1.25) + 1) / 2;
            stroke(turn(at, r - deep, x), turn(at, r - 0.1, x), w * 0.42, _k.at(0.62));
            stroke(
              turn(at, r - deep, x + w / r * 0.45),
              turn(at, r - 0.1, x + w / r * 0.45),
              w * 0.34,
              _w.at(0.08 + 0.42 * lit * lit),
            );
          }
        }
    }
    // The edge of the ring catches the lamp on one side and a little of the room on the other.
    final arc = Rect.fromCircle(center: at, radius: r - 0.12);
    if (!sees(0.22, 0.4)) return;
    line(p, 0.3, _k.at(0.6));
    line(Path()..addArc(arc, pi * 0.95, pi * 0.62), 0.3, _w.at(0.55));
    line(Path()..addArc(arc, -pi * 0.02, pi * 0.55), 0.24, _w.at(0.2));
  }

  /// A lens. [hoops] go from the outside to the inside, [glass] is the size of the front glass.
  void lens(
    Offset at,
    double r,
    List<Hoop> hoops, {
    double glass = 0.5,
    Color one = BodyColours.violet,
    Color two = BodyColours.amber,
    double high = 2.4,
    String? words,
    double wordsAt = 0.8,
    double wordSize = 1.5,
    Color wordColor = BodyColours.bone,
  }) {
    cast(disc(at, r), high: high, dark: 0.62);
    if (high > 2) cast(disc(at, r * 0.97), high: high * 0.4, dark: 0.5);
    for (final (size, kind, color) in hoops) {
      _hoop(at, r * size, kind, color);
    }
    if (words != null) around(words, at, r * wordsAt, wordSize, wordColor.at(0.85));
    this.glass(at, r * glass, one: one, two: two);
  }

  /// A tube that comes towards us: one step in front of the other, each a little lower and more to the right.
  Offset tube(Offset at, List<Hoop> steps, double r, {double step = 1, Offset way = const Offset(0.5, 0.75)}) {
    cast(disc(at, r), high: 3.2, dark: 0.6);
    var o = at;
    for (final (size, kind, color) in steps) {
      final n = max(2, (step * 2.4).round());
      for (var i = 0; i < n; i++) {
        c.drawCircle(o, r * size, Paint()..shader = _round(o, down(color, 0.14), strength: 0.9));
        o += way * (step / n);
      }
      _hoop(o, r * size, kind, color);
    }
    return o;
  }

  /// Glass: deep and dark, with rings of the lenses behind, colours of the coating and the lamp in it.
  void glass(Offset at, double r, {Color one = BodyColours.violet, Color two = BodyColours.amber, double iris = 0.34}) {
    final p = disc(at, r);
    final rim = Rect.fromCircle(center: at, radius: r);
    c.drawCircle(
      at,
      r,
      Paint()
        ..shader = ui.Gradient.radial(
          at + Offset(r * 0.12, r * 0.16),
          r * 1.05,
          [_k, BodyColours.glass, mix(BodyColours.glassEdge, one, 0.25)],
          [0, 0.55, 1],
        ),
    );
    inside(p, () {
      if (sees(r, 4)) {
        for (final (k, a) in [(0.8, 0.34), (0.62, 0.42), (0.47, 0.3)]) {
          final o = at + Offset(r, r * 1.2) * (1 - k) * 0.12;
          c.drawCircle(
            o,
            r * k,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * 0.045
              ..shader = ui.Gradient.sweep(
                o,
                [two.at(a), _w.at(0.04), _w.at(0.02), one.at(a), one.at(a * 0.4), two.at(a)],
                [0, 0.25, 0.45, 0.62, 0.8, 1],
              ),
          );
        }
        // The leaves in the middle.
        final leaves = Path()..addPolygon([for (var i = 0; i < 7; i++) turn(at, r * iris, i * 2 * pi / 7 + 0.2)], true);
        c.drawPath(leaves, Paint()..shader = ui.Gradient.radial(at, r * iris, [_k, down(one, 0.88)], [0.3, 1]));
        if (sees(r, 14)) line(leaves, r * 0.016, _w.at(0.14));
      }
      void shine(Offset o, double w, double h, Color k, double alpha, double blur) => c.drawOval(
        Rect.fromCenter(center: at + o * r, width: w * r, height: h * r),
        Paint()
          ..blendMode = BlendMode.plus
          ..color = k.at(alpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur * r),
      );
      shine(const Offset(-0.34, -0.42), 1.3, 0.9, one, 0.42, 0.2);
      shine(const Offset(0.36, 0.5), 0.95, 0.5, two, 0.36, 0.14);
      shine(const Offset(0.1, 0.18), 0.34, 0.26, one, 0.35, 0.07);
      // The window of the room, bent by the glass.
      final window = both(
        Path()..addOval(Rect.fromCircle(center: at, radius: r * 0.86)),
        cut(
          Path()..addOval(Rect.fromCircle(center: at + Offset(-r * 0.02, -r * 0.02), radius: r * 0.86)),
          Path()..addOval(Rect.fromCircle(center: at + Offset(r * 0.3, r * 0.36), radius: r * 0.92)),
        ),
      );
      c.drawPath(
        window,
        Paint()
          ..shader = ui.Gradient.sweep(
            at,
            [_w.at(0), _w.at(0), _w.at(0.62), _w.at(0.5), _w.at(0), _w.at(0)],
            [0, 0.53, 0.585, 0.665, 0.73, 1],
          )
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.018),
      );
    });
    if (sees(r, 5)) {
      c.drawOval(
        Rect.fromCenter(center: at + Offset(-r * 0.4, -r * 0.44), width: r * 0.2, height: r * 0.13),
        Paint()
          ..color = _w.at(0.92)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.02),
      );
      c.drawCircle(at + Offset(r * 0.42, r * 0.46), r * 0.05, Paint()..color = _w.at(0.5));
    } else {
      c.drawCircle(at + Offset(-r * 0.34, -r * 0.36), r * 0.2, Paint()..color = _w.at(0.8));
    }
    line(Path()..addArc(rim, pi * 0.9, pi * 0.75), max(0.2, r * 0.035), _k.at(0.6));
    line(Path()..addArc(rim, -0.2, pi * 0.65), max(0.18, r * 0.025), _w.at(0.32));
  }

  /// A front glass that stands out like half a ball.
  void dome(Offset at, double r, {Color one = BodyColours.blue, Color two = BodyColours.amber}) {
    cast(disc(at, r), high: 1.6);
    glass(at, r, one: one, two: two, iris: 0.2);
    inside(disc(at, r), () {
      // The room is bent around the ball: a horizon, and a window with a cross.
      c.drawOval(
        Rect.fromCenter(center: at + Offset(0, r * 0.62), width: r * 1.9, height: r * 0.9),
        Paint()
          ..blendMode = BlendMode.plus
          ..color = one.at(0.22)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.05),
      );
      final pane = Path()
        ..moveTo(at.dx - r * 0.72, at.dy - r * 0.28)
        ..quadraticBezierTo(at.dx - r * 0.66, at.dy - r * 0.62, at.dx - r * 0.3, at.dy - r * 0.76)
        ..quadraticBezierTo(at.dx - r * 0.18, at.dy - r * 0.56, at.dx - r * 0.2, at.dy - r * 0.34)
        ..quadraticBezierTo(at.dx - r * 0.42, at.dy - r * 0.32, at.dx - r * 0.72, at.dy - r * 0.28)
        ..close();
      sweep(pane, [_w.at(0.95), _w.at(0.35)], blur: r * 0.012);
      stroke(
        Offset(at.dx - r * 0.5, at.dy - r * 0.72),
        Offset(at.dx - r * 0.44, at.dy - r * 0.28),
        r * 0.03,
        BodyColours.glass.at(0.6),
      );
      stroke(
        Offset(at.dx - r * 0.72, at.dy - r * 0.48),
        Offset(at.dx - r * 0.18, at.dy - r * 0.54),
        r * 0.03,
        BodyColours.glass.at(0.6),
      );
      line(
        Path()..addArc(Rect.fromCircle(center: at, radius: r * 0.93), 0.15, pi * 0.55),
        r * 0.07,
        mix(two, _w, 0.4).at(0.5),
        blur: r * 0.05,
      );
    });
  }

  // ---- windows and lights on the front

  /// The glass of a flash, with the bright tube and fine lines in front.
  void flash(Rect r, {Color frame = BodyColours.chrome, double rim = 0.7, double round = 1, Color? tint}) {
    final outer = box(r.left - rim, r.top - rim, r.width + rim * 2, r.height + rim * 2, round + rim);
    cast(outer, high: 0.7, dark: 0.4);
    sweep(outer, [up(frame, 0.55), frame, down(frame, 0.4), up(frame, 0.2)]);
    final p = box(r.left, r.top, r.width, r.height, round);
    final lit = tint == null ? BodyColours.flash : mix(BodyColours.flash, tint, 0.6);
    final shade = tint == null ? BodyColours.flashShade : mix(BodyColours.flashShade, tint, 0.75);
    sweep(
      p,
      [down(shade, 0.4), lit, shade, lit, down(shade, 0.3)],
      stops: [0, 0.28, 0.5, 0.72, 1],
      from: Alignment.topCenter,
      to: Alignment.bottomCenter,
    );
    inside(p, () {
      final tube = r.height * 0.13;
      stroke(r.centerLeft + Offset(r.width * 0.08, 0), r.centerRight - Offset(r.width * 0.08, 0), tube, _w.at(0.95));
      if (sees(0.7, 1.6)) {
        for (var x = r.left; x < r.right; x += 0.7) {
          stroke(Offset(x, r.top), Offset(x, r.bottom), 0.16, _k.at(0.16));
          stroke(Offset(x + 0.25, r.top), Offset(x + 0.25, r.bottom), 0.14, _w.at(0.3));
        }
      }
      sweep(
        poly([r.left, r.top, r.left + r.width * 0.55, r.top, r.left + r.width * 0.25, r.bottom, r.left, r.bottom]),
        [_w.at(0.75), _w.at(0.05)],
      );
    });
    edge(p, 0.5, sunk: true, dark: 0.55);
  }

  /// A flash in a round bowl of bright metal.
  void bowl(Offset at, double r, {Color color = BodyColours.chrome, Color? tint}) {
    cast(disc(at, r), high: 1.6);
    _hoop(at, r, Ring.metal, color);
    _hoop(at, r * 0.93, Ring.cup, up(color, 0.3));
    if (sees(r * 0.1)) {
      for (var i = 0; i < 28; i++) {
        final x = i * 2 * pi / 28;
        stroke(turn(at, r * 0.3, x), turn(at, r * 0.9, x), r * 0.018, (i.isEven ? _w : _k).at(0.22));
      }
    }
    glow(at, r * 0.85, _w, strength: 0.8);
    lamp(at, r * 0.2, tint ?? BodyColours.flash, on: false);
    line(
      Path()..addArc(Rect.fromCircle(center: at, radius: r * 0.7), pi * 1.05, pi * 0.4),
      r * 0.07,
      _w.at(0.7),
      blur: r * 0.03,
    );
  }

  /// A window one looks through or out of.
  void window(
    Rect r, {
    Color frame = BodyColours.black,
    double rim = 0.8,
    double round = 0.8,
    Color tint = BodyColours.blue,
    bool bright = false,
  }) {
    final outer = box(r.left - rim, r.top - rim, r.width + rim * 2, r.height + rim * 2, round + rim * 0.8);
    cast(outer, high: 0.6, dark: 0.4);
    fill(outer, Stuff.satin, frame, bevel: 0.4, grain: 0);
    final p = box(r.left, r.top, r.width, r.height, round);
    sweep(
      p,
      bright ? [up(tint, 0.6), up(tint, 0.85), up(tint, 0.3)] : [down(tint, 0.7), _k, mix(_k, tint, 0.3)],
      from: Alignment.topLeft,
      to: Alignment.bottomRight,
    );
    inside(p, () {
      sweep(
        poly([r.left, r.top, r.left + r.width * 0.62, r.top, r.left + r.width * 0.22, r.bottom, r.left, r.bottom]),
        [_w.at(0.62), _w.at(0.08)],
      );
      c.drawOval(
        Rect.fromCenter(
          center: r.bottomRight - Offset(r.width * 0.2, r.height * 0.15),
          width: r.width * 0.7,
          height: r.height * 0.6,
        ),
        Paint()
          ..blendMode = BlendMode.plus
          ..color = tint.at(0.35)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, r.shortestSide * 0.16),
      );
    });
    edge(p, 0.45, sunk: true, dark: 0.9, light: 0.3);
  }

  /// A small display of grey green glass with dark signs.
  void display(
    Rect r, {
    String words = '24',
    Color frame = BodyColours.black,
    Color glass = BodyColours.display,
    double? size,
  }) {
    hole(box(r.left - 0.6, r.top - 0.6, r.width + 1.2, r.height + 1.2, 1.2), color: frame);
    final p = box(r.left, r.top, r.width, r.height, 0.7);
    sweep(p, [down(glass, 0.18), glass, up(glass, 0.2)]);
    word(
      words,
      r.center + const Offset(0.16, 0.2),
      size ?? r.height * 0.72,
      BodyColours.displayInk.at(0.25),
      weight: 700,
      width: 84,
    );
    word(words, r.center, size ?? r.height * 0.72, BodyColours.displayInk, weight: 700, width: 84);
    edge(p, 0.6, sunk: true, dark: 0.55);
    sweep(poly([r.left, r.top, r.left + r.width * 0.5, r.top, r.left + r.width * 0.2, r.bottom, r.left, r.bottom]), [
      _w.at(0.3),
      _w.at(0.02),
    ]);
  }

  // ---- what stands on top, seen from the side

  /// A round knob or dial seen from the side.
  void knob(double x, double bottom, double w, double h, Color color, {bool knurled = true, double cap = 0.0}) {
    final p = box2(x - w / 2, bottom - h, w, h, min(0.9, h / 3), 0.2);
    cast(p, high: 0.6, dark: 0.4);
    sweep(
      p,
      [
        down(color, 0.4),
        up(color, 0.15),
        up(color, 0.68),
        color,
        down(color, 0.35),
        down(color, 0.6),
        down(color, 0.3),
      ],
      stops: [0, 0.14, 0.27, 0.46, 0.75, 0.93, 1],
      from: Alignment.centerLeft,
      to: Alignment.centerRight,
    );
    if (knurled && sees(0.6, 1.4)) {
      inside(p, () {
        final n = (w * 2.2).round();
        for (var i = 0; i <= n; i++) {
          // Lines come closer at the sides, because the knob is round.
          final q = x + sin((i / n - 0.5) * pi) * w / 2;
          stroke(Offset(q, bottom - h + 0.5), Offset(q, bottom - 0.25), 0.2, _k.at(0.45));
          stroke(Offset(q + 0.22, bottom - h + 0.5), Offset(q + 0.22, bottom - 0.25), 0.14, _w.at(0.25));
        }
      });
    }
    final lid = box(x - w / 2 + 0.1, bottom - h, w - 0.2, min(0.8, h * 0.3), 0.4);
    sweep(lid, [up(color, 0.75), up(color, 0.3)], from: Alignment.centerLeft, to: Alignment.centerRight);
    if (cap > 0) flat(box(x - cap / 2, bottom - h - 0.7, cap, 0.9, 0.4), up(color, 0.3));
  }

  /// The shoe for a flash, seen from the front.
  void shoe(double x, double bottom, {double w = 9, Color color = BodyColours.steel}) {
    final p = Path()
      ..moveTo(x - w / 2, bottom)
      ..lineTo(x - w / 2, bottom - 2)
      ..lineTo(x - w / 2 + 2, bottom - 2)
      ..lineTo(x - w / 2 + 2, bottom - 1.1)
      ..lineTo(x + w / 2 - 2, bottom - 1.1)
      ..lineTo(x + w / 2 - 2, bottom - 2)
      ..lineTo(x + w / 2, bottom - 2)
      ..lineTo(x + w / 2, bottom)
      ..close();
    sweep(p, [up(color, 0.6), color, down(color, 0.45)], from: Alignment.topLeft, to: Alignment.bottomRight);
  }

  /// The lever that pulls the film, seen from the front.
  void winder(double x, double bottom, double w, Color color, {bool out = false}) {
    final p = Path()
      ..moveTo(x, bottom - 2.1)
      ..lineTo(x + w * 0.7, bottom - 2.1)
      ..quadraticBezierTo(x + w, bottom - 2.1, x + w + (out ? 3 : 0.6), bottom + (out ? 0.4 : 1.4))
      ..lineTo(x + w + (out ? 2 : -0.8), bottom + (out ? 1.6 : 2.2))
      ..quadraticBezierTo(x + w * 0.9, bottom - 0.9, x + w * 0.66, bottom - 0.8)
      ..lineTo(x, bottom - 0.8)
      ..close();
    cast(p, high: 0.7);
    sweep(p, [up(color, 0.7), color, down(color, 0.4)], from: Alignment.topLeft, to: Alignment.bottomRight);
  }

  /// The barrel of a lens seen from the side, looking to the left when [left] is set.
  void barrel(Rect r, Color color, {Ring kind = Ring.metal, int cuts = 0}) {
    final p = box(r.left, r.top, r.width, r.height, 0.6);
    cast(p, high: 1.1, dark: 0.45);
    sweep(
      p,
      [up(color, 0.2), up(color, 0.6), color, down(color, 0.45), down(color, 0.66), down(color, 0.4)],
      stops: [0, 0.16, 0.42, 0.78, 0.94, 1],
      from: Alignment.topCenter,
      to: Alignment.bottomCenter,
    );
    if (kind == Ring.knurl || kind == Ring.ribs) {
      final n = (r.height * (kind == Ring.knurl ? 2.4 : 1.1)).round();
      if (sees(r.height / n, 1.6)) {
        for (var i = 1; i < n; i++) {
          final y = r.center.dy + sin((i / n - 0.5) * pi) * r.height / 2;
          stroke(Offset(r.left + 0.3, y), Offset(r.right - 0.3, y), 0.24, _k.at(0.55));
          stroke(Offset(r.left + 0.3, y + 0.26), Offset(r.right - 0.3, y + 0.26), 0.16, _w.at(0.22));
        }
      }
    }
    for (var i = 1; i <= cuts; i++) {
      final x = r.left + r.width * i / (cuts + 1);
      seamLine(x, r.top + 0.2, x, r.bottom - 0.2, w: 0.3);
    }
    if (sees(0.3)) {
      stroke(Offset(r.left + 0.15, r.top + 0.5), Offset(r.left + 0.15, r.bottom - 0.5), 0.25, _w.at(0.35));
      stroke(Offset(r.right - 0.1, r.top + 0.5), Offset(r.right - 0.1, r.bottom - 0.5), 0.3, _k.at(0.5));
    }
  }

  // ---- signs

  void icon(IconData i, Offset at, double size, Color color, {double angle = 0}) {
    if (!sees(size, 5)) return;
    final t = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(i.codePoint),
        style: TextStyle(fontFamily: i.fontFamily, package: i.fontPackage, fontSize: size, height: 1, color: color),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    turned(at, angle, () => t.paint(c, Offset(-t.width / 2, -t.height / 2)));
    t.dispose();
  }

  Path heart(Offset at, double r) => Path()
    ..moveTo(at.dx, at.dy + r * 0.92)
    ..cubicTo(at.dx - r * 1.5, at.dy - r * 0.05, at.dx - r * 0.85, at.dy - r * 1.15, at.dx, at.dy - r * 0.42)
    ..cubicTo(at.dx + r * 0.85, at.dy - r * 1.15, at.dx + r * 1.5, at.dy - r * 0.05, at.dx, at.dy + r * 0.92)
    ..close();

  Path star(Offset at, double r, {int n = 4, double waist = 0.3, double angle = -pi / 2}) =>
      Path()
        ..addPolygon([for (var i = 0; i < n * 2; i++) turn(at, i.isEven ? r : r * waist, angle + i * pi / n)], true);

  // ---- the back: windows

  /// The place for the live picture. Everything around it is drawn before and stays outside of it.
  void place(Rect r, {double round = 1.2, bool lit = false}) {
    picture = r;
    pictureRound = round;
    view(r, round: round, lit: lit);
  }

  /// A screen or a window: dark glass, or with a still view behind it.
  void view(Rect r, {double round = 1.2, bool lit = true}) {
    final p = box(r.left, r.top, r.width, r.height, round);
    if (lit) {
      _view(p, r);
    } else {
      sweep(
        p,
        [mix(BodyColours.glass, BodyColours.glassEdge, 0.55), BodyColours.glass, _k, BodyColours.glass],
        stops: [0, 0.35, 0.8, 1],
      );
      inside(p, () {
        sweep(
          poly([r.left, r.top, r.left + r.width * 0.78, r.top, r.left + r.width * 0.12, r.bottom, r.left, r.bottom]),
          [_w.at(0.17), _w.at(0.015)],
        );
        sweep(
          poly([
            r.left + r.width * 0.86,
            r.top,
            r.left + r.width * 0.95,
            r.top,
            r.left + r.width * 0.29,
            r.bottom,
            r.left + r.width * 0.2,
            r.bottom,
          ]),
          [_w.at(0.09), _w.at(0.01)],
        );
      });
    }
  }

  /// A still view behind glass, for windows that one looks through: there is always light in them.
  void _view(Path p, Rect r) {
    sweep(
      p,
      [BodyColours.screenSky, BodyColours.screenGlow, BodyColours.screenGlow],
      stops: [0, 0.6, 1],
      from: Alignment.topCenter,
      to: Alignment.bottomCenter,
    );
    inside(p, () {
      glow(Offset(r.left + r.width * 0.3, r.top + r.height * 0.5), r.width * 0.45, _w, strength: 0.7);
      for (final (y, h, color) in [
        (0.6, 0.05, BodyColours.screenHill),
        (0.72, 0.035, mix(BodyColours.screenHill, BodyColours.screenLand, 0.6)),
        (0.84, 0.03, BodyColours.screenLand),
      ]) {
        final hill = Path()..moveTo(r.left, r.bottom);
        for (var i = 0; i <= 24; i++) {
          final x = i / 24;
          hill.lineTo(
            r.left + r.width * x,
            r.top + r.height * (y + h * sin(x * 5 + y * 30) + h * 0.5 * sin(x * 11 + y * 9)),
          );
        }
        hill
          ..lineTo(r.right, r.bottom)
          ..close();
        flat(hill, color);
      }
      c.drawRect(
        r,
        Paint()..shader = ui.Gradient.radial(r.center, r.longestSide * 0.62, [_k.at(0), _k.at(0.42)], [0.55, 1]),
      );
    });
  }

  // ---- the back: parts that work

  /// Names a part that works and says how it is drawn when it has moved by `v`.
  void works(BodyUse use, BodyKind kind, Rect r, void Function(double v) draw, {int places = 0, bool round = false}) {
    final hit = Rect.fromCenter(center: r.center, width: max(14, r.width), height: max(14, r.height));
    controls.add(BodyControl(use, kind, hit, places: places, round: round));
    moving.add((s) => draw(s[use]));
  }

  /// How far the ribs of a ring are turned while it is drawn.
  double spin = 0;

  void hoop(Offset at, double r, Ring kind, Color color) => _hoop(at, r, kind, color);
}
