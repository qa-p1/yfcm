import 'package:yf_kit/yf_kit.dart' show Ph, PhFill;

import '../kit.dart';

const _black = BodyColours.black, _chrome = BodyColours.chrome;

/// A phone lies on the shelf twice: behind it its back with the camera, in front its face.

void _screen(Kit k, Rect r, {double round = 1, bool lit = true}) {
  k.hole(box(r.left - 0.5, r.top - 0.5, r.width + 1, r.height + 1, round + 0.5), deep: 0.5);
  k.view(r, round: round, lit: lit);
}

/// Bars, clock and battery at the top of a small screen.
void _signs(Kit k, Rect r, {double size = 2.6}) {
  k.flat(Path()..addRect(Rect.fromLTWH(r.left, r.top, r.width, size * 1.5)), BodyColours.deep.at(0.35));
  final y = r.top + size * 0.75;
  k.word('10:24', Offset(r.center.dx, y), size, BodyColours.light, weight: 640);
  for (var i = 0; i < 4; i++) {
    k.flat(box(r.left + 1.2 + i * 0.8, y + size * 0.3 - 0.5 - i * 0.4, 0.5, 0.5 + i * 0.4), BodyColours.light);
  }
  k.icon(PhFill.batteryHigh, Offset(r.right - 2.6, y), size * 1.2, BodyColours.light);
}

void slide(Kit k) {
  k.ground(58, 83, 84);
  // The back, closed.
  k.block(box(12, 9, 40, 70, 10), deep: 1.6, bevel: 1.6);
  k.plate(box(17, 13.6, 30, 17, 8.4), of: Stuff.satin, color: _chrome, high: 0.6);
  k.lens(
    const Offset(25.6, 22),
    6.6,
    [(1, Ring.metal, k.b), (0.84, Ring.black, _black)],
    glass: 0.62,
    one: BodyColours.rose,
    two: BodyColours.blue,
    high: 0.7,
  );
  k.sweep(disc(const Offset(39.4, 22), 4), [
    BodyColours.light,
    BodyColours.steel,
    BodyColours.light,
    BodyColours.steel,
  ]);
  k.word('0.5 mega', const Offset(26, 35), 2.4, k.b);
  k.grille(const Rect.fromLTWH(24, 66, 12, 5), 7, 3);
  // The face, slid open: keys below, the screen on the part above.
  k.block(box(58, 24, 43, 60, 10), color: down(k.a, 0.1), deep: 1.4);
  k.plate(box(60.4, 54, 38.2, 27.6, 8), of: Stuff.gloss, color: k.b, high: 0.2, shine: false, bevel: 0.6);
  for (var y = 0; y < 4; y++) {
    for (var x = 0; x < 3; x++) {
      final at = Offset(67.6 + x * 11.9, 61.2 + y * 5.3);
      k.plate(
        oval(Rect.fromCenter(center: at, width: 10, height: 4.4)),
        of: Stuff.pearl,
        color: up(k.b, 0.5),
        high: 0.5,
        bevel: 0.5,
      );
      k.word(
        ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#'][y * 3 + x],
        at,
        2.9,
        k.inkOn(k.b),
        weight: 700,
      );
    }
  }
  k.plate(box(57, 5, 45, 53, 10), high: 2.6, bevel: 1.6, dark: 0.7);
  const s = Rect.fromLTWH(62.5, 11, 34, 26.6);
  _screen(k, s);
  _signs(k, s);
  k.slits(const Rect.fromLTWH(74, 7.2, 11, 1.4), 1);
  // The round pad between two soft keys.
  const at = Offset(79.5, 47.6);
  k.lens(
    at,
    7.4,
    [(1, Ring.metal, _chrome), (0.86, Ring.gloss, k.b), (0.48, Ring.metal, _chrome)],
    glass: 0.01,
    high: 0.8,
  );
  k.flat(disc(at, 2.9), up(k.b, 0.55));
  for (final (x, colour) in [(66.6, BodyColours.lampGreen), (92.4, BodyColours.lampRed)]) {
    k.plate(box(x - 3.6, 45.4, 7.2, 4.6, 2.3), of: Stuff.gloss, color: down(k.a, 0.2), high: 0.5, bevel: 0.5);
    k.stroke(Offset(x - 1.6, 47.7), Offset(x + 1.6, 47.7), 0.9, colour);
  }
}

void flip(Kit k) {
  k.ground(60, 84, 86);
  // Closed: the small screen outside, the lens above it.
  k.block(box2(10, 26, 41, 56, 13, 8), deep: 2, bevel: 1.8);
  k.barrel(const Rect.fromLTWH(13, 77.6, 35, 5.4), down(k.a, 0.2), cuts: 2);
  k.plate(box2(15, 30.6, 31, 33, 9.6, 5), of: Stuff.gloss, color: k.b, high: 0.7, bevel: 0.8);
  k.lens(
    const Offset(30.5, 38.6),
    5.4,
    [(1, Ring.metal, _chrome), (0.8, Ring.black, _black)],
    glass: 0.6,
    one: BodyColours.blue,
    two: BodyColours.green,
    high: 0.7,
  );
  k.display(
    const Rect.fromLTWH(19.6, 48, 21.8, 10.6),
    words: '10:24',
    size: 6.4,
    glass: mix(BodyColours.cyan, BodyColours.light, 0.55),
    frame: down(k.b, 0.5),
  );
  k.word('0.4 mega', const Offset(30.5, 70), 2.6, k.inkOn(k.a), cutIn: 0.7);
  // Open: the two halves, with the axle between them.
  k.block(box2(60, 43.6, 44, 40, 5, 12), deep: 0.8, bevel: 1.6);
  k.plate(box2(63.4, 50, 37.2, 30.6, 3, 9), color: up(k.a, 0.14), high: 0.2, bevel: 0.5);
  k.lens(const Offset(82, 55.4), 5, [(1, Ring.gloss, k.b), (0.5, Ring.metal, _chrome)], glass: 0.01, high: 0.5);
  k.flat(disc(const Offset(82, 55.4), 1.9), up(_chrome, 0.4));
  for (final x in [66.4, 88.0]) {
    k.plate(box(x, 53, 9.4, 4.4, 2), of: Stuff.gloss, color: k.b, high: 0.4, bevel: 0.4);
  }
  for (var y = 0; y < 4; y++) {
    for (var x = 0; x < 3; x++) {
      k.plate(
        box(66.4 + x * 10.8, 62.6 + y * 4.4, 9.6, 3.5, 1.4),
        of: Stuff.satin,
        color: up(k.a, 0.45),
        high: 0.4,
        bevel: 0.4,
        dark: 0.35,
      );
      k.word(
        ['1', '2', '3', '4', '5', '6', '7', '8', '9', '*', '0', '#'][y * 3 + x],
        Offset(71.2 + x * 10.8, 64.4 + y * 4.4),
        2.4,
        k.inkOn(k.a),
        weight: 700,
      );
    }
  }
  k.plate(box2(60, 4, 44, 40, 12, 4), high: 1, bevel: 1.6);
  k.plate(box2(63, 7, 38, 34.4, 9.4, 2.6), of: Stuff.gloss, color: down(k.b, 0.7), high: 0.2, bevel: 0.5);
  const s = Rect.fromLTWH(66.4, 12, 31.2, 26);
  _screen(k, s);
  _signs(k, s, size: 2.4);
  k.slits(const Rect.fromLTWH(77, 8.8, 10, 1.4), 1);
  k.barrel(const Rect.fromLTWH(62.4, 41.6, 9, 5.4), k.b);
  k.barrel(const Rect.fromLTWH(71.8, 41.6, 20.4, 5.4), k.a);
  k.barrel(const Rect.fromLTWH(92.6, 41.6, 9, 5.4), k.b);
}

void first(Kit k) {
  k.ground(60, 84, 84);
  // The back: bright metal above, black below.
  final back = box(13, 6, 41, 76, 8.6);
  k.block(back, of: Stuff.brushed, color: k.b, deep: 1.6, bevel: 1.4, upright: true);
  k.inside(back, () => k.fill(box(13, 13, 41, 17), k.stuff, k.a, bevel: 0.4));
  k.seamLine(13, 13, 54, 13);
  k.seamLine(13, 30, 54, 30);
  k.lens(
    const Offset(44, 21.5),
    5.6,
    [(1, Ring.metal, _chrome), (0.82, Ring.black, _black)],
    glass: 0.62,
    one: BodyColours.blue,
    two: BodyColours.violet,
    high: 0.5,
  );
  k.word('2.0 mega', const Offset(24, 21.6), 2.6, k.b);
  k.word('8 GB', const Offset(33.5, 74), 2.4, k.inkOn(k.b), cutIn: 0.6);
  // The face: one sheet of glass, one round button.
  k.block(box(60, 5, 45, 79, 9.4), of: Stuff.steel, color: _chrome, deep: 1.2, bevel: 0.8);
  k.fill(box(61.6, 6.6, 41.8, 75.8, 8), k.stuff, k.a, bevel: 0.6);
  k.slits(const Rect.fromLTWH(78, 10.4, 9, 1.4), 1);
  const s = Rect.fromLTWH(64, 15.4, 37, 53);
  _screen(k, s, round: 0.4);
  _signs(k, s, size: 2.2);
  const colours = [
    BodyColours.lampBlue,
    BodyColours.lampOrange,
    BodyColours.lampGreen,
    BodyColours.lampYellow,
    BodyColours.rose,
    BodyColours.cyan,
    BodyColours.violet,
    BodyColours.lampRed,
  ];
  for (var i = 0; i < 9; i++) {
    final at = Offset(71.4 + i % 3 * 11.1, 26.6 + i ~/ 3 * 11 + (i > 5 ? 11.4 : 0));
    k.plate(disc(at, 3.9), of: Stuff.gloss, color: colours[(i * 3 + 1) % 8], high: 0.4, bevel: 0.4, shine: false);
    k.icon(
      [
        PhFill.sun,
        PhFill.musicNote,
        PhFill.chat,
        PhFill.flower,
        PhFill.cloud,
        PhFill.star,
        PhFill.phone,
        PhFill.camera,
        PhFill.globe,
      ][i],
      at,
      4.6,
      BodyColours.light, //
    );
  }
  const at = Offset(82.5, 75.6);
  k.lens(at, 4.7, [(1, Ring.metal, _chrome), (0.84, Ring.gloss, k.a)], glass: 0.01, high: 0.3);
  k.ball(at, 3.7, up(k.a, 0.12), flat: true);
  k.flat(disc(at, 0.7), k.b);
}

void keys(Kit k) {
  k.ground(60, 84, 88);
  k.block(box(10, 7, 45, 74, 7), deep: 1.8, bevel: 1.5);
  k.plate(box(13, 36, 39, 42, 5), of: Stuff.leather, color: k.a, high: 0.3, bevel: 0.6);
  k.plate(box(17, 13, 31, 14, 7), of: Stuff.gloss, color: down(k.a, 0.3), high: 0.5, bevel: 0.6);
  k.lens(
    const Offset(24.4, 20),
    5.6,
    [(1, Ring.metal, k.b), (0.82, Ring.black, _black)],
    glass: 0.62,
    one: BodyColours.blue,
    two: BodyColours.amber,
    high: 0.6,
  );
  k.flash(const Rect.fromLTWH(34, 17.8, 9, 4.4), frame: k.b);
  // The face: half screen, half keyboard, and the ball between them.
  k.block(box(60, 5, 48, 79, 8), of: Stuff.satin, color: k.b, deep: 1.4, bevel: 1);
  k.fill(box(62, 7, 44, 75, 6.4), k.stuff, k.a, bevel: 0.8);
  const s = Rect.fromLTWH(64.4, 11.6, 39.2, 28.6);
  _screen(k, s);
  _signs(k, s, size: 2.4);
  k.slits(const Rect.fromLTWH(78, 8.6, 12, 1.4), 1);
  const at = Offset(84, 46.2);
  for (final (x, icon, colour) in [
    (67.4, PhFill.phone, BodyColours.lampGreen),
    (74.6, Ph.list, k.b),
    (93.4, Ph.arrowUUpLeft, k.b),
    (100.6, PhFill.phoneDisconnect, BodyColours.lampRed),
  ]) {
    k.plate(box(x - 3.2, 43.6, 6.4, 5.2, 1.4), color: up(k.a, 0.08), high: 0.4, bevel: 0.5);
    k.icon(icon, Offset(x, 46.2), 3, colour);
  }
  k.lens(at, 3.8, [(1, Ring.metal, _chrome), (0.84, Ring.cup, _black)], glass: 0.01, high: 0.5);
  k.rivet(at, 2.7, up(k.b, 0.6));
  k.glow(at, 5, BodyColours.light, strength: 0.4);
  const rows = ['QWERTYUIOP', 'ASDFGHJKL-', 'ZXCVBNM.,?'];
  for (var y = 0; y < 4; y++) {
    for (var x = 0; x < 10; x++) {
      if (y == 3 && x > 2 && x < 7 && x != 3) continue;
      final wide = y == 3 && x == 3;
      final bend = (x - 4.5).abs() * 0.14;
      final p = box2(63.8 + x * 4.06, 52.2 + y * 7 - bend, wide ? 15.6 : 3.4, 5.4, 1.2, 1.7);
      k.plate(p, of: Stuff.gloss, color: up(k.a, 0.1), high: 0.4, bevel: 0.45);
      final l = y < 3 && x < rows[y].length ? rows[y][x] : null;
      if (l != null) k.word(l, Offset(65.5 + x * 4.06, 54.8 + y * 7 - bend), 2.7, up(k.b, 0.6), weight: 660);
    }
  }
}

void selfie(Kit k) {
  k.ground(60, 84, 86);
  k.block(box(12, 5, 42, 78, 10), of: Stuff.steel, color: k.b, deep: 1.2, bevel: 0.8);
  k.fill(box(13.2, 6.2, 39.6, 75.6, 9), k.stuff, k.a, bevel: 0.8);
  k.plate(box(16, 9, 34, 13, 6.5), color: up(k.a, 0.3), high: 0.7, bevel: 0.7);
  k.lens(
    const Offset(22.6, 15.5),
    5.2,
    [(1, Ring.metal, k.b), (0.84, Ring.black, _black)],
    glass: 0.66,
    one: BodyColours.violet,
    two: BodyColours.blue,
    high: 0.6,
  );
  k.lens(
    const Offset(43.4, 15.5),
    5.2,
    [(1, Ring.metal, k.b), (0.84, Ring.black, _black)],
    glass: 0.66,
    one: BodyColours.blue,
    two: BodyColours.green,
    high: 0.6,
  );
  k.bowl(const Offset(33, 15.5), 2.4, tint: BodyColours.amber);
  k.line(k.heart(const Offset(33, 52), 4), 0.5, k.b);
  // The face lights itself: the edge of the screen is the lamp.
  k.glow(const Offset(83, 45), 44, up(k.b, 0.6), strength: 0.35);
  k.block(box(61, 4, 43, 80, 10.6), of: Stuff.steel, color: k.b, deep: 1, bevel: 0.7);
  k.fill(box(62, 5, 41, 78, 9.8), Stuff.gloss, _black, bevel: 0.3, shine: false);
  final lit = box(63.4, 6.4, 38.2, 75.2, 8.6);
  k.sweep(lit, [BodyColours.light, up(BodyColours.screenGlow, 0.7), up(k.b, 0.72)]);
  k.view(const Rect.fromLTWH(67, 13.6, 31, 54), round: 4);
  k.flat(disc(const Offset(82.5, 10), 1.5), BodyColours.deep);
  k.lamp(const Offset(82.5, 10), 0.7, BodyColours.lampBlue, on: false);
  k.icon(PhFill.smiley, const Offset(82.5, 35), 12, BodyColours.light.at(0.85));
  k.line(disc(const Offset(82.5, 74.6), 4), 0.7, down(k.b, 0.35));
  k.flat(disc(const Offset(82.5, 74.6), 3), down(k.b, 0.15));
}

void webcam(Kit k) {
  k.ground(60, 82, 58);
  // The cable goes away behind the clip.
  k.cord(flow([70, 62, 92, 62, 104, 72, 96, 81, 74, 81]), 2.2, down(k.a, 0.55));
  k.plate(box(66, 78, 9, 6, 1), of: Stuff.metal, color: _chrome, high: 0.6);
  k.block(box2(38, 73.6, 45, 8, 4, 2.4), color: down(k.a, 0.06), deep: 2, bevel: 1);
  k.plate(soft([49, 50, 71, 50, 75, 78, 45, 78], 4), high: 1.2, bevel: 1.4);
  k.ribs(const Rect.fromLTWH(51, 69, 18, 6), 7, k.b);
  k.barrel(const Rect.fromLTWH(46, 60.4, 28, 4.6), k.b, kind: Ring.ribs);
  // The ball itself.
  const at = Offset(60, 34);
  k.cast(disc(at, 28), high: 2.6);
  k.ball(at, 28.6, k.a);
  k.seam(oval(Rect.fromCenter(center: at, width: 57, height: 20)), w: 0.4, dark: 0.25, light: 0.3);
  k.lens(
    at,
    16.4,
    [
      (1, Ring.metal, k.b),
      (0.9, Ring.gloss, down(k.b, 0.5)),
      (0.8, Ring.cup, _black),
      (0.62, Ring.metal, _chrome),
      (0.57, Ring.black, _black),
    ],
    glass: 0.5,
    one: BodyColours.blue,
    two: BodyColours.violet,
    high: 1.4,
  );
  k.around('focus   near   far', at, 13.95, 1.5, up(k.b, 0.7));
  k.lamp(const Offset(60, 11), 1.3, BodyColours.lampGreen);
  k.grille(const Rect.fromLTWH(56, 55.4, 8, 1.6), 6, 2);
}

/// Four quiet tones of a small green screen, as blocks.
void _tones(Kit k, Rect r, List<Color> tones, int cols) {
  final n = cols, s = r.width / n, rows = (r.height / s).floor();
  for (var y = 0; y < rows; y++) {
    for (var x = 0; x < n; x++) {
      final u = x / n, v = y / rows;
      final hill = 0.62 + 0.12 * sin(u * 9) + 0.05 * sin(u * 23);
      final sun = Offset(u - 0.68, (v - 0.3) * rows / n).distance < 0.16;
      final near = v > hill + 0.16;
      final t = near
          ? 0
          : v > hill
          ? 1
          : sun
          ? 3
          : ((x + y).isEven || v < 0.18 ? 2 : (v > 0.4 ? 3 : 2));
      k.flat(Path()..addRect(Rect.fromLTWH(r.left + x * s, r.top + y * s, s * 1.03, s * 1.03)), tones[t]);
    }
  }
}

void pocket4(Kit k) {
  k.ground(60, 85, 52);
  // The camera sits on top and can be turned round.
  k.barrel(const Rect.fromLTWH(47, 15, 26, 4), k.b, kind: Ring.ribs);
  k.ball(const Offset(60, 10), 9, k.a);
  k.lens(
    const Offset(60, 10),
    5.6,
    [(1, Ring.metal, k.b), (0.8, Ring.black, _black)],
    glass: 0.6,
    one: BodyColours.green,
    two: BodyColours.amber,
    high: 0.6,
  );
  k.block(box2(37, 18.6, 46, 66, 4, 11), deep: 1.6, bevel: 1.8);
  k.plate(
    box2(40.4, 22, 39.2, 31, 2.4, 6),
    of: Stuff.gloss,
    color: down(k.a, 0.72),
    high: 0.3,
    bevel: 0.6,
    shine: false,
  );
  const s = Rect.fromLTWH(46.6, 25, 26.8, 24);
  _tones(k, s, [
    down(BodyColours.display, 0.8),
    down(BodyColours.display, 0.5),
    down(BodyColours.display, 0.18),
    up(BodyColours.display, 0.12),
  ], 30);
  k.edge(box(s.left, s.top, s.width, s.height), 0.8, sunk: true);
  k.word('4 tones', const Offset(60, 51.4), 1.8, k.b);
  // The round pad, and the two long keys.
  const at = Offset(50, 65);
  k.lens(at, 8.6, [(1, Ring.cup, down(k.a, 0.2)), (0.9, Ring.paint, k.b)], glass: 0.01, high: 0.3);
  k.ball(at, 7.4, k.b, flat: true);
  for (var i = 0; i < 4; i++) {
    final o = turn(at, 5, i * pi / 2);
    k.turned(o, i * pi / 2, () => k.flat(poly([-0.9, -1.2, 1.1, 0, -0.9, 1.2]), down(k.b, 0.6)));
  }
  for (final x in [66.4, 75.0]) {
    k.plate(box(x - 3, 58.6, 6, 13.4, 3), of: Stuff.gloss, color: k.b, high: 1, bevel: 0.7);
  }
  k.grille(const Rect.fromLTWH(56.4, 76.4, 7.2, 5), 6, 4);
  k.lamp(const Offset(44, 79), 0.8, BodyColours.lampRed);
}

void pix(Kit k) {
  k.ground(60, 75, 106);
  for (final x in [16.0, 104.0]) {
    k.plate(box(x - 11, 17.4, 22, 8, 3.6), of: Stuff.gloss, color: k.b, high: 0.4);
  }
  k.block(box(4, 20, 112, 55, 21), deep: 2.4, bevel: 2);
  k.plate(box(31, 24, 58, 47, 5), of: Stuff.gloss, color: _black, high: 0.4, bevel: 0.6, shine: false);
  const s = Rect.fromLTWH(35.6, 31.4, 48.8, 34.8);
  _tones(k, s, [
    down(k.a, 0.72),
    down(BodyColours.screenHill, 0.2),
    BodyColours.screenSky,
    up(BodyColours.lampYellow, 0.35),
  ], 64);
  k.edge(box(s.left, s.top, s.width, s.height), 0.8, sunk: true);
  k.sweep(poly([35.6, 31.4, 66, 31.4, 47, 66.2, 35.6, 66.2]), [BodyColours.light.at(0.24), BodyColours.light.at(0.02)]);
  // The eye above the screen.
  k.lens(
    const Offset(60, 27.6),
    2.9,
    [(1, Ring.metal, k.b), (0.8, Ring.black, _black)],
    glass: 0.68,
    one: BodyColours.blue,
    two: BodyColours.green,
    high: 0.4,
  );
  k.word('64 x 64', const Offset(74, 27.8), 2, k.b.at(0.8));
  const at = Offset(17.8, 44);
  k.lens(at, 9.8, [(1, Ring.cup, down(k.a, 0.15)), (0.9, Ring.paint, k.b)], glass: 0.01, high: 0.3);
  k.ball(at, 8.6, k.b, flat: true);
  final cross = Path.combine(
    PathOperation.union,
    box(at.dx - 1.9, at.dy - 6, 3.8, 12, 1),
    box(at.dx - 6, at.dy - 1.9, 12, 3.8, 1),
  );
  k.edge(cross, 0.6, sunk: true, dark: 0.3);
  // Four small keys on a slope, where the thumb runs along.
  for (var i = 0; i < 4; i++) {
    k.turned(
      Offset(97.2 + i * 3.6, 51.6 - i * 5.2),
      0.45,
      () => k.plate(box(-4, -1.7, 8, 3.4, 1.7), of: Stuff.gloss, color: k.b, high: 0.8, bevel: 0.5),
    );
  }
  k.grille(const Rect.fromLTWH(95, 60, 9, 4), 5, 3);
  k.grille(const Rect.fromLTWH(16, 60, 9, 4), 5, 3);
}
