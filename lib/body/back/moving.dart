import 'package:yf_kit/yf_kit.dart' show PhBold, PhFill;

import '../kit.dart';
import 'controls.dart';

const _black = BodyColours.black, _chrome = BodyColours.chrome;

void swing(Kit k) {
  k.block(box(3, 4.6, 94, 170, 9), deep: 2, bevel: 2);
  k.plate(box(7, 9, 22, 122, 3), of: Stuff.leather, color: k.b, high: 0.2);
  k.plate(box(71, 9, 22, 122, 3), of: Stuff.leather, color: k.b, high: 0.2);
  final s = k.fitted(14, w: 50, h: 126);
  // The window is bent like the film behind it: a drum with its shine left and right.
  final o = box(s.left - 4.6, s.top - 5, s.width + 9.2, s.height + 10, 4);
  k.cast(o, high: 1.6);
  k.sweep(
    o,
    [down(k.a, 0.75), up(k.a, 0.5), down(k.a, 0.4), down(k.a, 0.4), up(k.a, 0.3), down(k.a, 0.8)],
    stops: const [0, 0.04, 0.09, 0.91, 0.95, 1],
    from: Alignment.centerLeft,
    to: Alignment.centerRight,
  );
  k.edge(o, 0.8);
  k.line(box(s.left - 0.5, s.top - 0.5, s.width + 1, s.height + 1, 1), 0.9, BodyColours.deep);
  k.place(s, round: 0.8, lit: true);
  // Degrees along the way that the lens goes.
  for (var i = 0; i <= 28; i++) {
    final y = 78 + (i - 14) * 1.7, long = i % 7 == 0;
    k.stroke(Offset(8.6, y), Offset(long ? 13.4 : 11.4, y), 0.4, up(k.a, 0.5));
    if (long) k.word('${(i - 14).abs() * 5}', Offset(17.4, y), 3.2, up(k.a, 0.5), weight: 640);
  }
  k.dial(BodyUse.light, const Offset(15.6, 32), 8.4, color: k.a, marks: const ['slow', '1', 'fast'], swing: 1.1);
  k.key(BodyUse.roll, const Offset(15.4, 118), w: 11, h: 9, round: 2, color: k.a, of: Stuff.satin);
  k.lever(BodyUse.lens, const Offset(84.4, 26), 13, pi / 2, color: k.a, tip: BodyColours.lampRed, pull: 0.5);
  k.key(BodyUse.cameras, const Offset(84.6, 74), w: 11, h: 9, round: 2, color: k.a, of: Stuff.satin);
  k.key(BodyUse.turn, const Offset(84.6, 96), w: 11, h: 9, round: 2, color: k.a, of: Stuff.satin);
  k.key(BodyUse.controls, const Offset(84.6, 118), w: 11, h: 9, round: 2, color: k.a, of: Stuff.satin);
  k.shutter(const Offset(50, 159), 11.6, ring: k.a, cap: BodyColours.lampRed, cupped: false);
}

/// The key that starts and stops: a red one with a ring that shows it.
void _record(Kit k, Offset at, double r, {Color? ring}) =>
    k.shutter(at, r, ring: ring ?? _chrome, cap: BodyColours.lampRed, cupped: false);

void reel8(Kit k) {
  // The long finder is the whole back: one looks through a tube with a thick rubber end. Below hangs the grip.
  k.block(box2(4, 5.6, 92, 169, 11, 16), deep: 2.2, bevel: 2.2);
  k.plate(soft([33, 122, 67, 122, 73, 173, 27, 173], 7), of: Stuff.rubber, color: k.b, high: 1.4, bevel: 2);
  k.plate(box(8, 9.6, 84, 118, 8), of: Stuff.leather, color: k.b, high: 0.2, bevel: 0.6);
  k.eyepiece(k.fitted(15, w: 72, h: 96), rim: 4.4, round: 5, metal: k.a);
  k.count(const Rect.fromLTWH(40, 119.4, 20, 5.4), rest: '15 m');
  _record(k, const Offset(50, 144), 12.4, ring: k.a);
  k.ribs(const Rect.fromLTWH(42, 160, 16, 12), 5, _black, upright: false);
  k.dial(BodyUse.light, const Offset(15.6, 140), 9.4, color: k.a);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(79.6, 132, 10, 26), color: k.a);
  k.key(BodyUse.roll, const Offset(15, 162), w: 11, h: 8, color: k.a, of: Stuff.satin);
  k.key(BodyUse.cameras, const Offset(33.4, 164.6), w: 9, h: 8, color: k.a, of: Stuff.satin);
  k.key(BodyUse.turn, const Offset(66.6, 164.6), w: 9, h: 8, color: k.a, of: Stuff.satin);
  k.key(BodyUse.controls, const Offset(84, 167), w: 11, h: 7.4, color: k.a, of: Stuff.satin);
}

/// One half of a magazine, seen from behind.
void _spool(Kit k, Offset at, double r, Color color, Color hub, {double angle = 0.2}) {
  k.lens(
    at,
    r,
    [(1, Ring.metal, color), (0.92, Ring.cup, color), (0.86, Ring.paint, up(color, 0.06))],
    glass: 0.01,
    high: 1.2,
  );
  for (var i = 0; i < 5; i++) {
    final a = i * 2 * pi / 5 + angle;
    k.stroke(turn(at, r * 0.3, a), turn(at, r * 0.76, a), r * 0.12, down(color, 0.55));
    k.stroke(
      turn(at, r * 0.3, a) - const Offset(0.3, 0.3),
      turn(at, r * 0.76, a) - const Offset(0.3, 0.3),
      0.4,
      hub.at(0.6),
    );
  }
  k.lens(at, r * 0.25, [(1, Ring.knurl, hub), (0.76, Ring.metal, hub)], glass: 0.01, high: 0.6);
}

void cine16(Kit k) {
  // The two halves of the magazine look over the top.
  for (final x in [30.0, 70.0]) {
    _spool(k, Offset(x, 22), 19, k.a, k.b, angle: x / 40);
  }
  k.block(box(4, 25, 92, 150, 6), deep: 1.6, bevel: 1.8);
  k.eyepiece(k.fitted(33, w: 70.5, h: 94), rim: 4, round: 1.6, metal: k.b);
  k.plate(box(7.6, 135.4, 84.8, 35.6, 3), of: Stuff.leather, color: k.a, high: 0.2, bevel: 0.6);
  _record(k, const Offset(50, 153), 13, ring: k.b);
  k.dial(BodyUse.light, const Offset(82.4, 148.6), 9, marks: const ['8', '16', '24', '32', '48'], swing: 0.75);
  k.lever(BodyUse.lens, const Offset(26, 143), 13, pi, pull: 0.7);
  k.key(BodyUse.roll, const Offset(14.4, 163), w: 11, h: 7.4, round: 1.6);
  k.key(BodyUse.cameras, const Offset(29.4, 163), w: 10, h: 7.4, round: 1.6);
  k.key(BodyUse.turn, const Offset(69.6, 165), w: 9, h: 7.4, round: 1.6);
  k.key(BodyUse.controls, const Offset(85, 166.4), w: 11, h: 7, round: 1.6);
}

void tape89(Kit k) {
  k.plate(cut(box(20, 2.6, 60, 18, 7), box(26, 7.6, 48, 20, 4)), high: 0.6, bevel: 1);
  k.block(box(3, 13, 94, 162, 7), deep: 2.2, bevel: 2);
  k.screen(k.fitted(19.4, w: 69, h: 92, x: 44), rim: 3, round: 3);
  // The meters for the sound climb beside the picture.
  k.plate(box(84.6, 18, 9, 60, 1.6), of: Stuff.gloss, color: _black, high: 0.3, bevel: 0.4, shine: false);
  for (var i = 0; i < 16; i++) {
    for (final (j, x) in [86.4, 90.0].indexed) {
      final on = i > (j == 0 ? 14 : 13);
      k.flat(
        box(x, 21 + i * 3.4, 2.4, 2.2, 0.4),
        (i < 3
                ? BodyColours.lampRed
                : i < 6
                ? BodyColours.lampYellow
                : BodyColours.lampGreen)
            .at(on ? 1 : 0.22),
      );
    }
  }
  k.rocker(BodyUse.lens, const Rect.fromLTWH(84, 86, 9.6, 26), color: k.b);
  // The big door for the tape: it opens where the photos and films are.
  k.plate(box(6.6, 119, 86.8, 24, 3), color: up(k.a, 0.1), high: 1.2, bevel: 1.2);
  k.hole(box(18, 122.6, 64, 16.6, 1.6), color: _black, deep: 0.8);
  k.inside(box(18, 122.6, 64, 16.6, 1.6), () {
    k.fill(box(20, 124, 60, 18, 1), Stuff.plastic, up(_black, 0.12), bevel: 0.6);
    k.fill(box(27, 125.4, 46, 10, 1), Stuff.card, k.b, bevel: 0.2);
    for (final x in [38.0, 62.0]) {
      k.lens(
        Offset(x, 132),
        3.4,
        [(1, Ring.metal, BodyColours.bone), (0.7, Ring.black, _black)],
        glass: 0.01,
        high: 0.3,
      );
      k.gear(Offset(x, 132), 1.8, BodyColours.bone, 6);
    }
    k.sweep(poly([18, 122, 56, 122, 42, 140, 18, 140]), [BodyColours.light.at(0.24), BodyColours.light.at(0.02)]);
  });
  _record(k, const Offset(50, 159), 12.4);
  k.key(BodyUse.roll, const Offset(14, 154), w: 12, h: 8, round: 1.4);
  k.key(BodyUse.cameras, const Offset(29.6, 154), w: 11, h: 8, round: 1.4);
  k.key(BodyUse.turn, const Offset(70.4, 154), w: 11, h: 8, round: 1.4);
  k.key(BodyUse.controls, const Offset(86, 154), w: 12, h: 8, round: 1.4);
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(12, 166, 20, 4.4), k.b, sign: false);
  k.word('stereo  8 hours', const Offset(80, 168), 3, k.b);
}

void palm96(Kit k) {
  // The strap goes over the back of the hand on the left.
  k.plate(box(1.4, 30, 14, 118, 7), of: Stuff.leather, color: _black, high: 1, bevel: 2);
  k.stitches(flow([4, 38, 4, 90, 4, 140]), up(_black, 0.5));
  k.block(box(8, 5.6, 89, 169, 15), deep: 2.2, bevel: 2.4);
  k.screen(k.fitted(14, w: 78, h: 104, x: 53), rim: 2.6, round: 2, band: k.b);
  k.barrel(const Rect.fromLTWH(9, 24, 3.4, 86), down(k.a, 0.2), cuts: 3);
  // Keys as on a small tape deck.
  _record(k, const Offset(53, 149), 13.6);
  k.bowlLamp(const Offset(23, 141), BodyUse.flash);
  k.key(BodyUse.roll, const Offset(23, 160), w: 13, h: 8, round: 4);
  k.dial(BodyUse.light, const Offset(82.6, 139.4), 8.6);
  k.key(BodyUse.turn, const Offset(75.6, 160), w: 11, h: 8, round: 4);
  k.key(BodyUse.controls, const Offset(89.6, 158), w: 9, h: 8, round: 4);
  k.word('96', const Offset(40, 170), 3.4, k.b, weight: 700);
}

void dv05(Kit k) {
  k.block(box(3, 5.6, 94, 169, 18), deep: 2.2, bevel: 2.4);
  k.inside(k.shell!, () => k.fill(box(3, 126, 94, 50), k.stuff, k.b, bevel: 1));
  // The screen is a door of its own, its axle runs along the upper edge.
  k.barrel(const Rect.fromLTWH(14, 7.4, 72, 5), k.b, cuts: 4);
  k.plate(box(6, 12, 88, 113, 6), color: up(k.a, 0.08), high: 1.6, bevel: 1.6);
  k.screen(k.fitted(16, w: 78, h: 104), rim: 2, round: 1.2);
  _record(k, const Offset(50, 151), 13.6, ring: k.a);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(10, 137, 10, 26), color: k.a);
  k.key(BodyUse.flash, const Offset(29.6, 137.4), w: 10, h: 8, color: k.a, of: Stuff.satin, sign: PhFill.lightbulb);
  k.key(BodyUse.roll, const Offset(29.6, 164.6), w: 10, h: 8, color: k.a, of: Stuff.satin);
  k.dial(BodyUse.light, const Offset(82, 143), 9, color: k.a);
  k.key(BodyUse.turn, const Offset(70.4, 165), w: 10, h: 8, color: k.a, of: Stuff.satin);
  k.key(BodyUse.controls, const Offset(85, 162), w: 10, h: 8, color: k.a, of: Stuff.satin);
}

void owl(Kit k) {
  // The ears stand up above the green screen.
  k.block(
    Path.combine(
      PathOperation.union,
      box(3, 14, 94, 160.6, 18),
      soft([3, 46, 7, 3.6, 30, 15, 70, 15, 93, 3.6, 97, 46], 5),
    ),
    deep: 2,
    bevel: 2.4,
  );
  final s = k.fitted(22, w: 75, h: 100);
  k.line(box(s.left - 3, s.top - 3, s.width + 6, s.height + 6, 5), 3, k.b.at(0.25), blur: 1.6);
  k.screen(s, rim: 3, round: 3, color: down(k.a, 0.6));
  k.ticks(s, k.b, long: 7);
  // Two small lamps are its eyes, also from behind.
  for (final x in [18.0, 82.0]) {
    k.lamp(Offset(x, 17), 1.6, BodyColours.lampRed);
  }
  _record(k, const Offset(50, 151), 14, ring: down(k.a, 0.2));
  k.dial(BodyUse.light, const Offset(82, 143.6), 9.4, color: up(k.a, 0.14), point: k.b);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(11, 134, 10, 25), color: up(k.a, 0.14), of: Stuff.rubber);
  k.key(BodyUse.roll, const Offset(28, 166.4), w: 11, h: 7.4, color: up(k.a, 0.14), of: Stuff.rubber, ink: k.b);
  k.key(
    BodyUse.cameras,
    const Offset(29.6, 136.6),
    w: 10,
    h: 8,
    color: up(k.a, 0.14),
    of: Stuff.rubber,
    ink: k.b,
    sign: PhBold.moon,
  );
  k.key(BodyUse.turn, const Offset(70.6, 166), w: 10, h: 7.4, color: up(k.a, 0.14), of: Stuff.rubber, ink: k.b);
  k.key(BodyUse.controls, const Offset(85, 164), w: 10, h: 7.4, color: up(k.a, 0.14), of: Stuff.rubber, ink: k.b);
}

void silent(Kit k) {
  k.cord(flow([30, 7, 34, 2, 66, 2, 70, 7]), 3, BodyColours.cork, flatStrap: true, stitched: true);
  k.block(box(3, 6.6, 94, 168, 2), deep: 2, bevel: 1.8, upright: true);
  for (final (x, y) in [(3.0, 6.6), (87.0, 6.6), (3.0, 164.6), (87.0, 164.6)]) {
    k.plate(box(x, y, 10, 10, 0.8), of: Stuff.brushed, color: k.b, high: 0.4, bevel: 0.5);
    k.screw(Offset(x + 5, y + 5), 1.3, color: k.b, angle: x + y);
  }
  // A screen of the picture house: a frame of brass with corners like a title card.
  final s = k.fitted(20, w: 74, h: 98.6);
  k.plate(box(s.left - 4.4, s.top - 4.4, s.width + 8.8, s.height + 8.8, 2), of: Stuff.brushed, color: k.b, high: 1);
  k.line(box(s.left - 2.4, s.top - 2.4, s.width + 4.8, s.height + 4.8, 1), 0.5, down(k.b, 0.6));
  k.line(box(s.left - 0.4, s.top - 0.4, s.width + 0.8, s.height + 0.8, 0.6), 0.8, BodyColours.deep);
  k.place(s, round: 0.4, lit: true);
  k.word('16 a second', const Offset(50, 12.2), 4, up(k.b, 0.3), weight: 600);
  // The crank turns as long as it films; the button in its middle starts it.
  k.shutter(const Offset(46, 147), 13.6, ring: k.b, cap: k.b);
  k.lever(BodyUse.lens, const Offset(76, 134), 15, 0.1, w: 5.4, color: _chrome, tip: down(k.a, 0.1), pull: 1.2);
  k.dial(BodyUse.light, const Offset(18, 141), 9, marks: const ['12', '14', '16', '18', '24'], swing: 0.78);
  k.key(BodyUse.roll, const Offset(24, 163.6), w: 12, h: 8, round: 1.4, of: Stuff.brushed);
  k.key(BodyUse.cameras, const Offset(68, 163.6), w: 11, h: 8, round: 1.4, of: Stuff.brushed);
  k.key(BodyUse.turn, const Offset(68.6, 148), w: 10, h: 8, round: 1.4, of: Stuff.brushed);
  k.key(BodyUse.controls, const Offset(85.6, 152), w: 11, h: 8, round: 1.4, of: Stuff.brushed);
}

void studio(Kit k) {
  k.block(box(3, 11, 94, 164, 6), deep: 2.2, bevel: 2);
  k.lamp(const Offset(50, 5.4), 3, BodyColours.lampRed);
  k.inside(k.shell!, () => k.sweep(box(3, 129, 94, 4), [up(k.b, 0.3), k.b, down(k.b, 0.3)]));
  // A deep hood keeps the light of the studio off the tube.
  final s = k.fitted(22, w: 72, h: 96);
  k.plate(
    box(s.left - 8, s.top - 7.4, s.width + 16, s.height + 14.8, 5),
    of: Stuff.matte,
    color: up(_black, 0.04),
    high: 2,
    bevel: 1.4,
  );
  k.well(s, rim: 6, round: 6, color: up(_black, 0.08));
  k.word('2', const Offset(9, 152), 14, k.b, weight: 800, width: 76);
  _record(k, const Offset(50, 153), 13.4);
  k.dial(BodyUse.light, const Offset(82, 147), 9, color: BodyColours.steel, face: down(k.a, 0.7), point: k.b);
  k.dial(
    BodyUse.lens,
    const Offset(25.4, 145),
    8.4,
    color: BodyColours.steel,
    face: down(k.a, 0.7),
    marks: const ['9', '25', '50', '85', '99'],
    swing: 0.78,
    point: k.b,
  );
  k.key(BodyUse.roll, const Offset(13.6, 166), w: 11, h: 7.4, round: 1.4, color: k.b);
  k.key(BodyUse.cameras, const Offset(29, 166), w: 11, h: 7.4, round: 1.4, color: BodyColours.bone);
  k.key(BodyUse.turn, const Offset(70.4, 166), w: 11, h: 7.4, round: 1.4, color: BodyColours.bone);
  k.key(BodyUse.controls, const Offset(86, 166), w: 11, h: 7.4, round: 1.4, color: BodyColours.bone);
}

void slides(Kit k) {
  // The round tray stands behind the frame and looks over it.
  const at = Offset(50, 50);
  k.lens(at, 47.4, [(1, Ring.metal, k.b), (0.97, Ring.black, up(k.b, 0.06))], glass: 0.01, high: 1);
  for (var i = 0; i < 80; i++) {
    final a = i * 2 * pi / 80;
    if (sin(a) > 0.2) continue;
    k.stroke(turn(at, 39, a), turn(at, 45, a), 1.3, i % 9 == 4 ? BodyColours.lampOrange : BodyColours.paper);
  }
  // One slide, large, in its frame of white card.
  k.block(box(3, 122, 94, 53, 9), deep: 1.4, bevel: 2);
  final s = k.fitted(17.4, w: 65, h: 97.5);
  k.plate(
    box(s.left - 8, s.top - 7, s.width + 16, s.height + 14, 3),
    of: Stuff.card,
    color: BodyColours.paper,
    high: 2.2,
    bevel: 0.6,
  );
  k.word('summer  14', Offset(50, s.bottom + 3.4), 3.4, BodyColours.lampBlue.at(0.8), weight: 560);
  k.line(box(s.left - 0.4, s.top - 0.4, s.width + 0.8, s.height + 0.8, 1), 0.7, BodyColours.deep.at(0.7));
  k.place(s, round: 1, lit: true);
  k.shutter(const Offset(50, 151), 13.6, ring: k.b, cap: BodyColours.lampOrange, cupped: false);
  k.dial(BodyUse.light, const Offset(82, 144), 9, sign: PhFill.lightbulb);
  k.key(BodyUse.roll, const Offset(17, 139), w: 15, h: 9, round: 2.4, sign: PhFill.caretLeft);
  k.key(BodyUse.cameras, const Offset(17, 157), w: 15, h: 9, round: 2.4);
  k.key(BodyUse.turn, const Offset(72, 163.6), w: 11, h: 8, round: 2.4);
  k.key(BodyUse.controls, const Offset(87, 163.6), w: 11, h: 8, round: 2.4);
}

void watch(Kit k) {
  // The screen of the porter: thick glass, a shelf below, the cable behind.
  k.cord(flow([82, 8, 92, 3, 98, 10, 97.6, 40]), 2.4, k.b);
  k.block(box2(3, 7, 92, 168, 10, 6), deep: 2.4, bevel: 2.4);
  k.well(k.fitted(17, w: 75, h: 100, x: 49), rim: 5, round: 9, color: down(k.a, 0.35));
  k.slits(const Rect.fromLTWH(34, 8.6, 30, 3.6), 9, upright: true);
  k.fill(box2(3, 126, 92, 49, 0, 6), Stuff.satin, down(k.a, 0.1), bevel: 1);
  k.word('cam 24', const Offset(17, 131.6), 3.8, k.b, weight: 700);
  k.lamp(const Offset(28, 131.6), 0.9, BodyColours.lampRed);
  _record(k, const Offset(49, 151), 13.6, ring: down(k.a, 0.2));
  // Which of the cameras: four keys as in the lodge.
  k.key(BodyUse.cameras, const Offset(14, 145), w: 12, h: 9, round: 1.4);
  k.key(BodyUse.turn, const Offset(28.6, 162), w: 11, h: 9, round: 1.4);
  k.key(BodyUse.roll, const Offset(14, 162), w: 12, h: 9, round: 1.4);
  k.dial(BodyUse.light, const Offset(80, 142), 9, color: k.a, face: k.b);
  k.key(BodyUse.controls, const Offset(83, 163.6), w: 12, h: 9, round: 1.4);
}

extension on Kit {
  /// The lamp of a camera that films is its own switch.
  void bowlLamp(Offset at, BodyUse use) {
    hole(disc(at, 7.4), color: _black, deep: 0.8);
    works(use, BodyKind.toggle, Rect.fromCircle(center: at, radius: 7), places: 3, round: true, (v) {
      bowl(at, 6.4, tint: BodyColours.lampYellow);
      if (v > 0) glow(at, 13, BodyColours.lampYellow, strength: v);
      icon(useIcons[use]!, at, 7.4, BodyColours.deep.at(0.88));
    });
  }
}
