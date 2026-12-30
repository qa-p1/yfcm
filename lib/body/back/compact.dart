import 'package:yf_kit/yf_kit.dart' show Ph, PhBold, PhFill;

import '../kit.dart';
import 'controls.dart';

const _black = BodyColours.black, _chrome = BodyColours.chrome;

/// The upper right key: the flash where there is one, else all cameras.
BodyUse _first(Kit k) => k.flashes ? BodyUse.flash : BodyUse.cameras;

/// The plain shell of a small camera, held upright.
Path _shell(Kit k, double r, {double bevel = 1.8, Stuff? of, Color? color, Color? top}) {
  final p = box(2.6, 5.6, 94.8, 169, r);
  k.block(p, of: of, color: color, top: top, deep: 2.4, bevel: bevel);
  return p;
}

void ruby(Kit k) {
  _shell(k, 13, of: Stuff.steel, color: _chrome);
  final face = box(4.8, 7.6, 90.4, 164.8, 11.4);
  k.seam(face, w: 0.5);
  k.fill(face, k.stuff, k.a, bevel: 1.6);
  final s = k.fitted(13.6);
  // Ribs run over the whole lower half, so that it does not slip at a party.
  k.inside(
    face,
    () => k.ribs(
      Rect.fromLTWH(3, s.bottom + 5, 94, 172 - s.bottom - 5),
      13,
      k.a,
      upright: false,
      of: Stuff.gloss,
      gap: 0.22,
      round: 1.4,
    ),
  );
  k.screen(s, band: _chrome);
  k.toggle(_first(k), const Rect.fromLTWH(8.4, 143, 15, 6.4), color: _chrome);
  k.key(BodyUse.roll, const Offset(16, 163), color: _chrome, w: 12);
  k.shutter(const Offset(50, 152), 15);
  k.dial(BodyUse.light, const Offset(84, 145), 9, color: _chrome);
  k.key(BodyUse.turn, const Offset(75.4, 165), color: _chrome, w: 10);
  k.key(BodyUse.controls, const Offset(89.6, 165), color: _chrome, w: 10);
  k.lamp(const Offset(33.4, 137), 1.2, BodyColours.lampOrange, on: false);
}

void frost(Kit k) {
  // The cover stands over the edge on one side.
  k.plate(box(70, 3.4, 28.6, 173, 6), color: down(k.a, 0.1), high: 1);
  final p = box(2.6, 5.6, 91.4, 169, 6);
  k.block(p, deep: 2.2, bevel: 1.4);
  k.screen(k.fitted(13.6, w: 82, h: 110, x: 48.3), round: 0.8, rim: 2.4, color: down(k.b, 0.75));
  k.pad(const Offset(48.3, 151.4), 20, [_first(k), BodyUse.turn, BodyUse.controls, BodyUse.roll], color: k.b);
  k.dial(BodyUse.light, const Offset(15, 152), 8.4, color: k.b);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(76.6, 139, 10, 26));
  k.ribs(const Rect.fromLTWH(95.2, 128, 2.6, 40), 12, k.a, upright: false);
}

void peach(Kit k) {
  _shell(k, 24, bevel: 3);
  k.seam(box(5.6, 8.6, 88.8, 163, 21.6), w: 0.35);
  k.screen(k.fitted(17.4, w: 78, h: 104), round: 4, rim: 2.8);
  // A dark dish, as around the lens in front.
  const at = Offset(50, 147);
  k.lens(at, 22.6, [(1, Ring.cup, k.a), (0.95, Ring.metal, BodyColours.copper)], glass: 0.01, high: 0.6);
  k.pad(
    at,
    20.6,
    [_first(k), BodyUse.turn, BodyUse.controls, BodyUse.roll],
    color: k.b,
    cap: up(BodyColours.copper, 0.3),
    ring: BodyColours.copper,
  );
  k.dial(BodyUse.light, const Offset(16.4, 141), 8.4, color: _chrome);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(78, 130, 10, 24), color: _chrome);
}

void lagoon(Kit k) {
  _shell(k, 12, bevel: 2);
  k.plate(box(72, 126, 24, 47, 9), of: Stuff.rubber, color: down(k.a, 0.62), high: 0.8);
  k.screen(k.fitted(13.6), band: k.b);
  // The long zoom has a scale of its own.
  k.shutter(const Offset(42, 148), 13, ring: k.b, cap: k.b);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(79, 136, 10, 27), color: k.b, of: Stuff.gloss);
  k.word('18x', const Offset(84, 168), 4, k.b, weight: 740);
  k.toggle(_first(k), const Rect.fromLTWH(8, 143, 14, 6), color: k.b);
  k.key(BodyUse.roll, const Offset(15, 164), color: k.b, w: 11);
  k.key(BodyUse.controls, const Offset(63, 140), color: k.b);
  k.key(BodyUse.turn, const Offset(63, 162), color: k.b);
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(34, 168.4, 16, 3.4), k.b, sign: false);
}

void pebble(Kit k) {
  // The round dial looks out at the side here too.
  _shell(k, 20, bevel: 2.6);
  k.screen(k.fitted(19, w: 72, h: 96), round: 2.4, color: down(k.b, 0.72));
  k.count(const Rect.fromLTWH(12, 124.6, 30, 9), rest: '1600  36', glass: BodyColours.display);
  k.dial(BodyUse.light, const Offset(83, 146), 13.6, edge: Ring.ribs, face: down(k.b, 0.5));
  k.shutter(const Offset(50, 156), 12, cap: k.b, ring: k.a);
  k.key(BodyUse.roll, const Offset(16, 146), w: 12, h: 8, round: 4);
  k.key(BodyUse.controls, const Offset(26, 164), w: 12, h: 8, round: 4);
  k.key(_first(k), const Offset(53, 129.6), w: 11, h: 7, round: 3.5);
  k.key(BodyUse.turn, const Offset(73, 167), w: 10, h: 7, round: 3.5);
}

void orchid(Kit k) {
  // The slab with the screen covers half of the keys below it.
  k.block(box(4.4, 30, 91.2, 145, 13), color: down(k.a, 0.2), deep: 1.4);
  k.plate(box(8, 122, 84, 49.4, 10), of: Stuff.gloss, color: k.b, high: 0.2, shine: false);
  k.plate(box(2.6, 4, 94.8, 125, 12), high: 3, bevel: 1.8, dark: 0.7);
  k.screen(k.fitted(11.4, w: 82, h: 110), round: 1.6, rim: 2.4);
  final keys = up(k.b, 0.45);
  for (final (use, x, y) in [
    (_first(k), 19.0, 140.0),
    (BodyUse.roll, 19.0, 160.0),
    (BodyUse.turn, 81.0, 140.0),
    (BodyUse.controls, 81.0, 160.0),
  ]) {
    k.key(use, Offset(x, y), w: 17, h: 11, round: 5.4, color: keys, of: Stuff.pearl, size: 5.6);
  }
  k.shutter(const Offset(50, 148.6), 14, ring: up(k.b, 0.3), cap: up(k.b, 0.55), cupped: false);
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(42, 168.4, 16, 3.4), k.b, sign: false);
}

void lilac(Kit k) {
  _shell(k, 22, bevel: 3);
  k.line(box(5.8, 8.8, 88.4, 162.6, 19), 0.5, k.b.at(0.7));
  k.screen(k.fitted(17, w: 78, h: 104), round: 5, band: k.b);
  // The heart is the menu.
  k.shutter(const Offset(50, 147), 14, ring: k.b, cap: up(k.a, 0.35), cupped: false);
  const h = Offset(80, 142);
  k.key(
    BodyUse.controls,
    h,
    w: 17,
    h: 15,
    shape: k.heart(h, 9),
    of: Stuff.pearl,
    color: BodyColours.rose,
    size: 5,
    high: 1.6,
  );
  k.key(BodyUse.roll, const Offset(19.4, 137), w: 13, h: 8, round: 4, of: Stuff.pearl);
  k.key(BodyUse.turn, const Offset(24, 155), w: 13, h: 8, round: 4, of: Stuff.pearl);
  k.key(_first(k), const Offset(72, 162), w: 12, h: 8, round: 4, of: Stuff.pearl);
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(41, 167, 18, 3.6), k.b, sign: false);
}

void skyline(Kit k) {
  _shell(k, 4, bevel: 1);
  // Glass from edge to edge, the metal begins below it.
  final glass = box(2.6, 5.6, 94.8, 123.4, 3.4);
  k.fill(glass, Stuff.gloss, k.b, bevel: 0.6, shine: false);
  k.seamLine(2.6, 129, 97.4, 129);
  k.place(k.fitted(11.2), round: 0.6);
  k.bar(const Rect.fromLTWH(36, 142.4, 28, 19), cap: _chrome, of: Stuff.brushed, round: 2.6);
  for (final (use, x, y) in [
    (_first(k), 12.0, 141.0),
    (BodyUse.roll, 26.4, 141.0),
    (BodyUse.turn, 73.6, 141.0),
    (BodyUse.controls, 88.0, 141.0),
  ]) {
    k.key(use, Offset(x, y), w: 10, h: 7, round: 1.4);
  }
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(13, 160, 17, 4), k.b);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(68, 158, 25, 8), upright: false);
  for (var i = 0; i < 3; i++) {
    k.seamLine(3.2, 168.6 + i * 1.5, 54.0 - i * 9, 168.6 + i * 1.5, w: 0.3);
  }
  k.lamp(const Offset(50, 135.4), 0.9, BodyColours.lampBlue);
}

void fern(Kit k) {
  _shell(k, 9);
  k.screen(k.fitted(13.6), color: down(k.b, 0.72));
  // The green front reaches round the corner, its bar is the switch for the lens.
  final side = cut(box(2.6, 128, 94.8, 46.6, 9), disc(const Offset(50, 118), 26));
  k.plate(side, color: k.b, high: 1, bevel: 1.4);
  k.shutter(const Offset(50, 156), 13.4);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(10, 140, 8, 28), color: _chrome, of: Stuff.steel);
  k.key(BodyUse.roll, const Offset(27.6, 141), color: k.a);
  k.key(BodyUse.controls, const Offset(27.6, 166), color: k.a);
  k.key(_first(k), const Offset(72.4, 141), color: k.a);
  k.key(BodyUse.turn, const Offset(72.4, 166), color: k.a);
  k.dial(BodyUse.light, const Offset(87, 153), 7.6, color: k.a);
}

void brick(Kit k) {
  _shell(k, 7, bevel: 2);
  // Two batteries make the right side thick.
  k.plate(box(66, 5.6, 32.4, 170, 9), high: 1.6, bevel: 2.4);
  k.screen(k.fitted(26.6, w: 78, h: 100, x: 46.4), rim: 2.4, color: k.b);
  k.eyeHole(const Rect.fromLTWH(34, 9.6, 21, 9), k.b);
  k.dial(BodyUse.light, const Offset(83, 15), 8.6, marks: const ['M', 'A', 'P', 'S', 'N'], sign: PhFill.sun);
  k.plate(box(71, 134, 22, 37, 7), of: Stuff.rubber, color: k.b, high: 0.6);
  k.shutter(const Offset(47, 153), 13.6);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(76.8, 139, 10.4, 26), color: _chrome);
  k.toggle(_first(k), const Rect.fromLTWH(8, 141, 15, 6.4));
  k.key(BodyUse.roll, const Offset(12.4, 164), w: 11, h: 8);
  k.key(BodyUse.controls, const Offset(27, 166), w: 10, h: 8);
  k.key(BodyUse.turn, const Offset(16, 14.6), w: 13, h: 8);
}

void mint(Kit k) {
  // The turning half ends the body on top, with its joint.
  k.block(box(2.6, 34, 94.8, 141, 9), deep: 0.1, bevel: 1.8);
  k.turned(const Offset(50, 17), -0.02, () => k.block(box(-45, -13, 90, 25, 11), deep: 2, bevel: 2.4));
  k.barrel(const Rect.fromLTWH(8, 28.6, 84, 6), k.b, kind: Ring.ribs, cuts: 3);
  k.lens(
    const Offset(25, 17),
    9,
    [(1, Ring.metal, _chrome), (0.86, Ring.cup, _black)],
    glass: 0.6,
    one: BodyColours.green,
    two: BodyColours.rose,
    high: 0.8,
  );
  k.toggle(_first(k), const Rect.fromLTWH(71, 15.4, 15, 6.4));
  k.word('turns 210', const Offset(52, 17), 3.4, k.inkOn(k.a), cutIn: 0.6);
  k.screen(k.fitted(41, w: 72, h: 92, x: 44), color: k.b, rim: 2.6);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(85.4, 46, 8, 28));
  k.dial(BodyUse.light, const Offset(89, 92), 7);
  k.key(BodyUse.controls, const Offset(89, 118), w: 8, h: 12, round: 4);
  k.shutter(const Offset(50, 156), 14, cap: k.b, ring: k.a);
  k.key(BodyUse.roll, const Offset(21, 156), w: 16, h: 9, round: 4.5);
  k.key(BodyUse.turn, const Offset(79, 156), w: 16, h: 9, round: 4.5);
}

void tide(Kit k) {
  _shell(k, 15, bevel: 2.8);
  final plate = box(7, 10, 86, 160, 11);
  k.plate(plate, of: Stuff.satin, color: down(k.a, 0.28), high: 0.7, bevel: 1);
  k.screen(k.fitted(17.6, w: 76, h: 102), round: 3, band: k.b);
  // Large keys for wet fingers.
  k.shutter(const Offset(50, 148.4), 14, ring: k.b, cap: k.b, cupped: false);
  for (final (use, x, y) in [
    (_first(k), 22.0, 139.0),
    (BodyUse.roll, 22.0, 159.6),
    (BodyUse.turn, 78.0, 139.0),
    (BodyUse.controls, 78.0, 159.6),
  ]) {
    k.key(use, Offset(x, y), w: 17, h: 13, round: 5, of: Stuff.rubber, size: 6.4);
  }
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(41, 168.4, 18, 3.6), k.b, sign: false);
  for (final (x, y) in [(9.4, 13.0), (90.6, 13.0), (9.4, 167.6), (90.6, 167.6)]) {
    k.screw(Offset(x, y), 3, color: k.b, angle: x * y, cross: true);
  }
}

void barrel(Kit k) {
  _shell(k, 11, bevel: 2);
  k.eyeHole(const Rect.fromLTWH(36, 8.6, 28, 9.4), k.b, soft: true);
  k.screen(k.fitted(26, w: 76, h: 100, x: 44), rim: 2.8, color: k.b);
  k.plate(box(4.6, 131.4, 90.8, 41, 9), of: Stuff.leather, color: k.b, high: 0.4);
  // The ring of the great tube is turned here.
  k.thumbWheel(BodyUse.lens, const Rect.fromLTWH(88.4, 40, 6.6, 60), up(k.b, 0.2), upright: true);
  k.dial(BodyUse.light, const Offset(82, 149.6), 10.6, color: k.a);
  k.shutter(const Offset(49, 150), 13.4, ring: k.a);
  k.toggle(_first(k), const Rect.fromLTWH(9, 143, 15, 6.4), color: k.a, ink: k.a);
  k.key(BodyUse.roll, const Offset(16, 163), w: 13, color: k.a);
  k.key(BodyUse.turn, const Offset(66.6, 169), w: 9, color: k.a);
  k.key(BodyUse.controls, const Offset(31, 168), w: 9, color: k.a);
}

void honey(Kit k) {
  final p = _shell(k, 28, color: k.b, top: k.a, bevel: 3);
  final run = Path()
    ..moveTo(0, 0)
    ..lineTo(100, 0)
    ..lineTo(100, 132)
    ..cubicTo(97, 146, 90, 148, 88, 137)
    ..cubicTo(86, 126, 80, 126, 78, 134)
    ..cubicTo(77, 141, 70, 141, 69, 133)
    ..cubicTo(66, 124, 36, 124, 33, 133)
    ..cubicTo(31, 151, 21, 152, 20, 138)
    ..cubicTo(19, 129, 12, 129, 10.6, 137)
    ..cubicTo(9, 144, 2, 142, 0, 134)
    ..close();
  final shell = both(p, run);
  k.inside(p, () => k.cast(shell, high: 1.6, dark: 0.35));
  k.fill(shell, k.stuff, k.a, bevel: 2.4);
  k.screen(k.fitted(18, w: 77, h: 102), round: 6, band: k.b);
  k.pad(
    const Offset(50, 150),
    20,
    [_first(k), BodyUse.turn, BodyUse.controls, BodyUse.roll],
    color: mix(k.b, k.a, 0.2),
    cap: k.a,
    ring: k.b,
  );
  k.dial(BodyUse.light, const Offset(19.4, 155), 7.6, color: up(k.a, 0.1));
  k.rocker(BodyUse.lens, const Rect.fromLTWH(75, 144, 9, 22), color: up(k.a, 0.1), of: Stuff.gloss);
}

void alley(Kit k) {
  _shell(k, 5, bevel: 1.2);
  k.screen(k.fitted(12), rim: 2.2, round: 0.8, color: down(k.a, 0.3));
  // Nothing shines, everything is found by touch.
  k.plate(box(4.4, 129, 91.2, 43.6, 4), of: Stuff.rubber, color: up(k.a, 0.05), high: 0.3);
  k.shutter(const Offset(74, 151), 14, ring: k.b, cap: up(k.a, 0.1));
  k.line(disc(const Offset(74, 151), 14.8), 0.6, BodyColours.lampOrange);
  k.dial(BodyUse.light, const Offset(18, 143), 9, color: up(k.a, 0.12), marks: const ['-1', '-.5', '0', '.5', '1']);
  k.key(BodyUse.roll, const Offset(41, 139), color: up(k.a, 0.1), of: Stuff.matte, w: 12);
  k.key(BodyUse.controls, const Offset(41, 153), color: up(k.a, 0.1), of: Stuff.matte, w: 12);
  k.key(BodyUse.turn, const Offset(41, 167), color: up(k.a, 0.1), of: Stuff.matte, w: 12);
  k.toggle(_first(k), const Rect.fromLTWH(10.6, 163.4, 15, 6), color: k.b);
}

void sherbet(Kit k) {
  final p = _shell(k, 13);
  final wave = Path()
    ..moveTo(0, 141)
    ..cubicTo(22, 126, 30, 150, 54, 140)
    ..cubicTo(74, 131, 80, 126, 100, 131)
    ..lineTo(100, 178)
    ..lineTo(0, 178)
    ..close();
  k.fill(both(p, wave), k.stuff, k.b, bevel: 1.6);
  k.inside(p, () {
    k.line(wave, 1.1, down(_chrome, 0.4));
    k.line(wave.shift(const Offset(-0.1, -0.2)), 0.55, up(_chrome, 0.8));
  });
  k.screen(k.fitted(13.6, w: 80, h: 106), round: 3, rim: 2.4, band: up(k.a, 0.5));
  // Keys like sweets, one in each colour of the box.
  k.shutter(const Offset(50, 150.4), 11.6, ring: up(k.b, 0.4), cap: k.a, cupped: false);
  for (final (i, (use, x, y)) in [
    (_first(k), 15.0, 139.0),
    (BodyUse.roll, 22.0, 160.0),
    (BodyUse.turn, 78.0, 160.0),
    (BodyUse.controls, 85.0, 141.0),
  ].indexed) {
    k.key(
      use,
      Offset(x, y),
      w: 11.6,
      h: 11.6,
      round: 5.8,
      of: Stuff.gloss,
      color: [BodyColours.lampYellow, k.a, BodyColours.rose, BodyColours.cyan][i].soften(),
      size: 5.6,
    );
  }
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(41, 168, 18, 3.4), k.a, sign: false);
}

void sparkle(Kit k) {
  final p = _shell(k, 17, bevel: 2.4);
  k.inside(p, () {
    for (var i = 0; i < 420; i++) {
      final at = Offset(k.wild(3, 97), k.wild(6, 175)), r = k.wild(0.25, 0.8);
      if (!k.sees(r, 1)) continue;
      k.flat(
        k.star(at, r, n: 3, waist: 0.6, angle: k.wild(0, 3)),
        mix(BodyColours.pearls[i % 5], i.isEven ? BodyColours.light : k.b, k.wild(0, 0.7)).at(k.wild(0.4, 0.95)),
      );
    }
  });
  k.screen(k.fitted(15.6, w: 79, h: 105), round: 3.4, band: k.b);
  for (final (x, y, r) in [(12.0, 131.0, 3.4), (88.0, 169.0, 2.6), (92.4, 12.0, 2.2), (30.0, 170.0, 2.0)]) {
    k.glow(Offset(x, y), r * 1.6, BodyColours.light, strength: 0.7);
    k.flat(k.star(Offset(x, y), r, waist: 0.12), BodyColours.light);
  }
  // The shutter is a star with five points.
  k.shutter(const Offset(50, 148.6), 14.2, ring: k.b, cap: up(k.b, 0.4), cupped: false);
  for (final (use, x, y) in [
    (_first(k), 17.0, 144.0),
    (BodyUse.roll, 24.0, 162.0),
    (BodyUse.turn, 76.0, 162.0),
    (BodyUse.controls, 83.0, 144.0),
  ]) {
    final at = Offset(x, y);
    k.key(use, at, w: 13, h: 13, shape: k.star(at, 8.6, n: 5, waist: 0.62), of: Stuff.pearl, size: 5);
  }
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(41, 168.6, 18, 3.2), k.b, sign: false);
}

void clip(Kit k) {
  _shell(k, 11, bevel: 2);
  k.screen(k.fitted(13.6), band: k.b);
  // The strip of film below the screen says what it does best.
  k.sweep(box(4, 130.6, 92, 5, 0), [up(_black, 0.2), _black]);
  for (var i = 0; i < 16; i++) {
    k.flat(box(6.4 + i * 5.7, 132, 3, 2.2, 0.5), up(k.a, 0.6));
  }
  k.shutter(const Offset(50, 155.6), 13.6, ring: k.b, cap: BodyColours.lampRed, cupped: false);
  k.dial(BodyUse.light, const Offset(83, 149), 9.4, sign: PhFill.filmStrip);
  k.key(BodyUse.cameras, const Offset(15, 144), w: 12, h: 8, sign: Ph.filmStrip, size: 6);
  k.key(BodyUse.roll, const Offset(15, 164), w: 12, h: 8);
  k.key(BodyUse.controls, const Offset(30.6, 166), w: 9, h: 8);
  k.key(BodyUse.turn, const Offset(73.4, 167), w: 10, h: 7, sign: PhBold.arrowsClockwise);
  k.grille(const Rect.fromLTWH(86.6, 164, 6, 6), 5, 5, round: true);
}

void wiggle(Kit k) {
  _shell(k, 12, bevel: 2);
  final s = k.fitted(15.6, w: 82, h: 108);
  k.screen(s, band: k.b, rim: 2.6);
  // Four small lights: one for each eye.
  k.plate(box(24, 129.4, 52, 6.4, 3.2), of: Stuff.gloss, color: down(k.a, 0.4), high: 0.4, bevel: 0.5);
  for (var i = 0; i < 4; i++) {
    k.lamp(Offset(32 + i * 12, 132.6), 1.5, k.b);
  }
  // The dial is as wide as the camera: turn it, and the picture swings from eye to eye.
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(8, 141, 18, 5), k.b, sign: false);
  k.shutter(const Offset(50, 154.6), 14, ring: k.b, cap: BodyColours.lampRed, cupped: false);
  k.key(BodyUse.roll, const Offset(17, 163), w: 13, h: 9, round: 2.4);
  k.toggle(_first(k), const Rect.fromLTWH(75, 143, 16, 6.4));
  k.key(BodyUse.turn, const Offset(75, 164), w: 10, h: 9, round: 2.4);
  k.key(BodyUse.controls, const Offset(89.6, 164), w: 10, h: 9, round: 2.4);
}
