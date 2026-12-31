import '../kit.dart';

// Three cameras that stand in no list. They are kept apart from the others, so that nobody trips over them.

/// A cube that fell over and stayed on its corner. Its five eyes are the five of a die, the one in the middle takes the
/// picture through a tube of mirrors.
void tumble(Kit k) {
  k.ground(60, 84, 62);
  k.turned(const Offset(60, 47), 0.2, () {
    k.block(box(-31, -30, 62, 62, 13), deep: 3.4, bevel: 2);
    k.seam(box(-27, -26, 54, 54, 10), w: 0.4);
    for (final (x, y, one) in [
      (-17.0, -16.0, BodyColours.rose),
      (17.0, -16.0, BodyColours.cyan),
      (-17.0, 18.0, BodyColours.lampGreen),
      (17.0, 18.0, BodyColours.amber),
    ]) {
      k.lens(
        Offset(x, y),
        7.2,
        [(1, Ring.metal, k.b), (0.8, Ring.cup, BodyColours.black)],
        glass: 0.62,
        one: one,
        high: 1,
      );
    }
    const at = Offset(0, 1);
    k.lens(
      at,
      13.4,
      [(1, Ring.knurl, k.b), (0.86, Ring.metal, up(k.b, 0.35)), (0.74, Ring.cup, BodyColours.black)],
      glass: 0.01,
      high: 2.4,
    );
    // The mirrors inside: what falls into it becomes a flower.
    k.inside(disc(at, 9), () {
      k.flat(disc(at, 9), BodyColours.glass);
      const petals = [BodyColours.rose, BodyColours.amber, BodyColours.cyan, BodyColours.violet];
      for (var i = 0; i < 12; i++) {
        final a = i * pi / 6;
        k.sweep(
          poly([
            at.dx,
            at.dy,
            ...[turn(at, 9.4, a - 0.25), turn(at, 7.2, a), turn(at, 9.4, a + 0.25)].expand((o) => [o.dx, o.dy]),
          ]),
          [petals[i % 4].at(0.95), petals[(i + 1) % 4].at(0.35)],
        );
        k.flat(disc(turn(at, 3.6, a + 0.26), 0.9), petals[(i + 2) % 4]);
        k.stroke(at, turn(at, 9, a + 0.26), 0.2, BodyColours.light.at(0.4));
      }
      k.glow(at, 5, BodyColours.light, strength: 0.8);
    });
    k.sweep(cut(disc(at, 9), disc(at + const Offset(2.6, 3.4), 9.6)), [
      BodyColours.light.at(0.7),
      BodyColours.light.at(0),
    ]);
  });
  // The button stands up on the highest corner.
  k.ball(const Offset(56.4, 12), 4, k.b);
}

/// Midnight blue, a crescent of gold around the lens, and eleven holes through which its small lamp shines like stars.
void wish(Kit k) {
  k.ground(60, 78, 96);
  k.barrel(const Rect.fromLTWH(82, 14, 12, 6), k.b, kind: Ring.knurl);
  k.block(box(11, 20, 98, 57, 15), deep: 2.8, bevel: 1.8);
  k.inside(box(11, 20, 98, 57, 15), () {
    k.sweep(box(11, 20, 98, 57, 15), [BodyColours.violet.at(0.3), BodyColours.clear, BodyColours.cyan.at(0.16)]);
  });
  const at = Offset(47, 49);
  // The moon lies behind the lens and looks out on its left.
  final moon = cut(disc(at + const Offset(-1.6, 0), 25), disc(at + const Offset(6.6, -2), 22.6));
  k.cast(moon, high: 1);
  k.sweep(moon, [up(k.b, 0.6), k.b, down(k.b, 0.35), up(k.b, 0.2)]);
  k.edge(moon, 0.8);
  k.lens(
    at + const Offset(2.4, 0),
    17,
    [(1, Ring.gloss, down(k.a, 0.4)), (0.84, Ring.metal, k.b), (0.76, Ring.cup, BodyColours.black)],
    glass: 0.6,
    one: BodyColours.blue,
    two: BodyColours.amber,
    words: 'one for each  11:11',
    wordsAt: 0.92,
    wordSize: 1.7,
    wordColor: k.b,
  );
  // Eleven stars. The first one shines more than the others.
  for (final (i, (x, y)) in [
    (94.0, 30.0),
    (85.0, 38.0),
    (99.0, 41.0),
    (90.0, 48.0),
    (80.0, 53.0),
    (101.0, 54.0), //
    (92.0, 60.0), (82.0, 66.0), (98.0, 67.0), (78.0, 29.0), (88.0, 71.0),
  ].indexed) {
    final o = Offset(x, y), r = i == 0 ? 2.6 : 1.1 + (i % 3) * 0.35;
    k.glow(o, r * 3, k.b, strength: i == 0 ? 0.9 : 0.5);
    k.flat(
      Path()..addPolygon([for (var n = 0; n < 8; n++) turn(o, n.isEven ? r : r * 0.32, n * pi / 4 - pi / 2)], true),
      i == 0 ? BodyColours.light : up(k.b, 0.45),
    );
  }
  k.window(const Rect.fromLTWH(20, 24.6, 13, 6), rim: 0.7, frame: k.b);
}

/// A box of dark wood that stood in a cellar for a hundred years: green brass, a key that still turns, and somebody who
/// lives in the corner.
void cellar(Kit k) {
  k.ground(60, 82, 78);
  k.cord(flow([42, 9, 46, 2, 74, 2, 78, 9]), 3, BodyColours.cork, flatStrap: true);
  k.block(box(22, 8, 76, 72, 1.6), deep: 3, bevel: 1.2);
  // Boards that dried apart, and brass on the corners.
  for (final y in [27.0, 45.0, 63.0]) {
    k.seamLine(22, y, 98, y + 0.4, w: 0.55, dark: 0.8);
  }
  for (final (x, y, sx, sy) in [
    (22.0, 8.0, 1.0, 1.0),
    (98.0, 8.0, -1.0, 1.0),
    (22.0, 80.0, 1.0, -1.0),
    (98.0, 80.0, -1.0, -1.0),
  ]) {
    k.plate(
      poly([x, y, x + 13 * sx, y, x + 10 * sx, y + 3.4 * sy, x + 3.4 * sx, y + 10 * sy, x, y + 13 * sy]),
      of: Stuff.metal,
      color: k.b,
      high: 0.6,
    );
    k.screw(Offset(x + 3.4 * sx, y + 3.4 * sy), 1, color: k.b, angle: x * 0.1);
  }
  const at = Offset(57, 47);
  k.lens(
    at,
    22,
    [
      (1, Ring.metal, k.b),
      (0.9, Ring.grooves, down(k.b, 0.3)),
      (0.74, Ring.metal, up(k.b, 0.2)),
      (0.62, Ring.cup, BodyColours.black),
    ],
    glass: 0.5,
    one: BodyColours.cyan,
    two: BodyColours.magenta,
    high: 2.8,
  );
  // Verdigris: the damp has been here.
  k.inside(disc(at, 22), () {
    for (var i = 0; i < 90; i++) {
      final o = turn(at, k.wild(15, 22), k.wild(0.4, 3.4));
      k.flat(disc(o, k.wild(0.2, 1)), BodyColours.green.at(k.wild(0.08, 0.34)));
    }
  });
  // The key in its lock.
  k.plate(disc(const Offset(89, 34), 5), of: Stuff.metal, color: k.b, high: 0.7);
  k.hole(disc(const Offset(89, 34), 1.4));
  k.turned(const Offset(89, 34), 0.5, () {
    k.cast(box(-1, 0, 2, 11, 1), high: 1.4);
    k.fill(box(-1, 0, 2, 11, 1), Stuff.metal, BodyColours.brass);
    k.fill(cut(disc(const Offset(0, 14), 4.6), disc(const Offset(0, 14), 2.4)), Stuff.metal, BodyColours.brass);
  });
  // A web in the upper corner, and the one who made it.
  const corner = Offset(23, 9);
  final threads = [for (var i = 0; i < 6; i++) 0.04 + i * 0.3];
  for (final a in threads) {
    k.stroke(corner, turn(corner, 21, a), 0.22, BodyColours.light.at(0.5));
  }
  for (final r in [6.0, 10.0, 14.0, 18.0]) {
    for (var i = 0; i + 1 < threads.length; i++) {
      final (from, to) = (turn(corner, r, threads[i]), turn(corner, r, threads[i + 1]));
      final low = turn(corner, r * 0.86, (threads[i] + threads[i + 1]) / 2);
      k.line(
        Path()
          ..moveTo(from.dx, from.dy)
          ..quadraticBezierTo(low.dx, low.dy, to.dx, to.dy),
        0.2,
        BodyColours.light.at(0.42),
      );
    }
  }
  final home = turn(corner, 14, 0.79);
  for (var i = 0; i < 8; i++) {
    final a = i * pi / 4 + 0.3;
    k.line(
      Path()
        ..moveTo(home.dx, home.dy)
        ..lineTo(turn(home, 2, a).dx, turn(home, 2, a).dy - 0.8)
        ..lineTo(turn(home, 3.2, a).dx, turn(home, 3.2, a).dy),
      0.26,
      BodyColours.deep,
    );
  }
  k.ball(home, 1.3, BodyColours.black);
}
