import 'package:yf_kit/yf_kit.dart' show PhFill;

import '../kit.dart';

const _black = BodyColours.black, _chrome = BodyColours.chrome;

/// A cheap lens: a moulded ring and one piece of plastic.
void toyLens(
  Kit k,
  Offset at,
  double r, {
  Color ring = _black,
  Color? edge,
  String words = 'f/8  32 mm',
  double glass = 0.42,
  Color one = BodyColours.blue,
  Color two = BodyColours.rose,
  double high = 2,
}) => k.lens(
  at,
  r,
  [
    (1, Ring.gloss, edge ?? ring),
    (0.9, Ring.black, ring),
    (0.62, Ring.grooves, ring), //
  ],
  glass: glass,
  one: one,
  two: two,
  words: words,
  wordsAt: 0.755,
  wordSize: r * 0.13,
  wordColor: k.inkOn(ring),
  high: high,
);

/// The wheel that a thumb turns, looking out of the upper edge.
void _thumbWheel(Kit k, double x, double bottom, {Color color = _black}) {
  final p = Path()..addArc(Rect.fromCenter(center: Offset(x, bottom), width: 22, height: 13), pi, pi);
  k.fill(p..close(), Stuff.plastic, up(color, 0.06), bevel: 0.6);
  k.inside(p, () {
    for (var i = -9; i <= 9; i++) {
      final a = i / 10 * pi / 2, q = x + sin(a) * 11;
      k.stroke(Offset(q, bottom - 7), Offset(q, bottom), 0.5, BodyColours.deep.at(0.6));
      k.stroke(Offset(q + 0.45, bottom - 7), Offset(q + 0.45, bottom), 0.25, BodyColours.light.at(0.35));
    }
  });
}

/// The black plastic under the paper of a camera for one film.
void _carton(Kit k, Path core, Path wrap, {bool wheel = true}) {
  if (wheel) _thumbWheel(k, 92, 19.4);
  k.block(core, of: Stuff.plastic, color: _black, deep: 2.4);
  k.cast(wrap, high: 0.7);
  k.fill(wrap, k.stuff, k.a, bevel: 0.5);
}

void sunday(Kit k) {
  k.ground(60, 76, 98);
  k.knob(24, 18, 9, 1.6, k.b, knurled: false);
  final wrap = box(9.4, 25.4, 101.2, 46, 2);
  _carton(k, box(11, 20, 98, 56, 5), wrap);
  // Printed: a red sun with rays that reach over the whole paper.
  k.inside(wrap, () {
    const at = Offset(87, 71.4);
    for (var i = 0; i < 15; i++) {
      final a = pi + i * pi / 14;
      final p = Path()
        ..moveTo(at.dx, at.dy)
        ..lineTo(at.dx + cos(a - 0.055) * 110, at.dy + sin(a - 0.055) * 110)
        ..lineTo(at.dx + cos(a + 0.055) * 110, at.dy + sin(a + 0.055) * 110)
        ..close();
      k.flat(p, up(k.a, 0.42).at(0.75));
    }
    k.flat(disc(at, 19.5), k.a);
    k.flat(disc(at, 17.6), k.b);
    k.flat(Path()..addRect(const Rect.fromLTWH(0, 66.6, 120, 6)), k.b);
  });
  k.word('sunday', const Offset(27, 35), 7.4, k.b, weight: 800, width: 76, space: -0.2);
  k.word('27 + 12 pictures', const Offset(26.6, 41), 2.5, k.inkOn(k.a), weight: 640);
  k.word('ISO 400  daylight and flash', const Offset(33, 69), 2.1, k.inkOn(k.b));
  k.edge(wrap, 0.4, light: 0.35, dark: 0.3);
  k.plate(box(37.4, 26.6, 34, 38.4, 5), of: Stuff.plastic, color: _black, high: 0.3);
  toyLens(k, const Offset(54.4, 47), 14, glass: 0.4);
  k.window(const Rect.fromLTWH(49, 28.2, 11, 4.4), rim: 0.6);
  k.flash(const Rect.fromLTWH(80, 28.6, 22, 8.4), frame: _black);
  k.rivet(const Offset(14.6, 62), 2.6, k.b);
}

void party(Kit k) {
  k.ground(60, 77, 98);
  k.knob(24, 18, 9, 1.6, BodyColours.lampRed, knurled: false);
  final wrap = box(9.4, 24, 101.2, 49, 2.4);
  _carton(k, box(11, 20, 98, 57, 7), wrap);
  k.inside(wrap, () {
    // A paper band across, and what was thrown into the air.
    k.sweep(poly([0, 58, 120, 39, 120, 62, 0, 79]), [up(k.b, 0.4), k.b, down(k.b, 0.1)]);
    final colours = [BodyColours.lampYellow, BodyColours.rose, BodyColours.lampBlue, BodyColours.lampOrange, k.b];
    for (var i = 0; i < 64; i++) {
      final at = Offset(k.wild(10, 110), k.wild(24, 73));
      k.turned(
        at,
        k.wild(0, 3),
        () => k.flat(i % 3 == 0 ? disc(Offset.zero, 0.8) : box(-1.1, -0.45, 2.2, 0.9, 0.3), colours[i % 5]),
      );
    }
    for (final (x, y, colour) in [
      (14.0, 30.0, BodyColours.lampYellow),
      (76.0, 64.0, BodyColours.rose),
      (102.0, 45.0, BodyColours.lampOrange),
    ]) {
      final p = Path();
      for (var i = 0; i <= 40; i++) {
        final q = Offset(x + i * 0.32 + cos(i * 0.7) * 1.5, y + sin(i * 0.7) * 1.8 + i * 0.1);
        i == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
      }
      k.line(p, 0.7, colour);
    }
  });
  k.word('after party', const Offset(27, 66), 5.6, k.a, weight: 800, width: 76, angle: -0.157, space: -0.1);
  k.edge(wrap, 0.4, light: 0.35, dark: 0.3);
  k.plate(box2(34, 25, 41, 34, 17, 6), of: Stuff.plastic, color: _black, high: 0.4);
  toyLens(k, const Offset(54.4, 46), 14.6, edge: _chrome, one: BodyColours.violet);
  k.window(const Rect.fromLTWH(49, 26.6, 11, 4.4), rim: 0.6);
  k.flash(const Rect.fromLTWH(81, 27.4, 23, 9), frame: _black);
  // The switch under the flash.
  k.hole(box(84, 50.4, 17, 5.6, 2.8), color: down(k.a, 0.6));
  k.plate(box(92, 49.6, 9.6, 7.2, 3), of: Stuff.gloss, color: BodyColours.lampOrange, high: 0.9, bevel: 0.7);
  k.icon(PhFill.lightning, const Offset(96.8, 53.2), 5, BodyColours.light);
  k.word('off', const Offset(87.6, 53.2), 2.2, up(k.a, 0.8));
}

void expired(Kit k) {
  k.ground(60, 76, 98);
  k.knob(24, 18, 9, 1.4, k.b, knurled: false);
  // The paper has lost its corner, and the sun has taken most of the red.
  final wrap = Path()
    ..moveTo(9.4, 25)
    ..lineTo(88, 25)
    ..lineTo(90.4, 28.4)
    ..lineTo(93, 28)
    ..lineTo(95.6, 33)
    ..lineTo(99, 34.6)
    ..lineTo(101, 40)
    ..lineTo(105, 41.4)
    ..lineTo(107, 46)
    ..lineTo(110.6, 47.4)
    ..lineTo(110.6, 72)
    ..lineTo(9.4, 72)
    ..close();
  final core = box(11, 20, 98, 56, 5);
  _thumbWheel(k, 92, 19.4, color: BodyColours.iron);
  k.block(core, of: Stuff.plastic, color: up(_black, 0.12), deep: 2.4);
  k.cast(wrap, high: 1.2);
  k.flat(wrap.shift(const Offset(0.9, -0.7)), BodyColours.paper);
  k.fill(wrap, k.stuff, k.a, bevel: 0.4);
  k.inside(wrap, () {
    for (var i = 0; i < 4; i++) {
      k.flat(
        poly([0, 56 + i * 4.4, 120, 34 + i * 4.4, 120, 36.6 + i * 4.4, 0, 58.6 + i * 4.4]),
        mix([k.b, BodyColours.lampOrange, BodyColours.rose, BodyColours.cyan][i], k.a, 0.45),
      );
    }
    k.sweep(Path()..addRect(const Rect.fromLTWH(9, 25, 102, 47)), [k.b.at(0.5), k.b.at(0.12), k.b.at(0), k.b.at(0.4)]);
    for (final (x, y, r) in [(24.0, 66.0, 7.0), (98.0, 62.0, 5.0)]) {
      k.line(disc(Offset(x, y), r), 0.7, BodyColours.film.at(0.35), blur: 0.3);
    }
    if (k.sees(0.3)) {
      for (var i = 0; i < 22; i++) {
        final a = Offset(k.wild(9, 110), k.wild(25, 72));
        k.stroke(a, a + Offset(k.wild(-5, 5), k.wild(-3, 3)), 0.22, BodyColours.paper.at(0.55));
      }
    }
  });
  k.seam(flow([96, 72, 99, 66, 98, 60, 103, 55]), w: 0.3, dark: 0.3);
  k.word('color 24', const Offset(26, 33), 6.2, k.b, weight: 780, width: 76);
  k.plate(box(37.4, 27, 34, 38.4, 5), of: Stuff.plastic, color: up(_black, 0.1), high: 0.3);
  toyLens(k, const Offset(54.4, 47.4), 14, ring: up(_black, 0.08), one: BodyColours.amber, two: BodyColours.green);
  k.window(const Rect.fromLTWH(49, 28.6, 11, 4.4), rim: 0.6, tint: BodyColours.amber);
  k.flash(const Rect.fromLTWH(97, 25.4, 10, 7.4), frame: _black, tint: BodyColours.amber);
  // A label from the shop, half lifted.
  k.turned(const Offset(88, 63), -0.09, () {
    k.plate(box(-15, -4.4, 30, 8.8, 0.8), of: Stuff.card, color: BodyColours.paper, high: 0.8, bevel: 0.3);
    k.word('develop before', const Offset(0, -1.7), 2.1, BodyColours.iron);
    k.word('03 / 1998', const Offset(0, 1.5), 3.6, BodyColours.lampRed, weight: 760, width: 80);
  });
}

void splash(Kit k) {
  k.ground(60, 80, 100);
  k.cord(
    flow([10, 30, 2.6, 36, 4, 52, 2.4, 64, 7, 72, 10, 62, 6.6, 50, 10, 36]),
    3,
    k.b,
    flatStrap: true,
    stitched: true,
  );
  // The small camera inside the case.
  k.flat(box(9, 16, 102, 62, 13), down(k.a, 0.55).at(0.8));
  k.block(box(21, 27, 78, 42, 5), of: Stuff.card, color: k.a, deep: 1.6);
  k.inside(box(21, 27, 78, 42, 5), () {
    for (var y = 0; y < 3; y++) {
      final p = Path()..moveTo(14, 57.0 + y * 4.4);
      for (var i = 0; i < 9; i++) {
        p.relativeQuadraticBezierTo(5, i.isEven ? -4 : 4, 10, 0);
      }
      k.line(p, 1.4, BodyColours.light.at(0.75 - y * 0.2));
    }
  });
  k.word('27', const Offset(30, 36), 7, BodyColours.light, weight: 800, width: 76);
  toyLens(k, const Offset(60, 48), 13, ring: k.b, high: 1);
  // The case: thick clear walls with a lid that is held by two clamps.
  final shell = box(9, 16, 102, 62, 13);
  k.fill(shell, k.stuff, k.a, bevel: 2);
  k.line(box(13, 20, 94, 54, 10), 1.1, BodyColours.light.at(0.35));
  k.line(box(13.7, 20.9, 94, 54, 10), 0.5, down(k.a, 0.7).at(0.6));
  k.lens(
    const Offset(60, 48),
    19,
    [(1, Ring.metal, up(k.a, 0.25)), (0.86, Ring.cup, down(k.a, 0.3))],
    glass: 0.01,
    high: 1.4,
  );
  k.inside(disc(const Offset(60, 48), 15), () {
    k.flat(disc(const Offset(60, 48), 15), down(k.a, 0.75));
    toyLens(k, const Offset(60, 48), 13.4, ring: k.b, one: BodyColours.cyan, two: BodyColours.blue, high: 0.6);
  });
  k.sweep(cut(disc(const Offset(60, 48), 15), disc(const Offset(65, 54), 17)), [
    BodyColours.light.at(0.65),
    BodyColours.light.at(0.05),
  ]);
  for (var i = 0; i < 6; i++) {
    k.screw(turn(const Offset(60, 48), 17.6, i * pi / 3 + 0.3), 0.9, angle: i * 1.1);
  }
  for (final x in [16.6, 103.4]) {
    k.plate(box(x - 3, 40, 6, 14, 2), of: Stuff.gloss, color: k.b, high: 1.2);
  }
  // The big lever, for hands in gloves.
  k.plate(
    soft([72, 21, 72, 13, 80, 7, 112, 7, 116, 12, 112, 16, 86, 16, 83, 21], 3),
    of: Stuff.gloss,
    color: k.b,
    high: 2,
    bevel: 1.2,
  );
  k.ribs(const Rect.fromLTWH(97, 9, 13, 4.6), 6, k.b);
  k.screw(const Offset(78, 15.2), 2, angle: 0.4);
  k.window(const Rect.fromLTWH(27, 11.4, 13, 6), rim: 1, frame: k.b);
  k.word('5 m', const Offset(96, 69), 4, BodyColours.light, weight: 720);
}

void pinhole(Kit k) {
  k.ground(60, 79, 84);
  k.knob(35, 17.4, 12, 6, BodyColours.brass);
  k.knob(35, 11.6, 5, 1.6, BodyColours.brass, knurled: false);
  k.knob(85, 17.4, 12, 6, BodyColours.brass);
  k.knob(85, 11.6, 5, 1.6, BodyColours.brass, knurled: false);
  k.block(box(19, 20, 82, 59, 2.4), deep: 3, bevel: 1.4);
  // The corners are joined like fingers.
  for (var i = 0; i < 6; i++) {
    final y = 20 + i * 59 / 6;
    for (final x in [19.0, 95.0]) {
      if (i.isEven) {
        k.fill(box(x, y, 6, 59 / 6, 0.3), k.stuff, down(k.a, 0.24), bevel: 0.4, upright: true, shine: false);
      }
    }
  }
  k.seam(box(28.4, 26, 63.2, 47, 1.6), w: 0.5);
  // A plate of brass with nothing in it but one hole.
  k.plate(box(41, 31, 38, 37, 3), of: Stuff.brushed, color: BodyColours.brass, high: 1.2);
  for (final (x, y) in [(45.0, 35.0), (75.0, 35.0), (45.0, 64.0), (75.0, 64.0)]) {
    k.screw(Offset(x, y), 1.3, color: BodyColours.brass, angle: x + y);
  }
  const at = Offset(60, 49.4);
  k.lens(at, 11, [(1, Ring.metal, BodyColours.brass), (0.9, Ring.cup, k.b)], glass: 0.01, high: 0.8);
  k.ball(at, 7.6, k.b, flat: true);
  k.flat(disc(at, 0.95), BodyColours.deep);
  k.line(disc(at, 0.95), 0.35, up(BodyColours.brass, 0.5));
  k.glow(at, 2.2, BodyColours.light, strength: 0.35);
  // The little board that is the shutter, pushed up.
  k.plate(box(55.4, 23, 9.2, 14.6, 1), of: Stuff.wood, color: down(k.a, 0.35), high: 1.2, upright: true);
  k.rivet(const Offset(60, 26.8), 1.6, BodyColours.brass);
  k.word('f/180', const Offset(53, 62.6), 2.7, down(BodyColours.brass, 0.75), cutIn: 0.5);
  k.word('0.2 mm', const Offset(67, 62.6), 2.7, down(BodyColours.brass, 0.75), cutIn: 0.5);
}

void plum(Kit k) {
  k.ground(60, 77, 84);
  // The wheel of coloured glass stands in front of its flash.
  k.plate(box2(37, 5, 46, 18, 8, 0), high: 0.6, bevel: 1.2);
  k.flash(const Rect.fromLTWH(42, 8.4, 20, 9.6));
  const wheel = Offset(73, 13.4);
  k.lens(wheel, 9, [(1, Ring.knurl, up(k.a, 0.08)), (0.86, Ring.black, k.a)], glass: 0.01, high: 1.2);
  for (final (i, colour) in [
    BodyColours.lampRed,
    BodyColours.lampYellow,
    BodyColours.lampBlue,
    BodyColours.lampGreen,
  ].indexed) {
    final p = Path()
      ..moveTo(wheel.dx, wheel.dy)
      ..arcTo(Rect.fromCircle(center: wheel, radius: 6.8), i * pi / 2 + 0.08, pi / 2 - 0.16, false)
      ..close();
    k.sweep(p, [up(colour, 0.5), colour, down(colour, 0.3)]);
  }
  k.rivet(wheel, 1.4, _chrome);
  k.block(box(18, 22, 84, 55, 5), deep: 2, bevel: 1.6);
  k.plate(box(22, 26, 76, 47, 3), of: Stuff.leather, color: k.a, high: 0.2, bevel: 0.5);
  k.plate(box(42, 22, 36, 9, 2), high: 0.6);
  k.window(const Rect.fromLTWH(52, 24, 16, 5), rim: 0.7);
  k.lens(
    const Offset(60, 52.6),
    20.6,
    [
      (1, Ring.ribs, up(k.a, 0.06)),
      (0.84, Ring.paint, k.b),
      (0.8, Ring.words, k.a),
      (0.56, Ring.grooves, k.a), //
    ],
    glass: 0.4,
    one: BodyColours.rose,
    two: BodyColours.blue,
    words: 'plastic lens  60 mm  1:8',
    wordsAt: 0.685,
    wordSize: 2.5,
  );
  // Sun or cloud: the only choice there is.
  k.plate(box(83.4, 44, 11, 17, 2), of: Stuff.plastic, color: up(k.a, 0.07), high: 0.6);
  k.icon(PhFill.sun, const Offset(89, 48.6), 5.4, k.b);
  k.icon(PhFill.cloud, const Offset(89, 56), 5.4, BodyColours.bone);
  k.plate(box(24, 41, 7, 16, 2), of: Stuff.gloss, color: k.b, high: 1.2);
  k.lug(const Offset(17.4, 31));
  k.lug(const Offset(102.6, 31));
}

void biscuit(Kit k) {
  k.ground(60, 84, 62);
  k.knob(60, 7.4, 13, 3, BodyColours.lampRed, knurled: false);
  // A round biscuit with a waved edge, baked darker outside.
  const at = Offset(60, 46);
  final p = Path();
  for (var i = 0; i <= 220; i++) {
    final a = i / 220 * 2 * pi, r = 37.2 + 1.3 * cos(a * 26);
    final o = turn(at, r, a);
    i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
  }
  k.block(p..close(), deep: 2.4, bevel: 3);
  k.inside(p, () {
    k.line(p, 9, down(k.a, 0.45).at(0.5), blur: 3);
    for (var i = 0; i < 180; i++) {
      final o = turn(at, 36 * sqrt(k.wild(0, 1)), k.wild(0, 7));
      k.flat(
        oval(Rect.fromCenter(center: o, width: k.wild(0.4, 1.4), height: k.wild(0.3, 0.9))),
        (i.isEven ? down(k.a, 0.5) : up(k.a, 0.35)).at(0.28),
      );
    }
  });
  for (var i = 0; i < 26; i++) {
    k.hole(disc(turn(at, 32, i * 2 * pi / 26), 0.8), color: down(k.a, 0.45), deep: 0.4);
  }
  // Cream in the middle holds the lens.
  k.lens(at, 25.4, [(1, Ring.paint, k.b), (0.96, Ring.cup, k.b), (0.9, Ring.paint, k.b)], glass: 0.01, high: 1);
  toyLens(
    k,
    const Offset(60, 48),
    15,
    ring: down(k.a, 0.62),
    edge: k.a,
    one: BodyColours.amber,
    words: 'sweet  28 mm  f/9',
  );
  k.flash(const Rect.fromLTWH(53, 25.6, 14, 5.4), round: 2.7, frame: k.a);
  k.window(const Rect.fromLTWH(41, 32.4, 6, 4.4), round: 2);
  k.lamp(const Offset(76.6, 34.6), 1.2, BodyColours.lampRed);
}

void leaky(Kit k) {
  k.ground(60, 76, 92);
  k.knob(32, 20.2, 14, 4, k.b);
  k.knob(90, 20.2, 9, 2.6, BodyColours.chrome, knurled: false);
  k.plate(box2(46, 11, 28, 13, 4, 0), of: Stuff.plastic, color: k.b, high: 0.6);
  k.window(const Rect.fromLTWH(51, 14.4, 18, 5.4), rim: 0.6);
  k.block(box(12, 22, 96, 54, 6), deep: 2.2, bevel: 1.6);
  k.fill(box(12, 22, 96, 9, 3), Stuff.plastic, k.b, bevel: 0.6);
  k.flash(const Rect.fromLTWH(77, 36.6, 21, 8.6), frame: k.b);
  toyLens(
    k,
    const Offset(55, 51.6),
    19,
    ring: k.b,
    edge: _chrome,
    words: 'bad seal  38 mm  f/11',
    one: BodyColours.magenta,
    two: BodyColours.amber,
  );
  k.word('B   1/100', const Offset(88, 56), 2.8, up(k.a, 0.8));
  k.hole(box(81, 59, 14, 3, 1.5), color: down(k.a, 0.5));
  k.plate(box(89, 57.6, 4, 5.8, 1), of: Stuff.plastic, color: k.b, high: 0.6);
  // Light comes in here, and tape does not help much.
  k.glow(const Offset(10.6, 44), 13, BodyColours.lampOrange, strength: 0.8);
  k.tape(const Offset(18, 33), 26, 7.6, -0.22);
  k.tape(const Offset(16.6, 56), 24, 7.6, 0.14);
  k.tape(const Offset(19, 69), 27, 7, -0.05);
  k.tape(const Offset(104, 71), 17, 6.4, -0.6);
}

void holes(Kit k) {
  k.ground(60, 78, 98);
  k.winder(78, 15.4, 20, _chrome, out: true);
  k.knob(84, 18, 15, 4, _chrome);
  k.knob(28, 18, 13, 4, _chrome);
  k.block(box(10, 20, 100, 58, 5), of: Stuff.brushed, deep: 2.4);
  // The front is cut open: the film runs across with all its holes.
  final gate = box(15, 33.6, 90, 31, 2);
  k.hole(gate, color: k.b, deep: 1.6);
  k.inside(gate, () {
    k.sweep(box(12, 37, 96, 24.2), [up(BodyColours.film, 0.3), BodyColours.film, down(BodyColours.film, 0.45)]);
    for (var i = 0; i < 17; i++) {
      for (final y in [38.4, 57.0]) {
        final q = box(15.4 + i * 5.4, y, 2.9, 2.6, 0.6);
        k.flat(q, BodyColours.deep);
        k.line(q.shift(const Offset(0.1, 0.14)), 0.2, BodyColours.light.at(0.4));
      }
    }
    k.sweep(poly([20, 37, 44, 37, 34, 61.2, 10, 61.2]), [BodyColours.light.at(0.35), BodyColours.light.at(0.04)]);
    for (final x in [22.0, 98.0]) {
      k.barrel(Rect.fromLTWH(x - 3, 33, 6, 32), _chrome, kind: Ring.metal, cuts: 0);
    }
  });
  k.edge(gate, 1.6, sunk: true, dark: 0.8, light: 0.2);
  toyLens(
    k,
    const Offset(60, 49),
    18.6,
    ring: k.b,
    edge: k.a,
    words: '30 mm  1:10  to the edge',
    one: BodyColours.cyan,
  );
  k.window(const Rect.fromLTWH(53, 23.4, 14, 5.4), rim: 0.8);
  k.word('16 : 9', const Offset(22, 71), 3, k.inkOn(k.a), cutIn: 0.6);
  for (final (x, y) in [(14.4, 27.0), (105.6, 27.0), (14.4, 71.4), (105.6, 71.4)]) {
    k.screw(Offset(x, y), 1.5, angle: x * 2 + y);
  }
}

void ember(Kit k) {
  k.ground(60, 77, 88);
  k.knob(84, 18.6, 14, 4, k.b);
  final body = box2(14, 21, 92, 56, 26, 9);
  k.block(body, color: mix(k.a, k.b, 0.16), deep: 2.4, bevel: 2);
  // Warm from below, as if there were coals in it.
  k.inside(body, () {
    k.sweep(body, [k.b.at(0), k.b.at(0.1), k.b.at(0.85)], from: Alignment.topCenter, to: Alignment.bottomCenter);
    for (final (x, w) in [(24.0, 12.0), (96.0, 12.0)]) {
      k.glow(Offset(x, 72), w * 1.6, k.b, strength: 0.9);
    }
  });
  k.edge(body, 1.6, light: 0.3);
  for (final left in [true, false]) {
    for (var i = 0; i < 5; i++) {
      final x = left ? 21.0 + i * 3.6 : 99.0 - i * 3.6;
      final p = box(x - 0.8, 57.0 + i * 0.8, 1.6, 13 - i * 0.8, 0.8);
      k.hole(p, color: up(k.b, 0.25), deep: 0.5);
      k.glow(Offset(x, 66), 3, k.b, strength: 0.5);
    }
  }
  toyLens(
    k,
    const Offset(60, 52),
    20.4,
    ring: down(k.a, 0.78),
    edge: k.b,
    words: 'warm glass  35 mm  f/9',
    one: BodyColours.amber,
    two: BodyColours.rose,
  );
  k.window(const Rect.fromLTWH(53.4, 24, 13.2, 5.2), rim: 0.9, frame: down(k.a, 0.7), tint: BodyColours.amber);
}

void ink(Kit k) {
  k.ground(60, 76, 90);
  k.knob(33, 19, 13, 3.6, k.b);
  k.block(box(13, 21, 94, 55, 4), deep: 2.4, bevel: 1.3);
  k.sweep(box(13, 21, 94, 11, 2), [up(k.b, 0.24), k.b]);
  k.window(const Rect.fromLTWH(42, 23.4, 15, 5.8), rim: 0.6);
  k.flash(const Rect.fromLTWH(83, 23, 18, 7), frame: k.b);
  toyLens(
    k,
    const Offset(49.6, 54),
    18,
    ring: k.b,
    words: 'black and white  f/9',
    one: BodyColours.steel,
    two: BodyColours.steel,
  );
  if (k.own) return;
  // The number was stamped by hand: a little crooked, more ink on one side.
  k.turned(const Offset(88, 53), -0.1, () {
    k.line(box(-14, -8.6, 28, 17.2, 2), 1, k.b.at(0.85));
    k.line(box(-12.6, -7.2, 25.2, 14.4, 1.2), 0.35, k.b.at(0.7));
    k.word('No 0417', const Offset(0, -0.4), 6.2, k.b.at(0.9), weight: 800, width: 76);
    for (var i = 0; i < 26; i++) {
      k.flat(disc(Offset(k.wild(-14, 14), k.wild(-8, 8)), k.wild(0.12, 0.4)), k.a.at(0.8));
    }
  });
  for (final (x, y, r) in [(77.0, 68.0, 1.5), (80.0, 70.4, 0.7), (99.0, 68.6, 1.0), (74.4, 71.0, 0.5)]) {
    k.flat(disc(Offset(x, y), r), k.b.at(0.9));
  }
}

void bubble(Kit k) {
  k.ground(60, 82, 88);
  k.knob(92, 21, 12, 3, k.b, knurled: false);
  k.plate(box2(26, 13, 26, 14, 6, 0), high: 0.5);
  k.flash(const Rect.fromLTWH(30, 16, 18, 6));
  k.block(box(13, 24, 94, 53, 13), deep: 2.4, bevel: 1.8);
  k.fill(box(13, 60, 94, 5, 0), Stuff.gloss, k.b, bevel: 0.4);
  k.window(const Rect.fromLTWH(92, 31, 8, 6), rim: 0.8);
  // A whole ball of glass, larger than the camera is high.
  const at = Offset(56, 46.6);
  k.lens(
    at,
    33.4,
    [(1, Ring.knurl, up(k.a, 0.06)), (0.93, Ring.paint, k.b), (0.89, Ring.words, k.a)],
    glass: 0.01,
    high: 3,
    words: 'round picture  12 mm  180 degrees',
    wordsAt: 0.835,
    wordSize: 2.4,
  );
  k.dome(at, 25.6, one: BodyColours.blue, two: BodyColours.magenta);
}

void sampler(Kit k) {
  k.ground(60, 78, 92);
  final shell = box(13, 17, 94, 61, 9);
  // One sees everything inside: springs, wheels and the small board.
  k.flat(shell, down(k.a, 0.62).at(0.86));
  k.inside(shell, () {
    k.plate(box(18, 22, 20, 28, 1), of: Stuff.matte, color: BodyColours.board, high: 0.8);
    if (k.sees(0.3)) {
      for (var i = 0; i < 9; i++) {
        k.stroke(Offset(20, 24.6 + i * 2.8), Offset(27 + (i * 7) % 9, 24.6 + i * 2.8), 0.35, BodyColours.brass);
        k.rivet(Offset(27.6 + (i * 7) % 9, 24.6 + i * 2.8), 0.6, BodyColours.brass);
      }
    }
    k.plate(box(23, 40, 10, 7, 0.6), of: Stuff.plastic, color: _black, high: 0.6);
    k.barrel(const Rect.fromLTWH(18, 56, 19, 9), BodyColours.lampYellow, cuts: 1);
    k.barrel(const Rect.fromLTWH(18, 66.4, 19, 8), BodyColours.lampYellow, cuts: 1);
    k.gear(const Offset(99, 32), 8, BodyColours.brass, 16);
    k.gear(const Offset(98, 47), 5.6, BodyColours.steel, 12);
    k.gear(const Offset(100.6, 62), 7, k.b, 14);
    final spring = Path()..moveTo(42, 72);
    for (var i = 0; i < 24; i++) {
      spring.relativeLineTo(1.6, i.isEven ? -3.6 : 3.6);
    }
    k.line(spring, 0.7, _chrome);
  });
  k.plate(box(41, 21, 48, 46, 7), of: Stuff.gloss, color: _black, high: 1, bevel: 0.8, shine: false);
  for (var i = 0; i < 4; i++) {
    final at = Offset(53.6 + i % 2 * 22.8, 33 + i ~/ 2 * 22);
    final colour = [k.b, BodyColours.lampYellow, BodyColours.lampGreen, BodyColours.lampBlue][i];
    k.lens(
      at,
      9.8,
      [(1, Ring.gloss, colour), (0.8, Ring.words, _black), (0.62, Ring.grooves, _black)],
      glass: 0.46,
      one: colour,
      two: BodyColours.violet,
      high: 1,
    );
    k.word('${i + 1}', at + Offset(i.isEven ? -9.2 : 9.2, 9.2), 2.6, colour, weight: 760);
  }
  k.fill(shell, k.stuff, k.a, bevel: 1.8);
  for (final (x, y) in [(18.4, 22.0), (101.6, 22.0), (18.4, 73.0), (101.6, 73.0)]) {
    k.screw(Offset(x, y), 1.4, angle: x * y);
  }
  k.knob(92, 16.4, 13, 3.4, k.b, knurled: false);
}
