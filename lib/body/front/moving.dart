import '../kit.dart';
import 'large.dart' show brassLens;

const _black = BodyColours.black, _chrome = BodyColours.chrome;

/// A lens that looks to the left, seen from the side. [x] is its front.
void _sideLens(
  Kit k,
  double x,
  double y,
  List<(double, double, Ring, Color)> parts, {
  Color glass = BodyColours.violet,
}) {
  var at = x;
  // A sliver of the front glass bulges out.
  final h = parts.first.$2;
  final p = oval(Rect.fromCenter(center: Offset(x + 0.3, y), width: 3, height: h * 0.8));
  k.sweep(p, [up(glass, 0.5), glass, BodyColours.deep]);
  for (final (w, high, kind, color) in parts) {
    k.barrel(Rect.fromLTWH(at, y - high / 2, w, high), color, kind: kind);
    at += w - 0.2;
  }
}

/// A reel with three large holes.
void _reel(Kit k, Offset at, double r, Color color, {double turnBy = 0.3, bool film = true}) {
  k.lens(
    at,
    r,
    [
      (1, Ring.metal, color),
      (0.93, Ring.black, film ? BodyColours.filmDark : down(color, 0.3)),
      (0.62, Ring.metal, color),
    ],
    glass: 0.01,
    high: 1.2,
  );
  for (var i = 0; i < 3; i++) {
    final o = turn(at, r * 0.38, turnBy + i * 2 * pi / 3);
    k.hole(disc(o, r * 0.145), color: _black, deep: 0.4);
  }
  k.lens(at, r * 0.17, [(1, Ring.metal, up(color, 0.2))], glass: 0.01, high: 0.4);
  k.screw(at, r * 0.1, color: color);
}

void swing(Kit k) {
  k.ground(60, 77, 112);
  k.knob(20, 24.4, 14, 4.4, k.a);
  k.knob(101, 24.4, 11, 3, BodyColours.lampRed, knurled: false);
  k.window(const Rect.fromLTWH(50, 11.4, 20, 7.6), rim: 1.2, frame: k.b);
  k.block(box(4, 26.4, 112, 50, 6), deep: 2, bevel: 1.6);
  k.plate(box(9, 32, 24, 39, 3), of: Stuff.leather, color: k.b, high: 0.2);
  k.plate(box(87, 32, 24, 39, 3), of: Stuff.leather, color: k.b, high: 0.2);
  // The drum stands in the middle and turns; the lens looks through a slit in it.
  k.plate(box(37, 20.6, 46, 59, 5), of: Stuff.satin, color: down(k.a, 0.18), high: 1.6);
  k.hole(box(40, 27, 40, 46, 2), color: _black, deep: 1.8);
  final drum = box(41.6, 25.4, 36.8, 49.2, 1.4);
  k.sweep(
    drum,
    [down(k.a, 0.8), down(k.a, 0.1), up(k.a, 0.65), k.a, down(k.a, 0.5), down(k.a, 0.85)],
    stops: [0, 0.16, 0.32, 0.55, 0.85, 1],
    from: Alignment.centerLeft,
    to: Alignment.centerRight,
  );
  for (final y in [28.4, 70.0]) {
    if (!k.sees(0.5)) break;
    for (var i = -10; i <= 10; i++) {
      final x = 60 + sin(i / 11 * pi / 2) * 18;
      k.stroke(Offset(x, y - 1.6), Offset(x, y + 1.6), 0.4, BodyColours.deep.at(0.55));
      k.stroke(Offset(x + 0.4, y - 1.6), Offset(x + 0.4, y + 1.6), 0.25, BodyColours.light.at(0.4));
    }
  }
  k.edge(drum, 0.8);
  k.hole(box(46, 34, 21, 31, 3), color: _black, deep: 1.6);
  k.c.save();
  k.c.translate(56.4, 49.5);
  k.c.scale(0.86, 1);
  k.lens(
    Offset.zero,
    10.6,
    [(1, Ring.metal, up(k.a, 0.2)), (0.86, Ring.words, _black), (0.68, Ring.grooves, _black)],
    glass: 0.56,
    one: BodyColours.blue,
    two: BodyColours.amber,
    high: 0.6,
    words: '26 mm  1:2.8',
    wordsAt: 0.775,
    wordSize: 1.5,
  );
  k.c.restore();
  // Which way, and how far.
  final way = Path()..addArc(const Rect.fromLTWH(44, 14, 32, 14), pi * 1.12, pi * 0.76);
  k.line(way.shift(const Offset(0, 8)), 0.5, k.b);
  k.word('140', const Offset(21, 47), 6, up(k.a, 0.5), weight: 700, width: 80);
  k.word('degrees', const Offset(21, 53), 2.6, up(k.a, 0.3));
  k.display(const Rect.fromLTWH(92, 38, 14, 6.4), words: '1/60', size: 4.6);
}

void reel8(Kit k) {
  k.ground(62, 86, 40);
  // Seen from the side, because the long finder and the grip make it.
  k.plate(soft([60, 52, 78, 52, 82, 84, 65, 84], 3), of: Stuff.rubber, color: k.b, high: 1.4, bevel: 1.4);
  k.ribs(const Rect.fromLTWH(62.6, 58, 3.4, 20), 8, _black, upright: false);
  k.cord(flow([76, 82, 88, 86, 95, 76, 86, 62]), 1.8, k.b);
  k.plate(box(57.4, 53, 6, 8, 2), of: Stuff.gloss, color: BodyColours.lampRed, high: 0.8);
  // The finder: a thin tube over the whole length.
  k.barrel(const Rect.fromLTWH(24, 9, 74, 8.4), up(k.b, 0.06), cuts: 1);
  k.barrel(const Rect.fromLTWH(97, 6.6, 9, 13.4), k.b, kind: Ring.ribs);
  k.sweep(oval(const Rect.fromLTWH(22.6, 9.6, 3, 7.2)), [BodyColours.cyan, BodyColours.deep]);
  k.block(box(42, 17, 58, 38, 5), deep: 1.4, bevel: 1.6);
  k.plate(box(46, 21, 50, 30, 3), of: Stuff.leather, color: k.b, high: 0.2);
  // The door with the window for the small reel.
  k.lens(const Offset(75, 36), 12.6, [(1, Ring.metal, k.a), (0.88, Ring.cup, _black)], glass: 0.01, high: 0.8);
  _reel(k, const Offset(75, 36), 9.8, _chrome, turnBy: 0.7);
  k.sweep(cut(disc(const Offset(75, 36), 10.6), disc(const Offset(79, 40), 12)), [
    BodyColours.light.at(0.5),
    BodyColours.light.at(0.03),
  ]);
  k.display(const Rect.fromLTWH(49, 25, 9, 6), words: '15 m', size: 3.6, glass: BodyColours.bone);
  k.lens(const Offset(53.4, 42), 4.6, [(1, Ring.knurl, k.a), (0.78, Ring.metal, k.a)], glass: 0.01, high: 0.8);
  k.word('18  24', const Offset(53.4, 48.8), 2, BodyColours.bone);
  _sideLens(k, 9, 34, [
    (9, 25, Ring.metal, k.b),
    (9, 21, Ring.ribs, k.b),
    (7, 19, Ring.metal, k.a),
    (6, 21, Ring.knurl, k.b),
    (5, 24, Ring.metal, k.a),
  ]);
}

void cine16(Kit k) {
  k.ground(64, 84, 72);
  // Two round halves of the magazine stand on the body.
  final mag = Path.combine(
    PathOperation.union,
    Path.combine(PathOperation.union, disc(const Offset(50, 23.6), 19.6), disc(const Offset(82, 23.6), 19.6)),
    box(50, 14, 32, 34),
  );
  k.block(mag, deep: 1, bevel: 2, color: up(k.a, 0.05));
  for (final x in [50.0, 82.0]) {
    k.lens(Offset(x, 23.6), 15.4, [(1, Ring.cup, k.a), (0.94, Ring.paint, up(k.a, 0.08))], glass: 0.01, high: 0.2);
    for (var i = 0; i < 5; i++) {
      final a = i * 2 * pi / 5 + (x == 50 ? 0.2 : 0.8);
      k.stroke(turn(Offset(x, 23.6), 4, a), turn(Offset(x, 23.6), 12.6, a), 1.6, down(k.a, 0.5));
      k.stroke(
        turn(Offset(x, 23.6), 4, a) - const Offset(0.4, 0.4),
        turn(Offset(x, 23.6), 12.6, a) - const Offset(0.4, 0.4),
        0.5,
        k.b.at(0.6),
      );
    }
    k.lens(Offset(x, 23.6), 4, [(1, Ring.knurl, k.b), (0.76, Ring.metal, k.b)], glass: 0.01, high: 0.8);
  }
  k.word('122 m', const Offset(66, 38.6), 3, k.b, weight: 660);
  k.block(box(35, 45, 66, 33, 3), deep: 1, bevel: 1.4);
  k.plate(box(39, 49, 40, 25, 2), of: Stuff.leather, color: k.a, high: 0.2);
  k.lens(
    const Offset(90, 57),
    7,
    [(1, Ring.metal, k.b), (0.86, Ring.words, _black), (0.5, Ring.knurl, k.b)],
    glass: 0.01,
    high: 0.8,
  );
  k.around('8  16  24  32  48', const Offset(90, 57), 4.8, 1.5, BodyColours.bone);
  k.display(const Rect.fromLTWH(83.6, 68, 13, 5.4), words: '0047', size: 4.6, glass: BodyColours.bone);
  k.lamp(const Offset(80, 71), 1, BodyColours.lampRed);
  // The eyepiece at the end of a long arm.
  k.barrel(const Rect.fromLTWH(62, 41.4, 40, 5.4), k.b, cuts: 2);
  k.barrel(const Rect.fromLTWH(100, 38.6, 9, 11), _black, kind: Ring.ribs);
  _sideLens(k, 9, 60, [
    (4, 27, Ring.metal, _black),
    (11, 23, Ring.metal, down(k.b, 0.2)),
    (6, 18, Ring.ribs, _black),
    (7, 16, Ring.knurl, k.b),
  ], glass: BodyColours.blue);
  k.plate(box(45, 78, 40, 4.6, 1), of: Stuff.metal, color: k.b, high: 0.5);
}

void tape89(Kit k) {
  k.ground(64, 80, 92);
  // Handle, microphone, tube for the eye, and the big door for the tape.
  k.plate(cut(box(42, 5, 48, 22, 7), box(48, 11, 36, 20, 4)), high: 0.8, bevel: 1.2);
  k.barrel(const Rect.fromLTWH(18, 8.6, 27, 6), _black, kind: Ring.ribs);
  k.barrel(const Rect.fromLTWH(11, 7.8, 8, 7.6), up(_black, 0.12));
  k.block(box(33, 24, 80, 48, 5), deep: 2, bevel: 1.8);
  k.plate(soft([58, 72, 104, 72, 98, 80, 66, 80], 3), of: Stuff.rubber, color: _black, high: 1);
  k.plate(box(49, 30, 57, 35, 3), of: Stuff.satin, color: up(k.a, 0.1), high: 1.2, bevel: 1.2);
  k.hole(box(56, 35.6, 43, 20, 2), color: _black, deep: 1);
  k.inside(box(56, 35.6, 43, 20, 2), () {
    // The tape itself behind its window.
    k.fill(box(58.4, 38, 38.2, 20, 1), Stuff.plastic, up(_black, 0.12), bevel: 0.6);
    k.fill(box(63, 40, 29, 11, 1), Stuff.card, k.b, bevel: 0.2);
    k.word('holiday  89', const Offset(77.6, 42.6), 2.9, BodyColours.lampBlue, weight: 660);
    for (final x in [69.4, 85.6]) {
      k.lens(
        Offset(x, 48),
        3.6,
        [(1, Ring.metal, BodyColours.bone), (0.7, Ring.black, _black)],
        glass: 0.01,
        high: 0.3,
      );
      k.gear(Offset(x, 48), 1.9, BodyColours.bone, 6);
    }
    k.sweep(poly([56, 35, 80, 35, 70, 56, 56, 56]), [BodyColours.light.at(0.26), BodyColours.light.at(0.02)]);
  });
  k.word('stereo  8 hours', const Offset(77.4, 60.6), 2.6, k.b);
  k.lamp(const Offset(102, 60.6), 1, BodyColours.lampRed);
  k.barrel(const Rect.fromLTWH(20, 18.6, 25, 8.6), up(k.a, 0.06), cuts: 1);
  k.barrel(const Rect.fromLTWH(12.6, 16.4, 9, 13), _black, kind: Ring.ribs);
  k.ribs(const Rect.fromLTWH(37, 33, 7.4, 13), 5, up(k.a, 0.1), upright: false);
  k.word('W   T', const Offset(40.8, 49.6), 2.4, k.b);
  _sideLens(k, 6, 50, [
    (5, 29, Ring.metal, _black),
    (9, 25, Ring.ribs, _black),
    (6, 24, Ring.metal, k.b),
    (8, 26, Ring.knurl, up(k.a, 0.05)),
  ], glass: BodyColours.magenta);
}

/// The small camera for one hand: lens in front, screen folded out to the right, strap on the left.
void _palm(Kit k, Color strap) {
  k.ground(56, 82, 88);
  // The strap for the hand at the side, padded.
  k.plate(soft([22, 26, 10, 32, 5, 50, 10, 68, 22, 74], 6), of: Stuff.leather, color: strap, high: 1.2, bevel: 2);
  k.stitches(flow([20, 30, 12.4, 35, 8.2, 50, 12.4, 65, 20, 70]), up(strap, 0.5));
  // The screen, turned to the person who is filmed.
  k.plate(box(80, 25, 36, 34, 3.4), high: 1.4, bevel: 1.2);
  k.hole(box(83, 28.4, 30, 24.6, 1), deep: 0.8);
  k.view(const Rect.fromLTWH(83.6, 29, 28.8, 23.4), round: 0.6);
  k.word('REC', const Offset(89, 32), 2.6, BodyColours.light, weight: 700);
  k.lamp(const Offset(94, 32.1), 0.7, BodyColours.lampRed);
  for (var i = 0; i < 4; i++) {
    k.flat(box(88 + i * 5.4, 55, 3.6, 1.6, 0.8), up(k.a, 0.4));
  }
  k.barrel(const Rect.fromLTWH(77, 28, 4.6, 28), down(k.a, 0.25), cuts: 2);
}

void palm96(Kit k) {
  _palm(k, _black);
  k.block(box2(21, 14, 58, 66, 17, 8), deep: 2.4, bevel: 2.2);
  k.plate(box2(26, 6.6, 26, 12, 6, 1), color: down(k.a, 0.15), high: 0.7);
  k.window(const Rect.fromLTWH(31, 9, 16, 6), rim: 0.8);
  // The lamp that stays on.
  k.bowl(const Offset(67, 20), 5.4, tint: BodyColours.amber);
  k.glow(const Offset(67, 20), 9, BodyColours.lampYellow, strength: 0.5);
  k.lens(
    const Offset(48, 45),
    21,
    [
      (1, Ring.metal, k.b),
      (0.94, Ring.black, k.a),
      (0.9, Ring.ribs, _black),
      (0.76, Ring.words, _black),
      (0.6, Ring.grooves, _black),
    ],
    glass: 0.46,
    one: BodyColours.violet,
    two: BodyColours.green,
    words: 'video  12x  5.4-64.8 mm  1:1.8',
    wordsAt: 0.675,
    wordSize: 2.1,
  );
  k.grille(const Rect.fromLTWH(36, 71, 24, 4), 15, 3);
  k.word('96', const Offset(70, 74), 3.4, k.b, weight: 700);
}

void dv05(Kit k) {
  _palm(k, k.b);
  k.block(box(23, 12, 54, 69, 14), deep: 2.2, bevel: 2.4);
  k.fill(box(23, 60, 54, 21, 12), k.stuff, k.b, bevel: 1);
  // A converter for the wide view is screwed on, larger than the camera.
  k.lens(
    const Offset(49, 41),
    28,
    [(1, Ring.metal, k.b), (0.95, Ring.knurl, k.b), (0.88, Ring.metal, k.a), (0.84, Ring.words, _black)],
    glass: 0.01,
    words: 'wide x0.5   dv   3 x 1/6   37 mm',
    wordsAt: 0.785,
    wordSize: 2.4,
    high: 3,
  );
  k.dome(const Offset(49, 41), 20.4, one: BodyColours.magenta, two: BodyColours.green);
  k.flash(const Rect.fromLTWH(38, 70.6, 22, 5), frame: k.a, tint: BodyColours.lampYellow);
  k.word('dv', const Offset(69, 73), 4.6, k.a, weight: 740, width: 80);
}

void owl(Kit k) {
  k.ground(58, 82, 84);
  k.plate(
    soft([20, 24, 9, 30, 5, 48, 9, 66, 20, 72], 6),
    of: Stuff.rubber,
    color: down(k.a, 0.35),
    high: 1.2,
    bevel: 2,
  );
  // Ears of the owl: two hoods over two lamps.
  k.block(
    Path.combine(
      PathOperation.union,
      box(19, 16, 82, 64, 18),
      soft([20, 34, 24, 7, 44, 17, 76, 17, 96, 7, 100, 34], 4),
    ),
    deep: 2.2,
    bevel: 2.4,
  );
  for (final x in [32.6, 87.4]) {
    k.lens(Offset(x, 32), 10.4, [(1, Ring.metal, down(k.a, 0.2)), (0.86, Ring.cup, _black)], glass: 0.01, high: 1.2);
    k.sweep(disc(Offset(x, 32), 7.6), [mix(BodyColours.wax, _black, 0.35), BodyColours.deep]);
    if (k.sees(0.6)) {
      for (var i = 0; i < 19; i++) {
        final ring = i == 0
                ? 0
                : i < 7
                ? 1
                : 2,
            n = ring == 1 ? 6 : 12;
        final o = i == 0 ? Offset(x, 32) : turn(Offset(x, 32), ring * 2.7, (i - (ring == 1 ? 1 : 7)) * 2 * pi / n);
        k.lamp(o, 0.8, BodyColours.lampRed);
      }
    }
  }
  k.lens(
    const Offset(60, 49),
    20,
    [(1, Ring.ribs, k.a), (0.88, Ring.paint, k.b), (0.84, Ring.black, _black), (0.7, Ring.grooves, _black)],
    glass: 0.54,
    one: k.b,
    two: BodyColours.green,
    words: 'night  0 lux',
    wordsAt: 0.765,
    wordSize: 2.4,
    wordColor: k.b,
    high: 2.8,
  );
  k.glow(const Offset(60, 49), 15, k.b, strength: 0.32);
  k.display(const Rect.fromLTWH(43, 71.4, 34, 5.6), words: 'IR on   02:14', size: 4, glass: down(k.b, 0.25));
  k.window(const Rect.fromLTWH(54, 19.6, 12, 5.4), rim: 0.8, tint: k.b);
}

void silent(Kit k) {
  k.ground(56, 82, 78);
  k.cord(flow([34, 8, 38, 2, 66, 2, 70, 8]), 3, BodyColours.cork, flatStrap: true, stitched: true);
  k.block(box(18, 9, 68, 72, 1.6), deep: 2.2, bevel: 1.6);
  for (final (x, y) in [(18.0, 9.0), (77.0, 9.0), (18.0, 72.0), (77.0, 72.0)]) {
    k.plate(box(x, y, 9, 9, 0.8), of: Stuff.brushed, color: k.b, high: 0.3, bevel: 0.4);
    k.screw(Offset(x + 4.5, y + 4.5), 1.1, color: k.b, angle: x + y);
  }
  k.seam(box(24, 15, 56, 60, 1), w: 0.4);
  brassLens(k, const Offset(47, 47), 18.6, metal: k.b, words: 'cinema  50 mm  1:3.5', one: BodyColours.blue);
  k.lens(
    const Offset(70, 24),
    5.4,
    [(1, Ring.metal, k.b), (0.8, Ring.cup, _black)],
    glass: 0.6,
    one: BodyColours.cyan,
    high: 1,
  );
  k.lens(const Offset(33, 24), 6, [(1, Ring.metal, k.b), (0.86, Ring.words, BodyColours.bone)], glass: 0.01, high: 0.8);
  for (var i = 0; i < 12; i++) {
    k.stroke(turn(const Offset(33, 24), 3.6, i * pi / 6), turn(const Offset(33, 24), 4.6, i * pi / 6), 0.3, _black);
  }
  k.stroke(const Offset(33, 24), const Offset(35.4, 21.2), 0.5, BodyColours.lampRed);
  // The crank: two turns a second make sixteen pictures.
  k.lens(const Offset(86, 48), 5.6, [(1, Ring.metal, k.b), (0.7, Ring.cup, k.b)], glass: 0.01, high: 1.2);
  k.turned(const Offset(86, 48), 0.62, () {
    k.plate(box(-2, -2.2, 27, 4.4, 2.2), of: Stuff.steel, color: _chrome, high: 1.6);
  });
  k.barrel(const Rect.fromLTWH(101, 61.4, 15, 7.6), down(k.a, 0.2), cuts: 0);
  k.rivet(const Offset(86, 48), 1.8, k.b);
  k.word('16 a second', const Offset(66, 70), 2.8, up(k.b, 0.3));
}

void studio(Kit k) {
  k.ground(60, 88, 60);
  // A column on a round foot with wheels.
  k.plate(soft([40, 84, 44, 78, 76, 78, 80, 84], 1.6), of: Stuff.metal, color: down(k.a, 0.3), high: 0.8);
  for (final x in [42.0, 60.0, 78.0]) {
    k.ball(Offset(x, 85.6), 2.4, _black);
  }
  k.sweep(
    box(54, 62, 12, 17, 0.5),
    [down(k.a, 0.5), up(k.a, 0.55), k.a, down(k.a, 0.6)],
    stops: [0, 0.28, 0.55, 1],
    from: Alignment.centerLeft,
    to: Alignment.centerRight,
  );
  k.ribs(const Rect.fromLTWH(51, 66, 18, 5), 3, _black, upright: false);
  // The two bars for the hands.
  for (final d in [-1.0, 1.0]) {
    k.cord(flow([60 + d * 14, 62, 60 + d * 34, 66, 60 + d * 47, 76]), 2.4, _chrome);
    k.cord(flow([60 + d * 41, 70, 60 + d * 47, 76]), 4, _black);
  }
  // The large box, with the finder on top.
  k.plate(box(36, 3, 48, 15, 3), high: 0.8, color: down(k.a, 0.2));
  k.lamp(const Offset(60, 5.4), 2.6, BodyColours.lampRed);
  k.block(box(20, 13, 80, 50, 4), deep: 1.8, bevel: 1.8);
  k.inside(box(20, 13, 80, 50, 4), () => k.sweep(box(20, 54, 80, 4.4), [up(k.b, 0.3), k.b, down(k.b, 0.3)]));
  k.slits(const Rect.fromLTWH(86, 20, 10, 27), 9);
  k.word('2', const Offset(30, 28), 17, k.b, weight: 800, width: 76);
  k.word('colour', const Offset(30, 38.6), 3.6, k.inkOn(k.a), weight: 660, cutIn: 0.5);
  // Four lenses on a disc that turns.
  const at = Offset(60, 35);
  k.lens(at, 20.6, [(1, Ring.metal, up(k.a, 0.15)), (0.95, Ring.metal, down(k.a, 0.2))], glass: 0.01, high: 2);
  for (final (i, r) in [9.4, 6.6, 7.8, 5.6].indexed) {
    k.lens(
      turn(at, 10.4, i * pi / 2 - pi / 4 * 3),
      r,
      [(1, Ring.metal, _chrome), (0.88, Ring.black, _black), (0.72, Ring.grooves, _black)],
      glass: 0.56,
      one: [BodyColours.violet, BodyColours.blue, BodyColours.green, BodyColours.rose][i],
      two: BodyColours.amber,
      high: 1.6,
    );
  }
  k.lens(at, 2.8, [(1, Ring.knurl, k.a), (0.7, Ring.metal, k.a)], glass: 0.01, high: 0.8);
}

void slides(Kit k) {
  k.ground(60, 82, 100);
  // The round tray lies on top: seen from a little above, full of slides.
  k.block(box(10, 43, 100, 36, 7), deep: 2.4, bevel: 2);
  k.plate(box(14, 78, 12, 4, 1), of: Stuff.rubber, color: k.b, high: 0.4);
  k.plate(box(94, 78, 12, 4, 1), of: Stuff.rubber, color: k.b, high: 0.4);
  final side = Path()
    ..moveTo(20, 25)
    ..lineTo(20, 35)
    ..arcTo(const Rect.fromLTWH(20, 20, 74, 30), pi, -pi, false)
    ..lineTo(94, 25)
    ..close();
  k.cast(side, high: 2);
  k.sweep(
    side,
    [down(k.b, 0.4), up(k.b, 0.35), k.b, down(k.b, 0.6)],
    stops: [0, 0.22, 0.5, 1],
    from: Alignment.centerLeft,
    to: Alignment.centerRight,
  );
  k.sweep(oval(const Rect.fromLTWH(20, 10, 74, 30)), [up(k.b, 0.4), up(k.b, 0.1), k.b]);
  k.line(oval(const Rect.fromLTWH(20.3, 10.3, 73.4, 29.4)), 0.5, BodyColours.light.at(0.35));
  const c = Offset(57, 25);
  for (var i = 0; i < 60; i++) {
    final a = i * 2 * pi / 60, out = Offset(cos(a) * 34.6, sin(a) * 13.6), inn = Offset(cos(a) * 20, sin(a) * 7.8);
    if (!k.sees(1.2) && i.isOdd) continue;
    k.stroke(c + inn + const Offset(0.3, 0.5), c + out + const Offset(0.3, 0.5), 0.9, BodyColours.deep.at(0.7));
    k.stroke(c + inn, c + out, 0.8, i % 9 == 4 ? BodyColours.lampOrange : BodyColours.paper);
  }
  k.sweep(oval(Rect.fromCenter(center: c, width: 34, height: 13)), [up(k.b, 0.5), k.b, down(k.b, 0.5)]);
  k.word('80', c + const Offset(0, -0.4), 5, BodyColours.bone, weight: 700);
  // One slide is on its way down.
  k.plate(box(83, 33, 14, 11, 0.8), of: Stuff.card, color: BodyColours.paper, high: 0.8, bevel: 0.3);
  k.view(const Rect.fromLTWH(85.6, 35, 8.8, 6), round: 0.3);
  // The lens with its beam of light.
  k.lens(
    const Offset(36, 61),
    14,
    [(1, Ring.metal, _chrome), (0.9, Ring.ribs, k.b), (0.74, Ring.words, _black), (0.58, Ring.metal, _chrome)],
    glass: 0.52,
    one: BodyColours.amber,
    two: BodyColours.lampOrange,
    words: '85 mm  1:2.8',
    wordsAt: 0.66,
    wordSize: 1.7,
  );
  k.glow(const Offset(36, 61), 15, BodyColours.lampYellow, strength: 0.6);
  k.slits(const Rect.fromLTWH(58, 53, 20, 17), 6);
  for (final (i, x) in [86.0, 96.0].indexed) {
    k.plate(
      box(x - 4, 55, 8, 12, 2),
      of: Stuff.gloss,
      color: i == 0 ? k.b : BodyColours.lampOrange,
      high: 1,
      bevel: 0.7,
    );
    k.flat(
      i == 0 ? poly([x + 1.6, 58.6, x - 2, 61, x + 1.6, 63.4]) : poly([x - 1.6, 58.6, x + 2, 61, x - 1.6, 63.4]),
      BodyColours.bone,
    );
  }
}

void watch(Kit k) {
  k.ground(64, 86, 30, dark: 0.3);
  // A bracket on the wall, the cable in a loop, and the camera with its small roof.
  k.plate(box(98, 14, 13, 50, 2.4), of: Stuff.metal, color: k.a, high: 1.6);
  for (final y in [20.0, 58.0]) {
    k.screw(Offset(104.5, y), 2, angle: y);
  }
  k.cord(flow([96, 33, 90, 24, 98, 8, 108, 6, 110, 15]), 2, k.b);
  k.cord(flow([100, 40, 88, 40, 78, 44]), 7, down(k.a, 0.05));
  k.lens(const Offset(86, 40), 7, [(1, Ring.metal, k.a), (0.7, Ring.metal, down(k.a, 0.2))], glass: 0.01, high: 1.4);
  k.screw(const Offset(86, 40), 2.6);
  // The dome: a white collar and half a ball of dark glass below.
  const at = Offset(48, 46);
  k.cast(disc(at, 30), high: 2.4);
  k.inside(box(0, 46, 120, 44), () {
    k.glass(at, 29.6, one: BodyColours.blue, two: BodyColours.steel, iris: 0.01);
    k.flat(disc(at, 29.6), BodyColours.deep.at(0.35));
  });
  k.lens(
    const Offset(48, 58),
    10.6,
    [(1, Ring.metal, k.b), (0.88, Ring.black, _black), (0.7, Ring.grooves, _black)],
    glass: 0.54,
    one: BodyColours.blue,
    two: BodyColours.rose,
    high: 1.4,
  );
  for (var i = 0; i < 10; i++) {
    final o = turn(const Offset(48, 58), 13.6, i * 2 * pi / 10 + 0.3);
    if (o.dy > 50) k.lamp(o, 1, mix(BodyColours.wax, _black, 0.3), on: false);
  }
  k.line(
    Path()..addArc(Rect.fromCircle(center: at, radius: 26.6), pi * 0.1, pi * 0.32),
    1.3,
    BodyColours.light.at(0.35),
    blur: 0.4,
  );
  k.line(
    Path()..addArc(Rect.fromCircle(center: at, radius: 25), pi * 0.62, pi * 0.24),
    2.4,
    BodyColours.light.at(0.4),
    blur: 0.7,
  );
  final hat = Path()
    ..moveTo(14, 50)
    ..cubicTo(14, 24, 28, 12, 48, 12)
    ..cubicTo(68, 12, 82, 24, 82, 50)
    ..quadraticBezierTo(48, 43, 14, 50)
    ..close();
  k.plate(hat, of: Stuff.gloss, high: 2.4, bevel: 3);
  k.lamp(const Offset(29, 38), 1.4, BodyColours.lampRed);
  k.word('cam 24', const Offset(50, 35), 4.6, k.b, weight: 700, width: 80);
}
