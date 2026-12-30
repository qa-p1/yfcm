import '../kit.dart';
import 'film.dart' show filmLens;

const _black = BodyColours.black, _chrome = BodyColours.chrome, _brass = BodyColours.brass;

/// Folded leather between two frames, seen from the front: each fold is a frame inside the next, brighter on top.
void bellows(Kit k, Rect outer, Rect inner, Color color, {int folds = 7}) {
  for (var i = 0; i < folds * 2; i++) {
    final t = i / (folds * 2 - 1), r = Rect.lerp(outer, inner, t)!;
    final out = i.isEven;
    final p = box(r.left, r.top, r.width, r.height, 1.6);
    k.sweep(
      p,
      out ? [up(color, 0.34), color, down(color, 0.35)] : [down(color, 0.62), down(color, 0.45), down(color, 0.72)],
    );
    if (out) k.line(p, 0.28, BodyColours.light.at(0.22));
  }
}

/// The same bellows from the side, from [a] to [b], which are the two upright edges.
void bellowsSide(Kit k, Rect a, Rect b, Color color, {int folds = 8}) {
  for (var i = 0; i < folds * 2; i++) {
    final r = Rect.lerp(a, b, i / (folds * 2))!, q = Rect.lerp(a, b, (i + 1) / (folds * 2))!;
    final bump = i.isEven ? 0.0 : 1.1, next = i.isEven ? 1.1 : 0.0;
    k.sweep(
      poly([r.left, r.top - bump, q.left, q.top - next, q.left, q.bottom + next, r.left, r.bottom + bump]),
      i.isEven ? [up(color, 0.36), color, down(color, 0.4)] : [down(color, 0.2), down(color, 0.45), down(color, 0.75)],
      from: Alignment.topCenter,
      to: Alignment.bottomCenter,
    );
  }
}

/// A lens of brass, as they were turned by hand.
void brassLens(
  Kit k,
  Offset at,
  double r, {
  String words = 'f/8  no 12',
  Color? metal,
  double glass = 0.56,
  Color one = BodyColours.amber,
  Color two = BodyColours.cyan,
}) {
  final m = metal ?? _brass;
  k.lens(
    at,
    r,
    [
      (1, Ring.metal, m),
      (0.94, Ring.metal, down(m, 0.16)),
      (0.88, Ring.knurl, m),
      (0.78, Ring.words, down(m, 0.05)),
      (0.62, Ring.cup, down(m, 0.3)), //
    ],
    glass: glass,
    one: one,
    two: two,
    words: words,
    wordsAt: 0.7,
    wordSize: r * 0.12,
    wordColor: down(m, 0.85),
  );
}

void square(Kit k) {
  k.ground(60, 85, 60);
  // The hood stands open on top, and two eyes look forward: one sees, one takes.
  k.plate(soft([38, 16, 41, 3, 79, 3, 82, 16], 1.6), of: Stuff.leather, high: 0.4, bevel: 0.8);
  k.hole(soft([43, 13, 45, 6, 75, 6, 77, 13], 1), color: _black);
  k.line(poly([49, 7.4, 71, 7.4, 73, 12, 47, 12]), 0.4, k.b);
  k.block(box(35, 14, 50, 71, 3), deep: 1.2, bevel: 1.4);
  k.fill(box2(35, 14, 50, 6, 3, 0), Stuff.satin, k.b, bevel: 0.5);
  k.fill(box2(35, 80, 50, 5, 0, 3), Stuff.satin, k.b, bevel: 0.5);
  // The plate that carries both lenses.
  k.plate(box(40.4, 20.6, 39.2, 58, 15), of: Stuff.satin, color: k.b, high: 1.4, bevel: 1.2);
  k.plate(box(42.6, 22.8, 34.8, 53.6, 13.6), high: 0.1, bevel: 0.4);
  k.lens(
    const Offset(60, 35),
    11.6,
    [(1, Ring.metal, k.b), (0.88, Ring.black, _black), (0.72, Ring.metal, down(k.b, 0.3))],
    glass: 0.66,
    one: BodyColours.cyan,
    two: BodyColours.rose,
    high: 1.6,
  );
  k.word('view  75 mm  1:3.2', const Offset(60, 48.4), 1.9, k.b);
  filmLens(
    k,
    const Offset(60, 61.6),
    13.4,
    mount: k.b,
    grip: Ring.knurl,
    line: k.b,
    words: '75 mm  1:3.5',
    one: BodyColours.violet,
    two: BodyColours.amber,
  );
  k.lens(const Offset(46.6, 48.4), 3, [(1, Ring.knurl, k.b), (0.7, Ring.metal, k.b)], glass: 0.01, high: 0.8);
  k.lens(const Offset(73.4, 48.4), 3, [(1, Ring.knurl, k.b), (0.7, Ring.metal, k.b)], glass: 0.01, high: 0.8);
  // The wheel for sharpness and the crank for the film, one on each side.
  k.barrel(const Rect.fromLTWH(28, 44, 7, 17), k.b, kind: Ring.ribs);
  k.barrel(const Rect.fromLTWH(85, 27, 4, 7), k.b);
  k.cord(flow([88.6, 30, 93, 33, 93, 44]), 2.2, k.b);
  k.knob(93, 51, 4.4, 8, _black, knurled: false);
}

void north(Kit k) {
  k.ground(60, 82, 82);
  // The hood of the waist finder, open like a small box without a lid.
  k.plate(soft([36, 21, 39, 6, 77, 6, 80, 21], 1), of: Stuff.metal, color: up(_black, 0.08), high: 0.4);
  k.sweep(
    soft([41, 20, 43, 9, 73, 9, 75, 20], 1),
    [BodyColours.deep, up(_black, 0.14)],
    from: Alignment.topCenter,
    to: Alignment.bottomCenter,
  );
  k.sweep(poly([45, 19, 47, 13.6, 69, 13.6, 71, 19]), [BodyColours.screenSky, BodyColours.screenGlow]);
  // The film back, a box of its own, looks out behind the cube.
  k.block(box(79, 25, 21, 54, 3), of: Stuff.metal, color: down(k.b, 0.35), deep: 1.4);
  k.knob(90, 23, 9, 2.4, k.b);
  k.display(const Rect.fromLTWH(89.4, 32, 8, 6), words: '12', size: 4.8, glass: BodyColours.bone);
  k.slits(const Rect.fromLTWH(90, 44, 7, 24), 8);
  k.block(box(26, 21, 61, 61, 3.4), of: Stuff.satin, color: k.b, deep: 1.8, bevel: 1.2);
  k.plate(box(29.4, 24.4, 54.2, 54.2, 1.6), high: 0.2, bevel: 0.7);
  k.seam(box(31, 26, 51, 51, 1), w: 0.3);
  filmLens(
    k,
    const Offset(56, 51.6),
    25.4,
    mount: k.b,
    grip: Ring.ribs,
    line: BodyColours.lampBlue,
    one: BodyColours.blue,
    two: BodyColours.amber,
    words: 'north  80 mm  1:2.8',
    glass: 0.58,
  );
  // A needle that always looks north.
  const at = Offset(79, 28.8);
  k.lens(at, 4.6, [(1, Ring.metal, k.b), (0.84, Ring.words, BodyColours.bone)], glass: 0.01, high: 0.7);
  k.turned(at, 0.5, () {
    k.flat(poly([-0.8, 0, 0, -3.4, 0.8, 0]), BodyColours.lampRed);
    k.flat(poly([-0.8, 0, 0, 3.4, 0.8, 0]), _black);
  });
  k.lens(const Offset(33, 74), 4.8, [(1, Ring.metal, k.b), (0.8, Ring.black, _black)], glass: 0.3, high: 1, one: k.b);
}

void wide(Kit k) {
  k.ground(60, 74, 114);
  // The bright finder stands on the shoe, as wide as the picture.
  k.shoe(60, 27.4, w: 12);
  k.plate(box(37, 10.4, 46, 15, 4), of: Stuff.metal, high: 0.8, bevel: 1.2, color: up(k.a, 0.08));
  k.window(const Rect.fromLTWH(41, 13.4, 38, 9), rim: 0.9, frame: k.b, tint: BodyColours.cyan);
  k.knob(17, 27, 13, 4.4, k.b);
  k.knob(99, 27, 10, 3, k.b, knurled: false);
  k.block(box(2.6, 29, 114.8, 45, 7), deep: 2, bevel: 1.6);
  k.fill(box(8, 34, 104, 35, 3), Stuff.leather, k.a, bevel: 0.6);
  k.seam(box(8, 34, 104, 35, 3), w: 0.4);
  k.plate(box(36, 31.4, 48, 40, 4), of: Stuff.brushed, color: k.b, high: 0.8);
  filmLens(
    k,
    const Offset(60, 51),
    18.8,
    mount: k.b,
    barrel: _black,
    line: k.b,
    one: BodyColours.blue,
    two: BodyColours.green,
    words: '45 mm  1:4',
    glass: 0.54,
  );
  // How wide it sees, as a drawing.
  k.line(box(12.4, 39, 19, 7, 0.6), 0.5, k.b);
  k.word('65 : 24', const Offset(21.8, 51), 3.2, k.b, weight: 680);
  k.display(const Rect.fromLTWH(91, 40, 14, 6.6), words: '21', size: 5);
  for (final x in [5.4, 114.6]) {
    k.lug(Offset(x < 60 ? 2.4 : 117.6, 36), color: k.b);
    k.screw(Offset(x, 70), 1.1, color: k.b, angle: x);
  }
}

/// Three legs of wood below a table.
void _legs(Kit k, Color wood, double x, double top, {double spread = 26, bool mid = true}) {
  void leg(double x0, double x1, double w) {
    final p = poly([x0 - w, top, x0 + w, top, x1 + w * 0.6, 87, x1 - w * 0.6, 87]);
    k.plate(p, of: Stuff.wood, color: wood, high: 0.9, upright: true, bevel: 0.6);
    k.flat(poly([x1 - w * 0.6, 85.2, x1 + w * 0.6, 85.2, x1, 89]), BodyColours.iron);
  }

  if (mid) leg(x, x + 1, 2);
  leg(x - 9, x - spread, 2.2);
  leg(x + 9, x + spread, 2.2);
}

void plate(Kit k) {
  k.ground(60, 88, 64);
  _legs(k, k.a, 60, 66);
  // The back frame, tall, then the bellows to the front board with the lens.
  k.plate(box(30, 3, 60, 58, 1.6), high: 0.8, bevel: 1.2);
  k.plate(box(27, 60, 66, 8, 1.4), color: down(k.a, 0.1), high: 1.4, bevel: 1);
  for (final (x, y) in [(33.0, 6.0), (87.0, 6.0), (33.0, 57.6), (87.0, 57.6)]) {
    k.fill(
      soft([x - 2.6, y - 2.6, x + 2.6, y - 2.6, x + 2.6, y + 2.6, x - 2.6, y + 2.6], 0.8),
      Stuff.brushed,
      k.b,
      bevel: 0.4,
    );
    k.screw(Offset(x, y), 1, color: k.b, angle: x + y);
  }
  bellows(k, const Rect.fromLTWH(35, 8, 50, 49), const Rect.fromLTWH(40, 13.4, 40, 40), up(_black, 0.1));
  k.plate(box(41, 14, 38, 40, 1.4), color: up(k.a, 0.06), high: 2, bevel: 1, dark: 0.7);
  brassLens(k, const Offset(60, 34), 16.4, words: 'portrait  no 1860  f/3.6', metal: k.b);
  // The cap of leather hangs beside it on a chain.
  k.cord(flow([74, 42, 82, 48, 86.6, 56]), 0.7, k.b);
  k.lens(
    const Offset(88, 60),
    6.4,
    [(1, Ring.metal, down(k.b, 0.3)), (0.86, Ring.black, BodyColours.cork)],
    glass: 0.01,
    high: 1,
  );
  k.flat(disc(const Offset(88, 60), 5.4), BodyColours.cork);
  k.edge(disc(const Offset(88, 60), 5.4), 1);
  k.knob(24, 66.6, 5, 5, k.b);
}

void petal(Kit k) {
  k.ground(60, 82, 84);
  // A small one for travelling: the front falls down and is the bed, the bellows is red like the inside of a flower.
  k.plate(box(24, 6, 62, 66, 2), high: 0.8, bevel: 1.4);
  k.cord(flow([42, 6, 46, 1.6, 64, 1.6, 68, 6]), 2.6, BodyColours.cork, flatStrap: true, stitched: true);
  k.hole(box(29, 11, 52, 56, 1), color: down(k.a, 0.7), deep: 1.6);
  bellows(k, const Rect.fromLTWH(31, 13, 48, 50), const Rect.fromLTWH(38, 19, 34, 36), BodyColours.wax, folds: 8);
  k.plate(soft([26, 72, 84, 72, 95, 82, 15, 82], 0.8), color: up(k.a, 0.1), high: 1.4, bevel: 1);
  for (final x in [45.0, 71.0]) {
    k.sweep(poly([x - 1, 72, x + 1, 72, x < 60 ? x - 4 : x + 6, 82, x < 60 ? x - 6.4 : x + 3.6, 82]), [
      up(k.b, 0.5),
      k.b,
      down(k.b, 0.4),
    ]);
  }
  // The front board, held by two arms of brass.
  k.plate(box(35.4, 20, 39.2, 40, 6), high: 2, bevel: 1.2, dark: 0.7);
  for (final x in [33.0, 77.0]) {
    k.plate(box(x - 1.4, 26, 2.8, 48, 1.3), of: Stuff.brushed, color: k.b, high: 0.8, upright: true);
    k.lens(Offset(x, 40), 2.8, [(1, Ring.knurl, k.b), (0.72, Ring.metal, k.b)], glass: 0.01, high: 0.8);
  }
  brassLens(k, const Offset(55, 40), 14, metal: k.b, words: 'petal  1907  f/6.8', one: BodyColours.rose);
  // The ball that lets the shutter go, on its hose.
  k.cord(flow([66, 48, 80, 58, 98, 54, 101, 66]), 1.3, _black);
  k.cast(oval(const Rect.fromLTWH(95, 65, 13, 16)), high: 1.4);
  k.ball(const Offset(101.4, 73), 6.8, BodyColours.wax);
  k.hole(disc(const Offset(41, 25), 1.2), color: _black);
}

void attic(Kit k) {
  k.ground(60, 82, 90);
  // Dust and brass: the bed is down, the lens rides on a rail.
  k.plate(box(29, 5, 62, 60, 1.4), high: 0.8, bevel: 1.4);
  for (final y in [10.0, 58.0]) {
    k.plate(box(29, y - 2, 62, 4, 0.4), of: Stuff.brushed, color: k.b, high: 0.3, bevel: 0.4);
    for (final x in [32.0, 88.0]) {
      k.screw(Offset(x, y), 0.9, color: k.b, angle: x);
    }
  }
  k.hole(box(34, 14, 52, 42, 0.8), color: down(k.a, 0.7), deep: 1.4);
  bellows(
    k,
    const Rect.fromLTWH(36, 15.6, 48, 39),
    const Rect.fromLTWH(43, 20, 34, 31),
    mix(BodyColours.cork, _black, 0.45),
    folds: 7,
  );
  k.plate(soft([31, 65, 89, 65, 104, 82, 16, 82], 0.8), color: up(k.a, 0.06), high: 1.4, bevel: 1);
  for (final d in [-1.0, 1.0]) {
    k.plate(
      poly([60 + d * 9, 63, 60 + d * 11, 63, 60 + d * 17, 82, 60 + d * 14, 82]),
      of: Stuff.brushed,
      color: k.b,
      high: 0.6,
      upright: true,
    );
    k.stroke(Offset(60 + d * 31, 56), Offset(60 + d * 38, 77), 0.9, down(k.b, 0.3));
    k.stroke(Offset(60 + d * 31, 56), Offset(60 + d * 38, 77), 0.4, up(k.b, 0.5));
  }
  k.plate(box(47, 57, 26, 12, 1), of: Stuff.brushed, color: k.b, high: 1);
  k.word('1905', const Offset(60, 63.4), 4.4, k.inkOn(k.b), weight: 640, cutIn: 0.5);
  k.plate(box2(44, 19, 32, 39, 14, 1), of: Stuff.brushed, color: k.b, high: 1.8, bevel: 1);
  brassLens(
    k,
    const Offset(60, 38),
    13.6,
    metal: k.b,
    words: 'rapid  f/8',
    one: BodyColours.amber,
    two: BodyColours.violet,
  );
  // Two small cylinders with air slow the shutter down.
  for (final x in [47.4, 72.6]) {
    k.barrel(Rect.fromLTWH(x - 2, 31, 4, 13), k.b, cuts: 0);
    k.flat(box(x - 0.6, 27.4, 1.2, 4, 0.4), down(k.b, 0.2));
  }
  // Nobody has cleaned it.
  if (k.sees(0.4)) {
    for (var i = 0; i < 90; i++) {
      k.flat(disc(Offset(k.wild(31, 89), k.wild(6, 80)), k.wild(0.08, 0.3)), BodyColours.paper.at(k.wild(0.15, 0.5)));
    }
  }
}

void ortho(Kit k) {
  k.ground(60, 80, 82);
  k.block(box(22, 7, 76, 72, 17), deep: 1.4, bevel: 1.6);
  k.line(box(23, 8, 74, 70, 16), 1.2, k.b);
  k.line(box(23, 8, 74, 70, 16), 0.4, up(k.b, 0.8));
  k.hole(box(35, 13, 50, 56, 5), color: down(_black, 0.4), deep: 1.8);
  bellows(k, const Rect.fromLTWH(37, 15, 46, 50), const Rect.fromLTWH(44, 23, 32, 32), up(_black, 0.07), folds: 8);
  k.plate(soft([35, 69, 85, 69, 93, 80.4, 27, 80.4], 2.4), high: 1.2, bevel: 1);
  k.line(soft([37, 70.4, 83, 70.4, 89.6, 79, 30.4, 79], 2), 0.6, k.b);
  for (final d in [-1.0, 1.0]) {
    k.plate(
      poly([60 + d * 24, 32, 60 + d * 25.6, 33, 60 + d * 17, 60, 60 + d * 15, 59]),
      of: Stuff.steel,
      color: k.b,
      high: 0.6,
    );
    k.plate(
      poly([60 + d * 24.6, 64, 60 + d * 25.6, 62.4, 60 + d * 15, 44, 60 + d * 13.6, 45]),
      of: Stuff.steel,
      color: k.b,
      high: 0.6,
    );
    k.screw(Offset(60 + d * 20.2, 53), 1.3, color: k.b, angle: d);
  }
  k.lens(
    const Offset(60, 40.6),
    17,
    [
      (1, Ring.metal, k.b),
      (0.9, Ring.black, _black),
      (0.86, Ring.metal, k.b),
      (0.8, Ring.words, _black),
      (0.56, Ring.metal, k.b),
      (0.5, Ring.cup, _black),
    ],
    glass: 0.42,
    one: BodyColours.steel,
    two: BodyColours.lampRed,
    words: '100  50  25  T  B    10.5 cm  1:4.5',
    wordsAt: 0.675,
    wordSize: 2.2,
  );
  k.plate(box(72, 27, 6, 2.2, 1), of: Stuff.steel, color: k.b, high: 0.6);
  // The window for the number on the paper, red because this film does not see red.
  k.window(const Rect.fromLTWH(77, 60.4, 5, 5), rim: 0.6, round: 2.5, tint: BodyColours.lampRed);
  k.plate(box(48, 2.6, 24, 6, 1), of: Stuff.steel, color: k.b, high: 0.4);
  k.window(const Rect.fromLTWH(56, 3.6, 8, 3.6), rim: 0.4);
}

// ---- pictures at once

void snap(Kit k) {
  k.ground(60, 82, 88);
  k.knob(29, 13, 13, 3, k.b, knurled: false);
  final body = box(11, 12, 98, 70, 33);
  k.block(body, deep: 2.6, bevel: 3.4);
  // The large flash is a round face of its own.
  k.bowl(const Offset(34, 32), 11.6, color: _chrome);
  k.window(const Rect.fromLTWH(78, 24, 14, 10), rim: 2, round: 4, frame: k.b);
  k.lens(
    const Offset(62, 47),
    21.6,
    [
      (1, Ring.paint, up(k.a, 0.2)),
      (0.94, Ring.cup, k.a),
      (0.84, Ring.paint, k.b),
      (0.76, Ring.words, _black),
      (0.56, Ring.grooves, _black),
    ],
    glass: 0.42,
    one: BodyColours.rose,
    two: BodyColours.blue,
    words: 'near  far  60 mm  f/12.7',
    wordsAt: 0.66,
    wordSize: 2.3,
  );
  k.lamp(const Offset(90.6, 45), 1.3, BodyColours.lampOrange);
  _slot(k, const Rect.fromLTWH(26, 73, 68, 3.8), k.a, picture: false);
}

/// The mouth from which the picture comes.
void _slot(Kit k, Rect r, Color body, {bool picture = true}) {
  k.hole(box(r.left, r.top, r.width, r.height, r.height / 2), color: _black, deep: 0.9);
  if (!picture) return;
  final p = box(r.left + 4, r.center.dy, r.width - 8, 8.5, 0.6);
  k.cast(p, high: 1);
  k.sweep(
    p,
    [down(BodyColours.paper, 0.35), BodyColours.paper, up(BodyColours.paper, 0.4)],
    stops: [0, 0.25, 1],
    from: Alignment.topCenter,
    to: Alignment.bottomCenter,
  );
}

void mini(Kit k) {
  k.ground(60, 84, 70);
  k.knob(38, 9.4, 12, 3, k.b, knurled: false);
  // A soft bubble, higher than wide.
  final body = Path()
    ..moveTo(60, 9)
    ..cubicTo(88, 9, 97, 18, 97, 36)
    ..cubicTo(97, 46, 92, 50, 92, 60)
    ..cubicTo(92, 78, 82, 83, 60, 83)
    ..cubicTo(38, 83, 28, 78, 28, 60)
    ..cubicTo(28, 50, 23, 46, 23, 36)
    ..cubicTo(23, 18, 32, 9, 60, 9)
    ..close();
  k.block(body, of: Stuff.gloss, deep: 2.4, bevel: 4);
  k.flash(const Rect.fromLTWH(66, 17, 17, 9.4), round: 4.6, frame: k.b);
  k.window(const Rect.fromLTWH(47, 17.4, 11, 7.6), rim: 1.4, round: 3.6, frame: k.b);
  // The ring that turns the camera on and off.
  k.lens(
    const Offset(58, 48),
    21.4,
    [
      (1, Ring.gloss, k.b),
      (0.94, Ring.ribs, up(k.a, 0.4)),
      (0.78, Ring.gloss, k.b),
      (0.7, Ring.words, down(k.a, 0.5)),
      (0.54, Ring.grooves, _black),
    ],
    glass: 0.4,
    one: BodyColours.cyan,
    two: BodyColours.rose,
    words: 'party  sun  cloud  night',
    wordsAt: 0.62,
    wordSize: 2.3,
  );
  k.around('on', const Offset(58, 48), 24, 3, down(k.a, 0.95), angle: 0.3, weight: 760);
  k.around('off', const Offset(58, 48), 24, 3, down(k.a, 0.95), angle: 0.85, weight: 760);
  k.flat(poly([80.4, 40.6, 83.6, 39.2, 83, 42.8]), BodyColours.lampOrange);
  // Small bubbles rise at the side.
  for (final (x, y, r) in [(33.6, 68.0, 3.4), (39.6, 74.6, 2.2), (32.0, 60.0, 1.8)]) {
    k.ball(Offset(x, y), r, up(k.a, 0.35));
  }
  _slot(k, const Rect.fromLTWH(43, 76.4, 34, 3.2), k.a, picture: false);
}

void broad(Kit k) {
  k.ground(60, 82, 112);
  k.knob(96, 17, 13, 3, BodyColours.lampOrange, knurled: false);
  final body = box2(4, 19, 112, 56, 13, 16);
  k.block(body, deep: 2.6, bevel: 2.4);
  k.inside(body, () => k.fill(box(4, 19, 112, 12), Stuff.satin, k.b, bevel: 0.8));
  k.flash(const Rect.fromLTWH(12, 21.4, 25, 7), frame: k.a);
  k.window(const Rect.fromLTWH(80, 21, 16, 7.6), rim: 0.9);
  k.plate(box(8, 36, 17, 33, 7), of: Stuff.rubber, color: down(k.a, 0.2), high: 1);
  k.lens(
    const Offset(60, 47.6),
    19.6,
    [(1, Ring.metal, k.b), (0.92, Ring.ribs, k.a), (0.78, Ring.words, _black), (0.6, Ring.grooves, _black)],
    glass: 0.44,
    one: BodyColours.blue,
    two: BodyColours.green,
    words: 'wide picture  95 mm  1:14',
    wordsAt: 0.69,
    wordSize: 2.2,
  );
  k.display(const Rect.fromLTWH(91, 42, 13, 7), words: '10', size: 5.6);
  // The wide mouth, with a picture half out of it.
  k.plate(box(17, 68.6, 86, 8.8, 4), of: Stuff.satin, color: k.b, high: 0.8);
  _slot(k, const Rect.fromLTWH(20, 70.6, 80, 4.2), k.a);
}

void blackout(Kit k) {
  k.ground(60, 82, 84);
  k.knob(88, 13.2, 11, 2.6, k.b, knurled: false);
  // A stepped front: the forehead with flash and finder, the nose with the lens, the mouth.
  final body = Path.combine(PathOperation.union, box2(18, 15, 84, 40, 8, 0), box2(13, 46, 94, 36, 3, 6));
  k.block(body, deep: 2.4, bevel: 2, color: up(k.a, 0.03));
  k.plate(box(23, 20, 74, 14, 3), of: Stuff.gloss, color: k.a, high: 0.4, bevel: 0.8);
  k.flash(const Rect.fromLTWH(27, 22.4, 24, 9), frame: k.a);
  k.window(const Rect.fromLTWH(77, 22.4, 14, 9), rim: 0.8);
  k.lamp(const Offset(68, 27), 1.1, BodyColours.lampRed);
  k.lens(
    const Offset(60, 50.4),
    18.6,
    [(1, Ring.gloss, k.a), (0.9, Ring.black, up(k.a, 0.06)), (0.6, Ring.grooves, k.a)],
    glass: 0.42,
    one: k.b,
    two: BodyColours.violet,
    words: 'black  106 mm  f/11',
    wordsAt: 0.74,
    wordSize: 2.2,
    wordColor: k.b,
  );
  k.seamLine(13, 70, 107, 70, w: 0.5);
  k.ribs(const Rect.fromLTWH(18, 73, 10, 6), 5, up(k.a, 0.05));
  k.ribs(const Rect.fromLTWH(92, 73, 10, 6), 5, up(k.a, 0.05));
  _slot(k, const Rect.fromLTWH(32, 73.6, 56, 3.8), k.a, picture: false);
}

/// Folds flat, and when it stands up it is a wedge with a sloping face. Drawn from the front, opened.
void _wedge(Kit k, {required void Function() face, required void Function() lid}) {
  k.ground(60, 82, 88);
  lid();
  // The base with the mouth.
  k.block(box2(13, 62, 94, 20, 3, 5), deep: 3, bevel: 1.4);
  // The face leans back between base and head.
  k.sweep(soft([20, 64, 26, 32, 94, 32, 100, 64], 1), [up(_black, 0.12), _black]);
  if (k.sees(0.5)) {
    for (final d in [-1.0, 1.0]) {
      for (var i = 0; i < 5; i++) {
        k.stroke(
          Offset(60 + d * (33 - i * 1.5), 33),
          Offset(60 + d * (39 - i * 1.7), 63),
          0.4,
          BodyColours.light.at(0.1),
        );
      }
    }
  }
  face();
}

void six(Kit k) {
  _wedge(
    k,
    lid: () {
      k.block(box2(22, 5, 76, 25, 6, 2), deep: 1.4, bevel: 1.4);
      k.flash(const Rect.fromLTWH(30, 10.6, 30, 12), frame: _black, round: 1.6);
      k.window(const Rect.fromLTWH(70, 11, 16, 11), rim: 1.2, round: 2);
    },
    face: () {
      k.plate(soft([27, 60, 31, 34, 89, 34, 93, 60], 3), high: 1.4, bevel: 1.2);
      k.lens(
        const Offset(52, 47),
        12.6,
        [(1, Ring.gloss, _black), (0.86, Ring.words, _black), (0.62, Ring.grooves, _black)],
        glass: 0.46,
        one: BodyColours.blue,
        two: BodyColours.amber,
        words: 'one picture  f/11',
        wordsAt: 0.74,
        wordSize: 1.9,
      );
      k.lens(
        const Offset(79, 47),
        6.2,
        [(1, Ring.gloss, _black), (0.84, Ring.paint, BodyColours.bone)],
        glass: 0.01,
        high: 1.2,
      );
      k.ball(const Offset(79, 47), 4.8, BodyColours.bone, flat: true);
      // One line of orange goes through everything, like a ribbon around a present.
      for (final p in [
        box(63.6, 5.2, 3, 24.6),
        soft([64.2, 34.2, 67.2, 34.2, 67.8, 60, 64.6, 60], 0.1),
        box(63.8, 62, 4.6, 20),
      ]) {
        k.sweep(p, [up(k.b, 0.35), k.b, down(k.b, 0.3)]);
      }
    },
  );
  _slot(k, const Rect.fromLTWH(24, 70, 72, 4), k.a);
  k.sweep(box(64, 78, 4.2, 4), [k.b, down(k.b, 0.3)]);
  // A candle for the birthday.
  k.plate(box(91, 0.6, 2.4, 6, 0.5), of: Stuff.gloss, color: k.b, high: 0.3, bevel: 0.4);
}

void cream(Kit k) {
  _wedge(
    k,
    lid: () {
      // A round head, sewn like a small bag, with a handle to carry it.
      k.cord(flow([40, 9, 44, 2.4, 60, 1.4, 76, 2.4, 80, 9]), 2.4, down(k.a, 0.3), flatStrap: true, stitched: true);
      k.block(box2(27, 7, 66, 26, 15, 3), of: Stuff.leather, deep: 1.2, bevel: 1.6);
      k.stitches(box2(29.4, 9.4, 61.2, 21, 13, 2), up(k.a, 0.6));
      k.window(const Rect.fromLTWH(51, 13.6, 18, 10), rim: 1.4, round: 4, frame: k.b);
      k.rivet(const Offset(39, 11), 1.5, BodyColours.brass);
      k.rivet(const Offset(81, 11), 1.5, BodyColours.brass);
    },
    face: () {
      k.plate(soft([25, 62, 31, 33, 89, 33, 95, 62], 5), of: Stuff.leather, color: up(k.a, 0.3), high: 1.4, bevel: 1.2);
      k.lens(
        const Offset(60, 47.4),
        14,
        [(1, Ring.metal, k.b), (0.9, Ring.knurl, k.b), (0.78, Ring.words, _black), (0.6, Ring.grooves, _black)],
        glass: 0.48,
        one: BodyColours.amber,
        two: BodyColours.cyan,
        words: 'cream  116 mm  1:8',
        wordsAt: 0.69,
        wordSize: 1.7,
      );
      k.plate(box(80, 42, 6, 11, 3), of: Stuff.gloss, color: BodyColours.bone, high: 1);
      k.lens(
        const Offset(37.6, 47.6),
        4.4,
        [(1, Ring.knurl, BodyColours.brass), (0.78, Ring.metal, BodyColours.brass)],
        glass: 0.01,
        high: 1,
      );
    },
  );
  k.fill(box2(13, 62, 94, 5.4, 3, 0), Stuff.brushed, k.b, bevel: 0.5);
  k.stitches(flow([15, 79.6, 60, 79.8, 105, 79.6]), up(k.a, 0.6));
  _slot(k, const Rect.fromLTWH(24, 70, 72, 4), k.b);
}

void burnt(Kit k) {
  _wedge(
    k,
    lid: () {
      k.block(box2(22, 5, 76, 26, 4, 2), of: Stuff.plastic, color: up(k.a, 0.06), deep: 1.4, bevel: 1.2);
      k.window(const Rect.fromLTWH(66, 11, 20, 11), rim: 1.2, frame: down(k.a, 0.5), tint: BodyColours.amber);
      // Four little bulbs in a row, all burnt out.
      for (var i = 0; i < 4; i++) {
        final x = 29.0 + i * 8.4;
        k.plate(box(x, 10, 7.4, 13, 0.8), of: Stuff.steel, color: _chrome, high: 0.4, bevel: 0.4);
        k.ball(Offset(x + 3.7, 16.5), 2.8, mix(k.b, _black, i == 1 ? 0.2 : 0.62));
        k.glow(Offset(x + 3.7, 16.5), 3, k.b, strength: 0.2);
      }
    },
    face: () {
      k.plate(soft([27, 60, 31, 34, 89, 34, 93, 60], 2), of: Stuff.plastic, color: k.b, high: 1.4, bevel: 1.2);
      k.lens(
        const Offset(52, 47),
        12.6,
        [(1, Ring.paint, k.a), (0.86, Ring.words, _black), (0.62, Ring.grooves, _black)],
        glass: 0.46,
        one: BodyColours.amber,
        two: BodyColours.lampOrange,
        words: 'heat  103 mm  f/14',
        wordsAt: 0.74,
        wordSize: 1.8,
      );
      k.lens(const Offset(77, 47), 6, [(1, Ring.knurl, k.a), (0.8, Ring.metal, up(k.a, 0.2))], glass: 0.01, high: 1);
    },
  );
  _slot(k, const Rect.fromLTWH(24, 70, 72, 4), k.a);
  // Sun and heat: brown edges, and a crack through all of it.
  k.inside(k.shell!, () {
    for (final (x, y, r) in [(16.0, 80.0, 15.0), (106.0, 66.0, 13.0)]) {
      k.glow(Offset(x, y), r, k.b, strength: 0.2);
      k.flat(disc(Offset(x, y), r * 0.5), BodyColours.film.at(0.1));
    }
  });
  void crack(List<double> xy) {
    final p = Path()..moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      p.lineTo(xy[i], xy[i + 1]);
    }
    k.line(p.shift(const Offset(0.35, 0.4)), 0.5, BodyColours.light.at(0.45));
    k.line(p, 0.62, BodyColours.deep.at(0.9));
  }

  crack([98, 12, 91, 16, 93, 20, 86.6, 24, 88, 29]);
  crack([88, 34, 84, 40, 87, 44, 82.6, 52, 86, 60]);
  crack([87, 44, 92, 47]);
  crack([14, 66, 20, 68, 21, 73, 28, 76, 30, 81]);
  crack([21, 73, 17, 77]);
}

void peel(Kit k) {
  k.ground(56, 82, 100);
  // A steel frame, a long bellows, and the tab one pulls at the side.
  k.block(box(12, 10, 80, 71, 5), deep: 2, bevel: 1.6);
  k.plate(box(16, 14, 72, 63, 3), of: Stuff.leather, color: _black, high: 0.2, bevel: 0.6);
  bellows(k, const Rect.fromLTWH(22, 18, 60, 54), const Rect.fromLTWH(33, 24, 38, 38), up(_black, 0.08), folds: 8);
  k.plate(soft([26, 78, 78, 78, 84, 85, 20, 85], 1), of: Stuff.steel, color: k.b, high: 1);
  for (final x in [34.0, 70.0]) {
    k.plate(box(x - 1.2, 60, 2.4, 20, 1), of: Stuff.steel, color: k.b, high: 0.6, upright: true);
  }
  k.plate(box(33, 22, 38, 41, 5), of: Stuff.brushed, color: k.b, high: 2, bevel: 1.2, dark: 0.7);
  k.lens(
    const Offset(52, 42.6),
    15.4,
    [(1, Ring.metal, k.b), (0.9, Ring.knurl, _black), (0.78, Ring.words, _black), (0.58, Ring.grooves, _black)],
    glass: 0.46,
    one: BodyColours.violet,
    two: BodyColours.amber,
    words: '1  2  4  8  15  30    114 mm  1:8.8',
    wordsAt: 0.68,
    wordSize: 1.7,
  );
  // A folding finder on top, and a dial with the minutes to wait.
  k.plate(box(36, 3, 32, 9, 2), color: up(k.a, 0.08), high: 0.6);
  k.window(const Rect.fromLTWH(40, 4.8, 10, 5), rim: 0.6);
  k.window(const Rect.fromLTWH(55, 4.8, 9, 5), rim: 0.6, tint: BodyColours.amber);
  // The paper tabs: white with an arrow, yellow under it.
  k.plate(
    soft([90, 52, 107, 50, 113, 55, 113, 60, 107, 65, 90, 63], 1),
    of: Stuff.card,
    color: BodyColours.lampYellow,
    high: 0.7,
    bevel: 0.3,
  );
  k.plate(
    soft([90, 33, 106, 31, 114, 38, 106, 45, 90, 43], 1),
    of: Stuff.card,
    color: BodyColours.paper,
    high: 1,
    bevel: 0.3,
  );
  k.word('pull', const Offset(99, 38), 4.6, BodyColours.lampRed, weight: 720, width: 80);
  k.word('60 s', const Offset(100, 57.6), 4, _black, weight: 680, width: 80);
  k.fill(box(87, 28, 4.4, 40, 1), Stuff.steel, k.b, bevel: 0.6, upright: true);
}
