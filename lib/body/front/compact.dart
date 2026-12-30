import 'package:yf_kit/yf_kit.dart' show Ph;

import '../kit.dart';

const _chrome = BodyColours.chrome, _black = BodyColours.black;

/// The lens of a small digital camera: a bright ring, a dark cone with grooves, words around the glass.
void digitalLens(
  Kit k,
  Offset at,
  double r, {
  Color? ring,
  Color one = BodyColours.violet,
  Color two = BodyColours.green,
  String words = 'zoom 3x  5.8-17.4 mm  1:2.8',
  double glass = 0.42,
  Ring outer = Ring.metal,
}) {
  final m = ring ?? _chrome;
  k.lens(
    at,
    r,
    [
      (1, outer, m),
      (0.93, Ring.cup, m),
      (0.88, Ring.metal, up(m, 0.12)),
      (0.76, Ring.words, _black),
      (0.6, Ring.grooves, _black), //
    ],
    glass: glass,
    one: one,
    two: two,
    words: words,
    wordsAt: 0.68,
    wordSize: r * 0.1,
  );
}

/// The lower edge of every small camera is here.
const _floor = 75.0;

void ruby(Kit k) {
  k.ground(60, _floor, 98);
  // The big round shutter stands high on the right.
  k.knob(92, 19, 17, 4.4, _chrome);
  k.knob(92, 14.8, 11.4, 2, up(k.a, 0.1), knurled: false);
  k.plate(box(66, 16.2, 13, 3.4, 1.2), color: down(k.a, 0.15), high: 0.4);
  final band = box(10, 20, 100, 55, 11);
  k.block(band, of: Stuff.steel, color: _chrome, deep: 1.6);
  final face = box(12, 21.8, 96, 51.4, 9.6);
  k.seam(face, w: 0.5);
  k.fill(face, k.stuff, k.a, bevel: 1.6);
  k.ribs(const Rect.fromLTWH(92.5, 34, 11, 33), 6, k.a, of: Stuff.gloss);
  k.flash(const Rect.fromLTWH(74, 26.5, 15, 6.2));
  k.lamp(const Offset(68, 29.6), 1.2, BodyColours.lampOrange, on: false);
  k.word('12.1', const Offset(27, 67.6), 2.5, up(k.a, 0.75), weight: 560);
  digitalLens(k, const Offset(47, 47.5), 22.5, one: BodyColours.rose, two: BodyColours.blue);
}

void frost(Kit k) {
  k.ground(60, 73, 100);
  k.knob(90, 21.6, 12, 2, k.b, knurled: false);
  final body = box(9, 23, 102, 50, 5.5);
  k.block(body, color: down(k.a, 0.42), top: k.a, deep: 2);
  // What the cover hides: the lens in the corner, the flash beside it.
  k.inside(body, () => k.sweep(box(74, 23, 40, 50), [k.b, down(k.b, 0.45)]));
  k.seamLine(70, 57.5, 110, 57.5);
  k.lens(
    const Offset(97, 37.5),
    9.4,
    [(1, Ring.metal, k.a), (0.88, Ring.cup, _black), (0.72, Ring.black, _black)],
    glass: 0.6,
    one: BodyColours.blue,
    two: BodyColours.cyan,
    high: 1,
  );
  k.flash(const Rect.fromLTWH(76.5, 28.5, 8, 5.4));
  k.lamp(const Offset(80.5, 40.5), 1.1, BodyColours.lampRed, on: false);
  k.word('f/3.5  35-105', const Offset(92, 64), 2.5, up(k.a, 0.3), weight: 560);
  // The cover, slid to the left.
  final cover = Path()..addPath(box2(5, 21.4, 66, 53.2, 6.5, 6.5), Offset.zero);
  k.plate(cover, color: k.a, high: 2.6, bevel: 1.5, dark: 0.75);
  k.ribs(const Rect.fromLTWH(58, 40, 7, 17), 4, k.a);
  k.stroke(const Offset(12, 29), const Offset(50, 29), 0.35, BodyColours.deep.at(0.3));
  k.stroke(const Offset(12.1, 29.4), const Offset(50.1, 29.4), 0.3, BodyColours.light.at(0.7));
  k.word('7.2', const Offset(17, 66), 5.4, k.inkOn(k.a), weight: 720, width: 80, cutIn: 0.8);
}

void peach(Kit k) {
  k.ground(60, 76, 92);
  k.knob(42, 18, 12, 2.4, _chrome, knurled: false);
  final body = box(12, 20, 96, 56, 21);
  k.block(body, deep: 2.6, bevel: 2.6);
  k.seam(Path()..addPath(box(15.4, 23.4, 89.2, 49.2, 18), Offset.zero), w: 0.35);
  k.flash(const Rect.fromLTWH(26, 27.6, 15, 5.6), round: 2.8);
  k.window(const Rect.fromLTWH(47, 28.4, 5.4, 4), round: 1.6);
  k.word('8.0 megapixels', const Offset(34, 67.4), 2.4, k.inkOn(k.a), cutIn: 0.7);
  // The dark ring around the lens stands on a wide shallow dish.
  k.lens(
    const Offset(74, 48.5),
    24,
    [
      (1, Ring.cup, k.a),
      (0.93, Ring.gloss, k.b),
      (0.76, Ring.metal, BodyColours.copper),
      (0.72, Ring.words, _black),
      (0.57, Ring.grooves, _black), //
    ],
    glass: 0.42,
    one: BodyColours.amber,
    two: BodyColours.rose,
    words: '35 mm equiv.  1:2.8-4.9',
    wordsAt: 0.645,
    wordSize: 2.2,
  );
  k.lamp(const Offset(26, 42), 1.3, BodyColours.lampOrange, on: false);
}

void lagoon(Kit k) {
  k.ground(60, 76, 94);
  k.knob(90, 20.4, 14, 3.4, k.b);
  k.knob(90, 17.2, 8.5, 1.2, k.b, knurled: false);
  final hump = box2(36, 14.5, 36, 14, 6, 0);
  k.fill(hump, k.stuff, k.a);
  k.flash(const Rect.fromLTWH(44, 17.4, 20, 4.8));
  final body = Path.combine(PathOperation.union, box(12, 22, 97, 54, 9), box(8, 26, 20, 50, 8));
  k.block(body, deep: 2.2, bevel: 1.8);
  k.plate(box(10.5, 32, 13.5, 38, 5), of: Stuff.rubber, color: down(k.a, 0.62), high: 0.7);
  k.word('18x', const Offset(98, 33), 5.2, k.b, weight: 740, width: 78);
  k.word('28-504 mm', const Offset(98.4, 37.6), 2, up(k.a, 0.75));
  final at = k.tube(
    const Offset(53, 45),
    [
      (1, Ring.metal, k.b),
      (0.92, Ring.metal, down(k.b, 0.18)),
      (0.82, Ring.metal, k.b),
      (0.74, Ring.metal, down(k.b, 0.12)), //
    ],
    25.5,
    step: 2.6,
    way: const Offset(0.42, 0.5),
  );
  k.lens(
    at,
    18.6,
    [(1, Ring.metal, up(k.a, 0.1)), (0.94, Ring.words, _black), (0.78, Ring.grooves, _black)],
    glass: 0.6,
    one: BodyColours.cyan,
    two: BodyColours.magenta,
    high: 0.4,
    words: 'long zoom 18x  5.0-90.0 mm  1:3.1-5.9',
    wordsAt: 0.865,
    wordSize: 1.8,
  );
}

void pebble(Kit k) {
  k.ground(60, 82, 56);
  // The dial stands out at the side, half of it hidden in the body.
  k.lens(const Offset(84.5, 30), 11.5, [(1, Ring.ribs, k.b), (0.8, Ring.metal, k.a)], glass: 0.01, high: 1.4);
  k.knob(53, 6.2, 11, 2.4, k.b, knurled: false);
  final body = box(35, 8, 50, 74, 13);
  k.block(body, deep: 2.4, bevel: 2);
  k.seamLine(35, 50.5, 85, 50.5);
  digitalLens(
    k,
    const Offset(57, 30),
    15.5,
    ring: down(k.a, 0.12),
    one: BodyColours.green,
    two: BodyColours.violet,
    words: '2.0 mega  7 mm  1:2.4',
  );
  k.flash(const Rect.fromLTWH(74, 13, 5.6, 5.6), round: 2);
  k.window(const Rect.fromLTWH(41, 11.6, 5, 4));
  // The little green window with what is left.
  k.plate(box(42, 55.6, 36, 13.4, 3), of: Stuff.gloss, color: down(k.b, 0.6), high: 0.5, shine: false);
  k.display(const Rect.fromLTWH(46, 58.2, 28, 8.2), words: '1600  36', size: 5.6);
  k.word('2.0 mega', const Offset(60, 74.6), 2.6, k.inkOn(k.a), cutIn: 0.7);
}

void orchid(Kit k) {
  k.ground(60, 84, 54);
  // Below: the slab with the keys. Above it the one with the lens, pushed up.
  k.block(box(33, 24, 54, 60, 8), color: down(k.a, 0.2), deep: 1.4);
  k.plate(box(35.6, 57, 48.8, 24.4, 5.5), of: Stuff.gloss, color: k.b, high: 0.3, shine: false);
  for (var y = 0; y < 3; y++) {
    for (var x = 0; x < 3; x++) {
      final key = box(38.2 + x * 15.2, 61.2 + y * 6.4, 13.2, 5, 2.3);
      k.plate(key, of: Stuff.pearl, color: up(k.b, 0.35), high: 0.6, bevel: 0.6);
      k.word('${y * 3 + x + 1}', Offset(44.8 + x * 15.2, 63.7 + y * 6.4), 3.2, k.inkOn(k.b), weight: 700);
    }
  }
  final slab = box(33, 5, 54, 54, 8);
  k.plate(slab, high: 2.6, bevel: 1.5, dark: 0.7);
  k.plate(box(37, 9, 46, 21, 6), of: Stuff.gloss, color: down(k.a, 0.72), high: 0.3, bevel: 0.6);
  digitalLens(
    k,
    const Offset(49, 19.5),
    8.6,
    ring: k.b,
    one: BodyColours.rose,
    two: BodyColours.violet,
    glass: 0.55,
    words: '',
  );
  k.flash(const Rect.fromLTWH(63, 15.6, 9, 4.4));
  // The round mirror for a picture of oneself.
  final mirror = const Offset(78, 22.6);
  k.flat(disc(mirror, 3), BodyColours.chrome);
  k.sweep(disc(mirror, 2.5), [BodyColours.light, BodyColours.steel, BodyColours.light]);
  k.ribs(const Rect.fromLTWH(50, 52.8, 20, 3.4), 9, k.b);
  k.word('5 mm  1:2.9', const Offset(60, 41), 2.6, k.inkOn(k.a), cutIn: 0.7);
}

void lilac(Kit k) {
  k.ground(60, 75, 94);
  k.knob(80, 18.6, 13, 2.8, k.b, knurled: false);
  k.block(box(10, 20.5, 100, 55, 19), deep: 2.4, bevel: 2.4);
  k.line(box(13.4, 24, 93.2, 48, 16), 0.5, k.b.at(0.7));
  k.flash(const Rect.fromLTWH(70, 26.6, 17, 5.4), round: 2.7);
  k.lamp(const Offset(64.5, 29.3), 1.1, BodyColours.lampOrange, on: false);
  digitalLens(
    k,
    const Offset(42, 48),
    21,
    ring: k.b,
    one: BodyColours.magenta,
    two: BodyColours.cyan,
    words: 'soft zoom  1:2.8-5.2',
  );
  // A mirror in the shape of a heart, in a bright frame.
  final h = const Offset(86, 51);
  k.plate(k.heart(h, 11.4), of: Stuff.gloss, color: k.b, high: 1.4, shine: false);
  final glass = k.heart(h + const Offset(0, 0.2), 8.8);
  k.sweep(glass, [up(k.a, 0.85), down(k.a, 0.35), up(k.a, 0.55), up(k.a, 0.9)], stops: [0, 0.45, 0.55, 1]);
  k.edge(glass, 0.8, sunk: true, dark: 0.4);
}

void skyline(Kit k) {
  k.ground(60, 73, 104);
  k.knob(24, 23.2, 15, 1.7, k.b, knurled: false);
  k.block(box(6, 24.6, 108, 48.6, 3.4), deep: 1.8, bevel: 0.9);
  // One dark band of glass across, with the square window of the lens in it.
  final band = box(74, 24.6, 32, 48.6, 0.6);
  k.sweep(band, [up(k.b, 0.2), k.b, down(k.b, 0.6)]);
  k.seamLine(74, 24.6, 74, 73.2);
  k.seamLine(106, 24.6, 106, 73.2);
  final window = box(77.4, 34, 25.2, 25.2, 2.6);
  k.plate(window, of: Stuff.satin, color: BodyColours.chrome, high: 0.9, bevel: 0.6);
  k.hole(box(79, 35.6, 22, 22, 1.6), color: k.b, deep: 1.6);
  k.lens(
    const Offset(90, 46.6),
    8.8,
    [(1, Ring.grooves, _black), (0.8, Ring.metal, down(k.a, 0.3)), (0.76, Ring.black, _black)],
    glass: 0.68,
    one: BodyColours.blue,
    two: BodyColours.amber,
    high: 0.5,
  );
  k.sweep(poly([79, 35.6, 94, 35.6, 84, 57.6, 79, 57.6]), [BodyColours.light.at(0.32), BodyColours.light.at(0.02)]);
  k.flash(const Rect.fromLTWH(80, 27.6, 12, 3.6), round: 0.6);
  k.lamp(const Offset(98.4, 29.4), 0.9, BodyColours.lampBlue);
  k.word('5.0', const Offset(16, 66), 5.6, k.b, weight: 720, width: 78, cutIn: 0.7);
  k.word('17 mm thin', const Offset(30, 66.8), 2.3, k.b.at(0.8), cutIn: 0.6);
  for (var i = 0; i < 3; i++) {
    k.seamLine(6.6, 29.4 + i * 1.5, 40.0 - i * 7, 29.4 + i * 1.5, w: 0.3);
  }
}

void fern(Kit k) {
  k.ground(60, 75, 96);
  k.knob(94, 19.4, 11, 2.4, k.b, knurled: false);
  k.block(box(9, 21, 102, 54, 7), deep: 2.2);
  digitalLens(
    k,
    const Offset(74, 50),
    19.5,
    one: BodyColours.green,
    two: BodyColours.amber,
    words: 'macro  7.6 mm  1:2.6',
  );
  k.flash(const Rect.fromLTWH(86, 25, 15, 5));
  k.window(const Rect.fromLTWH(70, 25.4, 6.6, 4.4));
  k.word('4.0', const Offset(103, 69), 4, k.inkOn(k.a), weight: 700, cutIn: 0.7);
  // The green front, pushed aside until the lens is free, with the grip that pushes it.
  final front = Path.combine(PathOperation.difference, box2(6, 19.8, 47, 56.4, 7, 7), disc(const Offset(74, 50), 22.6));
  k.plate(front, color: k.b, high: 2, bevel: 1.4, dark: 0.65);
  k.plate(box(38.6, 25.6, 6.6, 44.8, 3.2), of: Stuff.steel, color: BodyColours.chrome, high: 1, upright: true);
  k.ribs(const Rect.fromLTWH(39.9, 37, 4, 22), 9, k.b, upright: false);
  // A leaf, pressed into the green.
  final leaf = Path()
    ..moveTo(14, 66)
    ..cubicTo(8, 48, 18, 34, 33, 29)
    ..cubicTo(36, 46, 30, 60, 14, 66)
    ..close();
  k.edge(leaf, 1, sunk: true, dark: 0.35, light: 0.4);
  k.seam(flow([12.4, 69, 19, 56, 32, 31]), w: 0.45);
  for (var i = 0; i < 4; i++) {
    final x = 17.4 + i * 3.2, y = 59.4 - i * 6.4;
    k.seam(flow([x, y, x - 1.6, y - 4, x - 2.4 + i * 0.5, y - 8]), w: 0.32);
    k.seam(flow([x, y, x + 4, y - 0.6, x + 8.4 - i * 0.6, y - 3.6]), w: 0.32);
  }
}

void brick(Kit k) {
  k.ground(60, 77, 98);
  k.knob(84, 17.8, 19, 5.6, k.b);
  k.knob(84, 12.4, 15, 1.2, k.b, knurled: false);
  k.knob(22, 16.2, 11, 3.4, BodyColours.chrome, knurled: false);
  k.block(box(12, 20, 98, 57, 6), deep: 2.8, bevel: 1.8);
  // A grip for the whole hand, with the two batteries in it.
  k.plate(box(8, 15.6, 27, 62.4, 9), high: 2.4, bevel: 2, dark: 0.6);
  k.plate(box(11, 26, 19, 46, 7), of: Stuff.rubber, color: k.b, high: 0.4);
  k.word('2 x AA', const Offset(98.6, 71.6), 2.5, k.inkOn(k.a), cutIn: 0.6);
  k.window(const Rect.fromLTWH(56, 23.6, 11, 6.4), rim: 1.4);
  k.flash(const Rect.fromLTWH(84, 25, 19, 7.4));
  k.lamp(const Offset(76.4, 28.6), 1.3, BodyColours.lampRed, on: false);
  digitalLens(
    k,
    const Offset(67, 53.4),
    21.6,
    ring: k.b,
    one: BodyColours.amber,
    two: BodyColours.violet,
    words: 'zoom 4x  5.8-23.2 mm  1:2.6',
  );
  k.word('4 x', const Offset(98, 40), 4.4, k.b, weight: 740, width: 80, cutIn: 0.6);
}

void mint(Kit k) {
  k.ground(60, 77, 100);
  // The half that stays: a plain slab with a dark window.
  k.knob(97, 19.4, 13, 2.4, k.b, knurled: false);
  k.block(box(46, 21, 66, 55, 8), deep: 2.2, bevel: 1.6);
  k.plate(box(56, 28, 48, 33, 3.6), of: Stuff.gloss, color: k.b, high: 0.3, bevel: 0.7);
  k.word('turns 210', const Offset(80, 52), 3.2, up(k.a, 0.3), weight: 600);
  final arc = Path()..addArc(const Rect.fromLTWH(70, 33, 20, 20), pi * 1.12, pi * 0.76);
  k.line(arc, 0.7, up(k.a, 0.3));
  k.flat(poly([90.6, 39.6, 87, 38.2, 89.9, 35.7]), up(k.a, 0.3));
  k.word('3.3', const Offset(103.6, 69), 4, k.inkOn(k.a), weight: 700, cutIn: 0.7);
  // The joint, and the half that turns, tipped a little so that one sees that it does.
  k.barrel(const Rect.fromLTWH(41, 26, 6.4, 45), k.b, kind: Ring.ribs);
  k.turned(const Offset(24, 48.5), -0.05, () {
    k.block(box(-18, -31, 35, 60, 12), deep: 2.6, bevel: 2.2);
    k.flash(const Rect.fromLTWH(-10.5, -26, 20, 5.4), round: 2.4);
    digitalLens(
      k,
      const Offset(-0.6, 0),
      14.6,
      ring: k.a,
      one: BodyColours.green,
      two: BodyColours.rose,
      words: '1:2.6  8 mm',
    );
    k.lamp(const Offset(-0.6, 21), 1.2, BodyColours.lampGreen);
  });
}

void tide(Kit k) {
  k.ground(60, 78, 100);
  k.cord(
    flow([109, 30, 116.6, 36, 114.4, 52, 117, 66, 112, 73, 109.4, 64, 112.4, 50, 109, 37]),
    2.6,
    k.b,
    flatStrap: true,
    stitched: true,
  );
  k.plate(box(78, 13.4, 19, 6, 2.4), of: Stuff.rubber, color: k.b, high: 0.6);
  k.block(box(8, 20, 103, 57, 13), deep: 2.8, bevel: 2.4);
  k.plate(box(17, 25.6, 85, 46, 9), of: Stuff.satin, color: down(k.a, 0.28), high: 0.7, bevel: 1);
  // Seven bolts hold a thick round of glass.
  k.lens(
    const Offset(50, 48.6),
    24.4,
    [(1, Ring.metal, k.b), (0.8, Ring.cup, _black), (0.74, Ring.metal, BodyColours.steel), (0.7, Ring.black, _black)],
    glass: 0.62,
    one: BodyColours.cyan,
    two: BodyColours.green,
    high: 3,
  );
  for (var i = 0; i < 7; i++) {
    k.screw(turn(const Offset(50, 48.6), 21.9, i * 2 * pi / 7 - pi / 2), 1.5, angle: i * 1.3);
  }
  k.line(
    Path()..addArc(Rect.fromCircle(center: const Offset(50, 48.6), radius: 17), pi * 1.02, pi * 0.5),
    1.1,
    BodyColours.light.at(0.35),
    blur: 0.2,
  );
  k.flash(const Rect.fromLTWH(80, 30.6, 16, 6.6), frame: k.b);
  k.word('10 m', const Offset(88, 50), 6.4, k.b, weight: 760, width: 78);
  k.word('water  dust  frost', const Offset(88, 56.6), 1.9, up(k.a, 0.7));
  k.lamp(const Offset(79.6, 65), 1.3, BodyColours.lampRed, on: false);
  for (final (x, y) in [(13.4, 26.6), (105.4, 26.6), (13.4, 70.4), (105.4, 70.4)]) {
    k.screw(Offset(x, y), 2.9, color: k.b, angle: x * y, cross: true);
  }
}

void barrel(Kit k) {
  k.ground(58, 82, 92);
  // The body is only a grip that hangs beside the tube.
  k.knob(97, 21.4, 14, 4, k.b);
  k.block(box(58, 23, 53, 52, 9), deep: 2.4, bevel: 1.8);
  k.plate(box(88, 29, 19, 42, 7.5), of: Stuff.leather, color: k.b, high: 0.5);
  k.fill(soft([40, 14, 45, 4.4, 72, 4.4, 80, 22, 40, 24], 2.6), k.stuff, down(k.a, 0.12));
  k.flash(const Rect.fromLTWH(47, 7.2, 23, 5.2));
  final at = k.tube(
    const Offset(47, 44),
    [(1, Ring.metal, k.a), (0.97, Ring.ribs, k.b), (0.92, Ring.metal, k.a)],
    36,
    step: 2.2,
    way: const Offset(0.1, 0.55),
  );
  k.lens(
    at,
    32.4,
    [(1, Ring.metal, up(k.a, 0.2)), (0.93, Ring.words, k.b), (0.78, Ring.grooves, _black)],
    glass: 0.6,
    one: BodyColours.magenta,
    two: BodyColours.green,
    high: 0.3,
    words: 'large zoom  9.7-48.5 mm  1:2.0-2.4  67 mm',
    wordsAt: 0.855,
    wordSize: 2.4,
  );
  k.word('5x', const Offset(82.6, 68.6), 4.6, k.inkOn(k.a), weight: 740, width: 78, cutIn: 0.5);
}

void honey(Kit k) {
  k.ground(60, 76, 92);
  k.knob(76, 18.2, 14, 2.6, k.b, knurled: false);
  final body = box(11, 20, 98, 56, 26);
  k.block(body, color: k.b, top: k.a, deep: 2.4, bevel: 2.4);
  // Honey runs down over the white shell.
  final run = Path()
    ..moveTo(6, 16)
    ..lineTo(114, 16)
    ..lineTo(114, 47)
    ..cubicTo(110, 50, 107, 48, 105, 51)
    ..cubicTo(103, 60, 97, 60, 96, 51)
    ..cubicTo(95, 45, 90, 45, 88.6, 50)
    ..cubicTo(88, 68, 78, 69, 77.4, 54)
    ..cubicTo(76, 47, 40, 47, 37, 55)
    ..cubicTo(35, 63, 29, 62, 28, 54)
    ..cubicTo(27, 48, 22, 48, 20.6, 53)
    ..cubicTo(19, 57, 14, 56, 13, 51)
    ..lineTo(6, 48)
    ..close();
  final shell = both(body, run);
  k.inside(body, () => k.cast(shell, high: 1.3, dark: 0.35));
  k.fill(shell, k.stuff, k.a, bevel: 1.8);
  digitalLens(
    k,
    const Offset(56, 47),
    20.4,
    ring: k.b,
    one: BodyColours.amber,
    two: BodyColours.rose,
    words: 'zoom 3x  6.3-18.9 mm  1:3.1',
  );
  k.flash(const Rect.fromLTWH(80, 27, 15, 5.2), round: 2.6);
  k.lamp(const Offset(28, 32), 1.2, BodyColours.lampOrange, on: false);
}

void alley(Kit k) {
  k.ground(60, 75, 104);
  k.shoe(60, 22.4);
  k.knob(98, 22.4, 11, 1.8, BodyColours.steel, knurled: false);
  k.knob(82, 22.4, 12, 3, k.b);
  k.block(box(5, 23.6, 110, 51.4, 4.4), deep: 1.8, bevel: 1.1);
  // The grip is a long ridge of rubber, nothing more.
  k.plate(box(12, 28.6, 12.6, 42, 5), of: Stuff.rubber, color: up(k.a, 0.06), high: 1.8, dark: 0.7);
  k.lens(
    const Offset(63, 49.4),
    20.6,
    [
      (1, Ring.black, up(k.a, 0.08)),
      (0.95, Ring.knurl, up(k.a, 0.05)),
      (0.8, Ring.paint, BodyColours.lampOrange),
      (0.78, Ring.words, k.a),
      (0.6, Ring.grooves, k.a), //
    ],
    glass: 0.46,
    one: BodyColours.blue,
    two: BodyColours.amber,
    words: 'fixed 28 mm  1:2.8',
    wordsAt: 0.69,
    wordSize: 2.2,
  );
  k.flash(const Rect.fromLTWH(92, 28.4, 14, 4.6), frame: k.b);
  k.grille(const Rect.fromLTWH(93, 65, 8, 3), 5, 2);
  k.lamp(const Offset(88, 38), 0.9, BodyColours.lampGreen);
}

void sherbet(Kit k) {
  k.ground(60, 74, 102);
  k.knob(30, 22.4, 14, 1.8, BodyColours.chrome, knurled: false);
  final body = box(7, 23.6, 106, 50, 11);
  k.block(body, deep: 1.8, bevel: 1.4);
  // The second colour comes up like a wave, with a thin wire between the two.
  final wave = Path()
    ..moveTo(0, 63)
    ..cubicTo(22, 52, 34, 74, 56, 58)
    ..cubicTo(74, 45, 82, 40, 120, 46)
    ..lineTo(120, 90)
    ..lineTo(0, 90)
    ..close();
  k.fill(both(body, wave), k.stuff, k.b, bevel: 1.4);
  k.inside(body, () {
    k.line(wave, 1.1, down(BodyColours.chrome, 0.4));
    k.line(wave.shift(const Offset(-0.1, -0.2)), 0.55, up(BodyColours.chrome, 0.8));
  });
  k.lens(
    const Offset(95, 37.4),
    9.6,
    [(1, Ring.metal, BodyColours.chrome), (0.86, Ring.cup, up(k.a, 0.4)), (0.74, Ring.black, _black)],
    glass: 0.62,
    one: BodyColours.rose,
    two: BodyColours.green,
    high: 1.2,
  );
  k.flash(const Rect.fromLTWH(69, 34, 13, 5), round: 2.4);
  k.word('6.0', const Offset(97, 66), 4.6, k.inkOn(k.b), weight: 700, width: 80, cutIn: 0.8);
  // A cord with two sweets on it.
  k.cord(flow([8, 32, 3.4, 40, 6, 52, 3, 62]), 1.3, BodyColours.bone);
  k.rivet(const Offset(3.4, 64), 2.8, k.a);
  k.rivet(const Offset(4, 69.4), 2.8, k.b);
}

void sparkle(Kit k) {
  k.ground(60, 75, 94);
  k.knob(86, 18.2, 15, 2.8, k.b, knurled: false);
  final body = box(10, 20, 100, 55.6, 14);
  k.block(body, deep: 2.4, bevel: 2);
  // Glitter under the lacquer: small ones by the hundred, large ones that catch the lamp.
  k.inside(body, () {
    for (var i = 0; i < 240; i++) {
      final at = Offset(k.wild(10, 110), k.wild(20, 76)), r = k.wild(0.25, 0.8);
      if (!k.sees(r, 1)) continue;
      final colour = mix(BodyColours.pearls[i % 5], i.isEven ? BodyColours.light : k.b, k.wild(0, 0.7));
      k.flat(k.star(at, r, n: 3, waist: 0.6, angle: k.wild(0, 3)), colour.at(k.wild(0.4, 0.95)));
    }
    for (var i = 0; i < 16; i++) {
      final at = Offset(k.wild(14, 106), k.wild(24, 72)), r = k.wild(1.4, 3);
      k.glow(at, r * 1.3, BodyColours.light, strength: 0.6);
      k.flat(k.star(at, r, waist: 0.12), BodyColours.light.at(0.95));
    }
  });
  digitalLens(
    k,
    const Offset(45, 48.4),
    21,
    ring: k.b,
    one: BodyColours.magenta,
    two: BodyColours.cyan,
    words: 'star filter  1:2.8',
  );
  k.flash(const Rect.fromLTWH(72, 26.4, 16, 5.4), round: 2.7);
  // A cut stone in the shape of a star.
  final at = const Offset(88, 52), stone = k.star(at, 9.4, n: 5, waist: 0.5);
  k.plate(stone, of: Stuff.steel, color: BodyColours.chrome, high: 1.2, bevel: 0.5);
  for (var i = 0; i < 10; i++) {
    final a = turn(at, i.isEven ? 8 : 4, -pi / 2 + i * pi / 5),
        b = turn(at, i.isOdd ? 8 : 4, -pi / 2 + (i + 1) * pi / 5);
    k.flat(
      poly([at.dx, at.dy, a.dx, a.dy, b.dx, b.dy]),
      mix(k.b, i.isEven ? BodyColours.light : BodyColours.deep, i % 3 == 0 ? 0.6 : 0.22),
    );
  }
  k.glow(at - const Offset(2.4, 3), 5, BodyColours.light, strength: 0.8);
}

void clip(Kit k) {
  k.ground(60, 75, 96);
  k.knob(30, 18.8, 13, 2.4, k.b, knurled: false);
  k.block(box(9, 20.6, 102, 55, 9), deep: 2.4, bevel: 1.8);
  k.plate(
    box(78.6, 20.6, 1.6, 55, 0),
    of: Stuff.steel,
    color: BodyColours.chrome,
    high: 0.3,
    bevel: 0.3,
    upright: true,
  );
  digitalLens(
    k,
    const Offset(46, 49),
    21.4,
    ring: k.b,
    one: BodyColours.blue,
    two: BodyColours.rose,
    words: '320 x 240  15 a second',
  );
  // The dial stands on the strip of film.
  const at = Offset(95, 43);
  k.lens(at, 11.4, [(1, Ring.knurl, k.b), (0.84, Ring.metal, up(k.b, 0.3))], glass: 0.01, high: 1.6);
  k.flat(disc(at, 9), up(k.b, 0.2));
  for (final (i, icon) in [Ph.filmStrip, Ph.camera, Ph.moon, Ph.flower].indexed) {
    k.icon(icon, turn(at, i == 0 ? 0 : 6.6, i * pi / 2 + pi / 4), i == 0 ? 6.6 : 3, i == 0 ? k.a : down(k.b, 0.5));
  }
  k.flat(poly([84.6, 41.8, 82, 43, 84.6, 44.2]), BodyColours.bone);
  k.grille(const Rect.fromLTWH(91, 61.4, 8, 8), 6, 6, round: true);
  k.lamp(const Offset(95, 26.6), 1.3, BodyColours.lampRed);
  k.word('clips', const Offset(18, 28), 3, up(k.a, 0.8), weight: 640);
}

void wiggle(Kit k) {
  k.ground(60, 77, 106);
  k.knob(99, 19, 13, 2.8, BodyColours.lampRed, knurled: false);
  k.plate(box2(35, 12.4, 50, 12, 5, 0), high: 0.6);
  k.flash(const Rect.fromLTWH(41, 15.2, 25, 5.8));
  k.window(const Rect.fromLTWH(72, 15.6, 8, 5));
  k.block(box(4, 21, 112, 56, 10), deep: 2.6, bevel: 1.8);
  // Four eyes behind one plate, each a little farther than the one before.
  k.plate(box(8.6, 31.6, 102.8, 33, 9), of: Stuff.gloss, color: down(k.a, 0.35), high: 0.8, bevel: 0.9);
  for (var i = 0; i < 4; i++) {
    final at = Offset(23.4 + i * 24.4, 47.8);
    k.lens(
      at,
      11.2,
      [(1, Ring.metal, k.b), (0.86, Ring.words, _black), (0.68, Ring.grooves, _black)],
      glass: 0.54,
      one: [BodyColours.violet, BodyColours.blue, BodyColours.cyan, BodyColours.green][i],
      two: BodyColours.amber,
      high: 1.4,
      words: '30 mm',
      wordsAt: 0.775,
      wordSize: 1.4,
    );
    k.word('${i + 1}', Offset(at.dx, 62.2), 2, k.b);
  }
  k.word('four at once', const Offset(22, 70.6), 2.8, k.b, weight: 640);
  k.lug(const Offset(4.4, 30));
  k.lug(const Offset(115.6, 30));
}
