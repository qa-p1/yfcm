import '../kit.dart';
import 'controls.dart';

const _black = BodyColours.black, _chrome = BodyColours.chrome;

void slide(Kit k) {
  // The keys lie on the slab behind; the one with the screen is pushed up.
  k.block(box(4, 34, 92, 141, 17), color: down(k.a, 0.1), deep: 1.4);
  k.plate(box(7.4, 118, 85.2, 53.4, 14), of: Stuff.gloss, color: k.b, high: 0.2, shine: false);
  k.plate(box(2.6, 4, 94.8, 121, 16), high: 3, bevel: 1.8, dark: 0.7);
  k.slits(const Rect.fromLTWH(41, 7, 18, 1.8), 1);
  k.screen(k.fitted(13, w: 79, h: 105), rim: 2, round: 2);
  k.pad(
    const Offset(50, 149.6),
    20.4,
    [BodyUse.cameras, BodyUse.turn, BodyUse.controls, BodyUse.lens],
    color: up(k.b, 0.5),
    cap: k.b,
    ring: _chrome,
  );
  k.key(BodyUse.roll, const Offset(18, 137), w: 13, h: 9, round: 4.5, color: up(k.b, 0.5), of: Stuff.pearl);
  k.dial(BodyUse.light, const Offset(82, 157), 7.8, color: up(k.b, 0.35), face: down(k.b, 0.4));
}

void flip(Kit k) {
  k.block(box2(2.6, 118, 94.8, 57, 7, 20), deep: 0.6, bevel: 1.8);
  k.plate(box2(6.6, 124, 86.8, 47.4, 5, 16), color: up(k.a, 0.14), high: 0.2, bevel: 0.6);
  k.block(box2(2.6, 5, 94.8, 111, 20, 7), deep: 2, bevel: 1.8);
  k.plate(box2(6, 8.4, 88, 104, 16, 5), of: Stuff.gloss, color: down(k.b, 0.6), high: 0.2, bevel: 0.6, shine: false);
  k.slits(const Rect.fromLTWH(40, 10.6, 20, 1.6), 1);
  final s = k.fitted(14.4, w: 71, h: 94);
  k.line(box(s.left - 0.5, s.top - 0.5, s.width + 1, s.height + 1, 1.2), 0.6, BodyColours.deep);
  k.place(s);
  // The axle: three pieces, the outer ones belong to the base.
  k.barrel(const Rect.fromLTWH(5, 112.6, 17, 9), k.b);
  k.barrel(const Rect.fromLTWH(22.6, 112.6, 54.8, 9), k.a);
  k.barrel(const Rect.fromLTWH(78, 112.6, 17, 9), k.b);
  k.pad(
    const Offset(50, 148.6),
    20.4,
    [BodyUse.cameras, BodyUse.turn, BodyUse.controls, BodyUse.roll],
    color: k.b,
    cap: _chrome,
  );
  k.dial(BodyUse.light, const Offset(18.4, 146), 8);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(77, 134, 10, 25));
}

/// A field on glass that is only a sign with a little light behind it.
void _touch(Kit k, BodyUse use, Offset at, Color color, {double r = 6}) =>
    k.key(use, at, w: r * 2, h: r * 2, round: r, color: color, of: Stuff.gloss, size: r, high: 0.5);

void first(Kit k) {
  k.block(box(2.6, 4, 94.8, 171, 17), of: Stuff.steel, color: _chrome, deep: 1.4, bevel: 1);
  k.fill(box(4.8, 6.2, 90.4, 166.6, 15), k.stuff, k.a, bevel: 0.7, shine: false);
  k.sweep(poly([5, 10, 80, 6.4, 40, 60, 5, 96]), [BodyColours.light.at(0.1), BodyColours.light.at(0)]);
  k.slits(const Rect.fromLTWH(41, 9.6, 18, 1.6), 1);
  final s = k.fitted(15, w: 84, h: 112);
  k.place(s, round: 0.6);
  k.slide(BodyUse.light, const Rect.fromLTWH(30, 127.4, 44, 14), color: k.b);
  for (final (use, x, y) in [
    (BodyUse.cameras, 14.0, 146.0),
    (BodyUse.roll, 27.0, 161.0),
    (BodyUse.turn, 73.0, 161.0),
    (BodyUse.controls, 86.0, 146.0),
  ]) {
    _touch(k, use, Offset(x, y), up(k.a, 0.12));
  }
  // The one round button.
  k.shutter(const Offset(50, 157), 13, ring: k.b, cap: up(k.a, 0.08));
}

void keys(Kit k) {
  k.block(box(2.6, 4, 94.8, 171, 13), of: Stuff.satin, color: k.b, deep: 1.6, bevel: 1.2);
  k.fill(box(5.2, 6.6, 89.6, 165.8, 11), k.stuff, k.a, bevel: 1);
  k.slits(const Rect.fromLTWH(40, 8.6, 20, 1.6), 1);
  k.screen(k.fitted(13, w: 76, h: 101), rim: 2, color: down(k.a, 0.3));
  // The ball rolls and clicks: it takes the picture.
  k.shutter(const Offset(50, 129), 9.6, ring: _chrome, cap: up(k.b, 0.6), cupped: false);
  k.key(BodyUse.roll, const Offset(15, 128), w: 15, h: 9, round: 3, color: up(k.a, 0.08), ink: BodyColours.lampGreen);
  k.key(BodyUse.lens, const Offset(32, 128), w: 13, h: 9, round: 3, color: up(k.a, 0.08));
  k.key(BodyUse.turn, const Offset(68, 128), w: 13, h: 9, round: 3, color: up(k.a, 0.08));
  k.key(BodyUse.controls, const Offset(85, 128), w: 15, h: 9, round: 3, color: up(k.a, 0.08));
  // Three rows of letters are printed on one soft mat; the row below them works.
  k.plate(box(7, 138.6, 86, 17.4, 4), color: up(k.a, 0.05), high: 0.3, bevel: 0.5);
  const rows = ['QWERTYUIOP', 'ASDFGHJKL-', '.ZXCVBNM,?'];
  for (var y = 0; y < 3; y++) {
    for (var x = 0; x < 10; x++) {
      final o = Offset(12.6 + x * 8.3, 142.2 + y * 5.1);
      k.edge(box(o.dx - 3.6, o.dy - 2.1, 7.2, 4.2, 1.4), 0.6, light: 0.3, dark: 0.4);
      k.word(rows[y][x], o, 3.1, up(k.b, 0.5), weight: 640);
    }
  }
  k.hasBoth = true;
  if (k.flashes)
    k.key(
      BodyUse.flash,
      const Offset(15.6, 164),
      w: 16,
      h: 8.4,
      round: 3,
      color: up(k.a, 0.1),
      ink: BodyColours.lampYellow,
    );
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(33, 160.6, 34, 6.6), up(k.a, 0.3), sign: false);
  k.key(BodyUse.cameras, const Offset(84.4, 164), w: 16, h: 8.4, round: 3, color: up(k.a, 0.1));
}

void selfie(Kit k) {
  k.block(box(2.6, 4, 94.8, 171, 19), of: Stuff.steel, color: k.b, deep: 1.2, bevel: 1);
  k.fill(box(4.2, 5.6, 91.6, 167.8, 17.6), Stuff.gloss, _black, bevel: 0.4, shine: false);
  // The whole edge of the screen is a lamp for the face.
  final lit = box(5.8, 7.2, 88.4, 164.6, 16);
  k.sweep(lit, [BodyColours.light, up(BodyColours.screenGlow, 0.72), up(k.b, 0.7)]);
  final s = k.fitted(18, w: 78, h: 104);
  k.line(box(s.left, s.top, s.width, s.height, 7), 2, BodyColours.light, blur: 1);
  k.place(s, round: 7);
  k.flat(disc(const Offset(50, 12.6), 2), BodyColours.deep);
  k.lamp(const Offset(50, 12.6), 0.9, BodyColours.lampBlue, on: false);
  k.slide(BodyUse.light, const Rect.fromLTWH(32, 124, 40, 14), color: down(k.b, 0.6), knob: k.b);
  k.shutter(const Offset(50, 152), 14, ring: BodyColours.light, cap: k.b, cupped: false);
  for (final (use, x, y) in [
    (BodyUse.flash, 14.6, 143.0),
    (BodyUse.roll, 26.0, 158.4),
    (BodyUse.turn, 74.0, 158.4),
    (BodyUse.controls, 85.4, 143.0),
  ]) {
    _touch(k, use, Offset(x, y), BodyColours.light, r: 6.2);
  }
}

void webcam(Kit k) {
  // An old screen on a desk, with the ball clipped to its upper edge.
  k.plate(soft([34, 160, 66, 160, 74, 174, 26, 174], 3), of: Stuff.plastic, color: down(k.a, 0.12), high: 0.6);
  k.plate(box(18, 171, 64, 5, 2.4), color: down(k.a, 0.06), high: 0.8);
  k.block(box2(3, 20, 94, 142, 7, 10), deep: 2.4, bevel: 2);
  k.plate(box(37, 14, 26, 9, 3), color: down(k.a, 0.1), high: 1);
  k.cord(flow([62, 13, 76, 6, 90, 9, 98, 24]), 1.8, down(k.a, 0.55));
  k.ball(const Offset(50, 11), 9.4, k.a);
  k.lens(
    const Offset(50, 11),
    5.4,
    [(1, Ring.metal, k.b), (0.82, Ring.black, _black)],
    glass: 0.56,
    one: BodyColours.blue,
    high: 0.6,
  );
  k.lamp(const Offset(50, 3.8), 0.7, BodyColours.lampGreen);
  k.well(k.fitted(28, w: 75, h: 100), rim: 4.4, round: 3, color: down(k.a, 0.25));
  k.shutter(const Offset(50, 146), 11, ring: k.b, cap: up(k.b, 0.35), cupped: false);
  k.key(BodyUse.roll, const Offset(12, 146), w: 10, h: 7);
  k.key(BodyUse.cameras, const Offset(27.4, 146), w: 10, h: 7);
  k.key(BodyUse.turn, const Offset(72.6, 146), w: 10, h: 7);
  k.key(BodyUse.controls, const Offset(88, 146), w: 10, h: 7);
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(38, 166, 24, 4), k.b, sign: false);
}

void pocket4(Kit k) {
  k.plate(box(30, 2.6, 40, 8, 4), color: k.b, high: 0.6);
  k.block(box2(2.6, 8, 94.8, 167, 8, 24), deep: 2, bevel: 2.2);
  final s = k.fitted(18.4, w: 74, h: 98);
  k.plate(
    box2(6.6, 12.4, 86.8, 110, 5, 14),
    of: Stuff.gloss,
    color: down(k.a, 0.72),
    high: 0.3,
    bevel: 0.7,
    shine: false,
  );
  k.line(box(s.left - 0.6, s.top - 0.6, s.width + 1.2, s.height + 1.2, 1), 0.8, BodyColours.deep);
  k.place(s, round: 0.4);
  k.word('4 tones', const Offset(50, 119.6), 2.6, k.b);
  k.pad(
    const Offset(28, 148),
    20,
    [BodyUse.cameras, BodyUse.turn, BodyUse.controls, BodyUse.lens],
    cap: k.b,
    ring: down(k.b, 0.3),
  );
  // The two long keys.
  for (final (use, x) in [(BodyUse.roll, 63.0), (BodyUse.light, 82.0)]) {
    if (use == BodyUse.light) {
      k.rocker(use, Rect.fromLTWH(x - 5.4, 131, 10.8, 30), of: Stuff.gloss);
    } else {
      k.key(use, Offset(x, 146), w: 10.8, h: 30, round: 5.4, size: 5.6);
    }
  }
  k.grille(const Rect.fromLTWH(60, 166.6, 13, 3.6), 9, 3);
}

void pix(Kit k) {
  for (final x in [18.0, 82.0]) {
    k.plate(box(x - 15, 3.4, 30, 14, 6), of: Stuff.gloss, color: k.b, high: 0.4);
  }
  k.block(box(2.6, 9, 94.8, 166, 22), deep: 2.4, bevel: 2.4);
  final s = k.fitted(20.6, w: 73.5, h: 98);
  k.plate(box(7, 14, 86, 111, 9), of: Stuff.gloss, color: _black, high: 0.4, bevel: 0.7, shine: false);
  k.place(s, round: 0.4);
  k.lens(const Offset(50, 17), 2.2, [(1, Ring.metal, k.b)], glass: 0.7, high: 0.2);
  k.word('64 x 64', const Offset(76, 121.8), 2.4, k.b.at(0.8));
  k.shutter(const Offset(27, 148), 16.4, ring: down(k.a, 0.2), cap: k.b, cupped: false);
  // Four small keys.
  for (final (use, x, y) in [
    (BodyUse.cameras, 62.0, 138.0),
    (BodyUse.roll, 81.0, 135.0),
    (BodyUse.turn, 62.0, 155.0),
    (BodyUse.controls, 81.0, 154.0),
  ]) {
    k.key(use, Offset(x, y), w: 12.4, h: 12.4, round: 6.2, size: 5.4, color: k.b);
  }
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(37, 168, 17, 3.6), k.b, sign: false);
}
