import '../kit.dart';
import 'controls.dart';

const _black = BodyColours.black, _chrome = BodyColours.chrome, _brass = BodyColours.brass;

const _times = ['1', '8', '60', '250', '1k'];

Offset _side(bool mirror, double x, double y) => Offset(mirror ? 100 - x : x, y);

/// The back of a camera with a mirror: the hump of the prism, a plate of metal, a door of leather with the finder in
/// it, and a deck below with a dial, a lever and three keys.
void _mirror(
  Kit k, {
  required Color metal,
  Stuff top = Stuff.satin,
  double hump = 17,
  double soft_ = 4,
  Color? skin,
  bool mirror = false,
  Color? cap,
  Color? tip,
  bool cupped = true,
  Color rubber = BodyColours.rubber,
  double round = 2.4,
  List<String> marks = _times,
  bool leather = false,
  Color? keys,
  Color? point,
  Stuff? hide,
}) {
  // What stands on the top plate looks over the edge.
  k.knob(18, 12.6, 15, 5, metal);
  k.knob(83, 12.6, 14, 4.4, metal);
  k.knob(83, 8.4, 6, 1.6, up(metal, 0.2), knurled: false);
  k.block(
    Path.combine(
      PathOperation.union,
      box2(3, 13, 94, 162, 6, 7),
      soft([50 - hump - 5, 20, 50 - hump, 3.4, 50 + hump, 3.4, 50 + hump + 5, 20], soft_),
    ),
    of: top,
    color: metal,
    deep: 1.6,
    bevel: 1.6,
  );
  final door = box(3, 20, 94, leather ? 150 : 109, 1);
  k.fill(door, hide ?? k.stuff, skin ?? k.a, bevel: 0.7);
  k.seamLine(3, 20, 97, 20, w: 0.4);
  k.seamLine(3, leather ? 170 : 129, 97, leather ? 170 : 129, w: 0.4);
  k.eyepiece(k.fitted(24.6, w: 74, h: 98.6), rim: 3.2, round: round, metal: metal, rubber: rubber);
  k.shutter(const Offset(50, 152), 14, ring: metal, cap: cap ?? up(metal, 0.1), cupped: cupped);
  k.dial(BodyUse.light, _side(mirror, 18.6, 146), 9.6, color: metal, marks: marks, point: point, swing: 0.8);
  k.lever(
    BodyUse.lens,
    _side(mirror, 77, 141.6),
    13,
    mirror ? pi : 0,
    color: metal,
    tip: tip,
    pull: mirror ? -0.7 : 0.7,
  );
  final c = keys ?? down(metal, 0.12);
  final flash = k.flashes;
  k.key(BodyUse.roll, _side(mirror, 14, 165), w: 11, h: 7.4, color: c, of: Stuff.satin);
  k.key(flash ? BodyUse.flash : BodyUse.cameras, _side(mirror, 29.4, 166.4), w: 9.6, h: 7.4, color: c, of: Stuff.satin);
  k.key(BodyUse.turn, _side(mirror, 72, 163.4), w: 10, h: 7.4, color: c, of: Stuff.satin);
  k.key(BodyUse.controls, _side(mirror, 87.4, 163.4), w: 11, h: 7.4, color: c, of: Stuff.satin);
}

void marigold(Kit k) {
  _mirror(k, metal: k.b, tip: _black, point: BodyColours.lampOrange);
  const at = Offset(50, 12);
  for (var i = 0; i < 10; i++) {
    k.turned(at, i * pi / 5, () => k.flat(oval(const Rect.fromLTWH(1.4, -1.1, 4.2, 2.2)), BodyColours.lampOrange));
  }
  k.rivet(at, 1.8, BodyColours.lampYellow);
}

void linen(Kit k) {
  _mirror(k, metal: k.b, hump: 19, soft_: 9, mirror: true, leather: true, keys: k.b, round: 5, rubber: down(k.a, 0.72));
  k.stitches(box(5.6, 22.6, 88.8, 144.8, 2), up(k.a, 0.7));
  k.cord(flow([2.6, 26, 0.6, 40, 1.4, 56]), 2.4, down(k.a, 0.1), flatStrap: true, stitched: true);
  k.cord(flow([97.4, 26, 99.4, 40, 98.6, 56]), 2.4, down(k.a, 0.1), flatStrap: true, stitched: true);
}

void poppy(Kit k) {
  _mirror(
    k,
    metal: k.b,
    hump: 14,
    soft_: 2.4,
    cap: BodyColours.lampRed,
    cupped: false,
    tip: k.a,
    point: BodyColours.lampRed,
  );
  k.word('28  35  50', const Offset(50, 16.4), 2.8, k.inkOn(k.b), cutIn: 0.6);
  // The poppy opens around the button.
  for (var i = 0; i < 4; i++) {
    k.line(
      Path()..addArc(Rect.fromCircle(center: const Offset(50, 152), radius: 16.2), i * pi / 2 + 0.2, pi / 2 - 0.4),
      1.1,
      BodyColours.lampRed,
    );
  }
}

void velour(Kit k) {
  _mirror(
    k,
    metal: up(k.a, 0.06),
    top: Stuff.matte,
    hump: 25,
    soft_: 5,
    leather: true,
    keys: up(k.a, 0.1),
    cap: up(k.a, 0.2),
  );
  k.shoe(50, 4, w: 14, color: k.b);
  k.plate(box(36, 8, 28, 7.4, 2), of: Stuff.leather, color: k.a, high: 0.2, bevel: 0.4);
  k.word('motor', const Offset(50, 11.8), 3.2, up(k.b, 0.3), weight: 700);
}

void slate(Kit k) {
  _mirror(k, metal: k.b, top: Stuff.brushed, hump: 15, soft_: 1.6, mirror: true, tip: _black);
  // The needle of the light meter, where the finder ends.
  k.hole(box(37, 6, 26, 9.6, 1.6), color: _black, deep: 0.6);
  k.sweep(box(38, 7, 24, 7.6, 1), [BodyColours.bone, down(BodyColours.bone, 0.2)]);
  for (var i = 0; i < 11; i++) {
    k.stroke(Offset(40 + i * 2, 8), Offset(40 + i * 2, i == 5 ? 11 : 9.6), 0.3, _black);
  }
  k.stroke(const Offset(50, 14), const Offset(53, 8.4), 0.5, BodyColours.lampRed);
}

void noir(Kit k) {
  k.hasBoth = true;
  k.block(
    Path.combine(PathOperation.union, box(3, 11, 94, 164, 13), soft([26, 26, 33, 3.4, 67, 3.4, 74, 26], 7)),
    color: up(k.a, 0.05),
    top: k.b,
    deep: 1.6,
    bevel: 2.4,
  );
  k.eyepiece(k.fitted(19, w: 79, h: 105), rim: 3.4, round: 4, rubber: up(k.a, 0.05));
  final dark = up(k.a, 0.09);
  k.shutter(const Offset(50, 151.6), 14.4, ring: k.b, cap: dark);
  // A dial without a single number: a row of dots, felt more than seen.
  k.dial(
    BodyUse.light,
    const Offset(18.6, 145),
    9.6,
    color: dark,
    marks: const ['.', '.', '|', '.', '.'],
    edge: Ring.ribs,
  );
  k.toggle(BodyUse.flash, const Rect.fromLTWH(74, 141, 17, 6.6), color: k.b, sign: true, ink: k.b);
  for (final (use, x) in [
    (BodyUse.roll, 14.0),
    (BodyUse.cameras, 29.4),
    (BodyUse.turn, 71.4),
    (BodyUse.controls, 86.8),
  ]) {
    k.key(use, Offset(x, 165), w: 11, h: 7.4, color: dark, of: Stuff.matte, ink: up(k.b, 0.35));
  }
}

void prism(Kit k) {
  _mirror(k, metal: _chrome, cap: k.b, cupped: false, point: k.b);
  // White light goes in on the left, colours come out on the right.
  const at = Offset(50, 11.4);
  k.stroke(const Offset(30, 12.4), const Offset(47.6, 11.6), 0.7, BodyColours.light);
  for (final (i, colour) in BodyColours.rainbow.indexed) {
    k.flat(poly([52, 10.6 + i * 0.2, 71, 7 + i * 1.5, 71, 8.5 + i * 1.5, 52, 10.8 + i * 0.2]), colour);
  }
  final glass = Path()..addPolygon([for (var i = 0; i < 3; i++) turn(at, 6, -pi / 2 + i * 2 * pi / 3)], true);
  k.cast(glass, high: 0.8);
  k.sweep(glass, [BodyColours.light, up(k.b, 0.5), k.b]);
  k.line(glass, 0.5, BodyColours.light);
}

void rosewood(Kit k) {
  final hide = mix(BodyColours.cork, k.b, 0.1);
  _mirror(
    k,
    metal: k.a,
    top: Stuff.metal,
    hide: Stuff.leather,
    soft_: 5,
    skin: down(k.a, 0.5),
    leather: true,
    keys: _brass,
    tip: k.b,
    cap: _brass,
  );
  // The case covers the lower half, closed by two straps with studs.
  k.inside(k.shell!, () {
    final cover = box2(1, 128.6, 98, 48, 2, 10);
    k.plate(cover, of: Stuff.leather, color: hide, high: 1.4, bevel: 1.4);
    k.stitches(flow([4, 131.4, 50, 131.4, 96, 131.4]), BodyColours.bone);
    k.stitches(flow([5.4, 133, 5.4, 160, 9, 171.4, 50, 172, 91, 171.4, 94.6, 160, 94.6, 133]), BodyColours.bone);
  });
  k.lens(
    const Offset(50, 152),
    15,
    [(1, Ring.metal, _brass), (0.9, Ring.cup, _brass), (0.76, Ring.black, _black)],
    glass: 0.01,
    high: 0.6,
  );
  for (final x in [6.4, 93.6]) {
    k.plate(box(x - 2.6, 112, 5.2, 24, 2.4), of: Stuff.leather, color: down(hide, 0.2), high: 1);
    k.rivet(Offset(x, 132.6), 1.5, _brass);
  }
}

void twice(Kit k) {
  _mirror(
    k,
    metal: k.b,
    hump: 15,
    soft_: 6,
    mirror: true,
    tip: BodyColours.copper,
    marks: const ['x2', 'x3', '1', 'x4', 'x9'],
    cap: BodyColours.copper,
  );
  for (final (dx, colour) in [(-2.8, BodyColours.copper), (2.8, k.a)]) {
    k.line(disc(Offset(50 + dx, 11.6), 4.6), 1.1, colour);
  }
}

/// The back of a camera with a finder beside the lens: a stepped top, round shoulders.
void _finder(
  Kit k, {
  required Color metal,
  Stuff top = Stuff.satin,
  double round = 18,
  Color? skin,
  Color? cap,
  Color rubber = _black,
  bool mirror = false,
  Color? tip,
  Color? keys,
  double step = 46,
  Stuff? hide,
}) {
  k.knob(18, 12, 15, 5, metal);
  k.knob(36, 12, 9, 3, metal);
  k.knob(84, 6.4, 13, 3, metal);
  final whole = Path.combine(
    PathOperation.union,
    box2(3, 12.4, 94, 162.6, 7, round),
    box2(step, 6.8, 97 - step, 20, 5, 0),
  );
  k.block(whole, of: top, color: metal, deep: 1.6, bevel: 1.6);
  k.fill(both(whole, box(0, 21, 100, 146)), hide ?? k.stuff, skin ?? k.a, bevel: 0.7);
  k.inside(whole, () {
    k.seamLine(0, 21, 100, 21, w: 0.4);
    k.seamLine(0, 167, 100, 167, w: 0.4);
  });
  final s = k.fitted(26.4, w: 75, h: 100);
  k.plate(
    box(s.left - 5, s.top - 5, s.width + 10, s.height + 10, 6),
    of: Stuff.satin,
    color: metal,
    high: 1.2,
    bevel: 1.2,
  );
  k.eyepiece(s, rim: 2.4, round: 1.8, rubber: rubber);
  k.ticks(s, BodyColours.lampYellow.at(0.75), long: 5, off: 1.1);
  k.shutter(const Offset(50, 150.6), 13.4, ring: metal, cap: cap ?? up(metal, 0.1));
  k.dial(BodyUse.light, _side(mirror, 19, 146), 9.4, color: metal, marks: _times, swing: 0.8);
  k.lever(BodyUse.lens, _side(mirror, 77, 142), 13, mirror ? pi : 0, color: metal, tip: tip, pull: mirror ? -0.7 : 0.7);
  final c = keys ?? down(metal, 0.1);
  k.key(BodyUse.roll, _side(mirror, 28, 164), w: 11, h: 7, color: c, of: Stuff.satin);
  k.key(BodyUse.turn, _side(mirror, 71, 163), w: 10, h: 7, color: c, of: Stuff.satin);
  k.key(BodyUse.controls, _side(mirror, 85.4, 161), w: 10, h: 7, color: c, of: Stuff.satin);
}

void postcard(Kit k) {
  _finder(k, metal: k.a, top: Stuff.brushed, hide: Stuff.leather, skin: k.b, tip: _brass, rubber: down(k.b, 0.6));
  k.worn(const [(7, 17, 3.6), (94, 10, 3.6), (50, 8, 2.4), (12, 170, 4), (88, 170.6, 4), (70, 17.6, 2)], _brass);
  k.word('1954', const Offset(72, 14), 4, k.inkOn(k.a), weight: 640, cutIn: 0.5);
}

void harbour(Kit k) {
  _finder(k, metal: k.b, round: 8, step: 40, mirror: true, cap: _brass, tip: k.a);
  // Rope on both sides, like the edge of a ship.
  for (final x in [4.4, 95.6]) {
    k.rope(flow([x, 24, x, 90, x, 164]), 2, BodyColours.bone);
  }
  k.window(const Rect.fromLTWH(60, 10, 15, 7), rim: 1, frame: _brass);
}

void oak(Kit k) {
  _finder(k, metal: k.b, round: 24, step: 56);
  k.lens(
    const Offset(66, 14),
    4,
    [(1, Ring.metal, k.b), (0.8, Ring.black, _black)],
    glass: 0.6,
    one: BodyColours.cyan,
    high: 0.6,
  );
  k.lens(
    const Offset(79, 14),
    4,
    [(1, Ring.metal, k.b), (0.8, Ring.black, _black)],
    glass: 0.6,
    one: BodyColours.amber,
    high: 0.6,
  );
  if (k.own) return;
  // The seal again, smaller, where nobody opens the door unseen.
  const at = Offset(9, 128);
  k.cord(flow([3, 118, 7, 124, 10, 132, 5, 139]), 1, BodyColours.wax);
  final wax = Path();
  for (var i = 0; i <= 60; i++) {
    final a = i / 60 * 2 * pi, o = turn(at, 5.6 + 0.5 * sin(a * 3 + 1) + 0.35 * sin(a * 7), a);
    i == 0 ? wax.moveTo(o.dx, o.dy) : wax.lineTo(o.dx, o.dy);
  }
  k.plate(wax..close(), of: Stuff.gloss, color: BodyColours.wax, high: 1.2, bevel: 1.4, shine: false);
  k.leaf(at, 3.4, down(BodyColours.wax, 0.4));
}

void press(Kit k) {
  _finder(
    k,
    metal: up(k.a, 0.05),
    top: Stuff.gloss,
    round: 8,
    mirror: true,
    cap: _brass,
    tip: _brass,
    keys: up(k.a, 0.12),
  );
  k.toggle(BodyUse.flash, const Rect.fromLTWH(81.4, 161, 13, 6), color: _brass, ink: k.b, sign: false);
  k.worn(const [
    (6, 17, 4.6),
    (95, 9, 5),
    (48, 9, 3),
    (7, 171, 5),
    (93, 171, 5),
    (60, 18, 3),
    (30, 15, 3),
    (97, 60, 3),
    (3, 110, 3.4),
    (96, 130, 3),
    (40, 171, 2.6),
  ], _brass);
  k.turned(const Offset(72, 14.4), 0.03, () {
    k.plate(box(-15, -5, 30, 9.6, 0.8), of: Stuff.card, color: BodyColours.paper, high: 0.6, bevel: 0.3);
    k.word('PRESS  400', Offset.zero, 4.2, BodyColours.lampRed, weight: 800, width: 76);
  });
}

// ---- for the pocket

void cross(Kit k) {
  k.block(box(3, 5.6, 94, 169, 18), deep: 2, bevel: 2.4);
  k.well(k.fitted(17, w: 78, h: 104), rim: 4, round: 3, color: up(k.a, 0.05), lit: true);
  // The clam reaches around the edge.
  k.plate(cut(box(3, 126, 94, 48.6, 17), box2(28, 120, 44, 60, 0, 0)), color: up(k.a, 0.04), high: 1.4, bevel: 1.6);
  k.shutter(const Offset(50, 151), 14, ring: k.a, cap: k.b, cupped: false);
  k.dial(BodyUse.light, const Offset(82.6, 142), 8.6, color: up(k.a, 0.12), point: k.b);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(10, 140, 15, 6.4));
  k.key(BodyUse.roll, const Offset(17, 160), w: 12, h: 8, color: up(k.a, 0.12), ink: k.b);
  k.key(BodyUse.turn, const Offset(74, 162), w: 10, h: 8, color: up(k.a, 0.12), ink: BodyColours.magenta);
  k.key(BodyUse.controls, const Offset(88, 160), w: 10, h: 8, color: up(k.a, 0.12), ink: k.b);
}

void meadow(Kit k) {
  k.block(box(3, 5.6, 94, 169, 15), deep: 2.2, bevel: 2.4);
  k.plate(box(6.6, 9.4, 86.8, 118, 11), of: Stuff.satin, color: k.b, high: 0.4, bevel: 0.8);
  k.eyepiece(k.fitted(15.6, w: 78.6, h: 104.8), rim: 2.4, round: 4, rubber: down(k.a, 0.5));
  if (!k.own)
    k.inside(k.shell!, () {
      for (var i = 0; i < 70; i++) {
        final x = 2 + i * 1.4 + k.wild(-0.6, 0.6), h = k.wild(8, 25);
        k.flat(
          Path()
            ..moveTo(x - 0.8, 178)
            ..quadraticBezierTo(x, 178 - h * 0.6, x + k.wild(-4, 4), 178 - h)
            ..quadraticBezierTo(x + 1.1, 178 - h * 0.5, x + 0.9, 178),
          up(k.a, k.wild(0.12, 0.45)).at(0.75),
        );
      }
    });
  // Two flowers in the grass are keys.
  k.shutter(const Offset(50, 149), 13.6, ring: k.b, cap: k.b);
  k.dial(BodyUse.light, const Offset(18, 144), 9, color: k.b);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(75, 141, 16, 6.4), color: k.b);
  for (final (use, x, y) in [
    (BodyUse.roll, 27.0, 164.0),
    (BodyUse.turn, 71.0, 164.6),
    (BodyUse.controls, 87.0, 161.0),
  ]) {
    final at = Offset(x, y);
    k.key(use, at, w: 12, h: 12, shape: k.star(at, 6.6, n: 8, waist: 0.82), of: Stuff.satin, size: 5);
  }
}

void atelier(Kit k) {
  k.block(box2(3, 5.6, 94, 169, 6, 8), of: Stuff.brushed, deep: 2, bevel: 1.4);
  k.plate(box2(3.4, 131, 93.2, 43, 0, 8), of: Stuff.leather, color: k.b, high: 0.2, bevel: 0.6);
  k.seamLine(3, 131, 97, 131);
  final s = k.fitted(14.6, w: 76, h: 101.4);
  k.well(s, rim: 3, round: 0.8, color: k.b, lit: true);
  // The two doors stand open left and right of the window.
  for (final x in [1.4, 91.6]) {
    k.plate(
      box(x, s.top + 6, 7, s.height - 12, 1.6),
      of: Stuff.brushed,
      color: up(k.a, 0.1),
      high: 1.6,
      upright: true,
      dark: 0.65,
    );
    k.ribs(Rect.fromLTWH(x + 1.8, s.center.dy - 11, 3.4, 22), 7, k.a, upright: false);
  }
  k.shutter(const Offset(50, 153), 13.6, ring: k.a, cap: BodyColours.lampRed, cupped: false);
  k.dial(BodyUse.light, const Offset(82, 150), 10, color: k.a, marks: const ['2.8', '4', '8', '11', '16']);
  k.key(BodyUse.roll, const Offset(14, 143.6), w: 11, h: 7, color: k.a, of: Stuff.brushed, round: 1.4);
  k.key(BodyUse.turn, const Offset(14, 162), w: 11, h: 7, color: k.a, of: Stuff.brushed, round: 1.4);
  k.key(BodyUse.controls, const Offset(29, 164), w: 10, h: 7, color: k.a, of: Stuff.brushed, round: 1.4);
  k.key(BodyUse.flash, const Offset(29, 141.6), w: 10, h: 7, color: k.a, of: Stuff.brushed, round: 1.4);
}

void titan(Kit k) {
  k.knob(22, 9, 16, 4, k.a);
  k.knob(80, 9, 18, 5, k.a);
  k.block(box(3, 9.6, 94, 165.4, 9), of: Stuff.satin, deep: 2.2, bevel: 2);
  k.inside(k.shell!, () => k.fill(box(3, 130, 94, 46), Stuff.satin, down(k.a, 0.2), bevel: 0.6));
  k.eyepiece(k.fitted(17.6, w: 78, h: 104), rim: 3, round: 1.6, metal: k.a, rubber: k.b);
  k.shutter(const Offset(50, 152), 13, ring: k.a, cap: _brass);
  // Small and hard, like everything on it.
  k.dial(BodyUse.light, const Offset(82, 145), 8.4, color: k.a, face: k.b);
  k.dial(BodyUse.lens, const Offset(18, 145), 8.4, color: k.a, face: k.b, marks: const ['.5', '1', '2', '5', '8']);
  k.key(BodyUse.flash, const Offset(12.4, 165), w: 10, h: 6.6, color: k.b, of: Stuff.satin, round: 1.2);
  k.key(BodyUse.roll, const Offset(27.6, 165), w: 10, h: 6.6, color: k.b, of: Stuff.satin, round: 1.2);
  k.key(BodyUse.turn, const Offset(72.4, 165), w: 10, h: 6.6, color: k.b, of: Stuff.satin, round: 1.2);
  k.key(BodyUse.controls, const Offset(87.6, 165), w: 10, h: 6.6, color: k.b, of: Stuff.satin, round: 1.2);
  for (final (x, y) in [(7.0, 14.0), (93.0, 14.0), (7.0, 126.0), (93.0, 126.0)]) {
    k.screw(Offset(x, y), 1.4, color: k.a, angle: x + y);
  }
  k.word('titanium', const Offset(50, 134.4), 3, k.inkOn(k.a), weight: 600, cutIn: 0.5);
}

void mono35(Kit k) {
  k.block(box(3, 5.6, 94, 169, 13), deep: 2.4, bevel: 2.4);
  k.inside(k.shell!, () => k.fill(box(3, 5.6, 94, 9), Stuff.gloss, k.b, bevel: 0.7));
  k.eyepiece(k.fitted(19, w: 77, h: 102.6), rim: 2.6, round: 3, rubber: mix(k.b, _black, 0.35));
  // A slate runs across, somebody drew on it.
  k.plate(box(7, 130, 86, 40, 4), of: Stuff.matte, color: mix(k.b, _black, 0.78), high: 0.4, bevel: 0.7);
  if (k.sees(0.4)) {
    final chalk = BodyColours.light.at(0.55);
    k.line(k.star(const Offset(34, 138), 2.6, n: 5, waist: 0.5), 0.5, chalk);
    k.line(k.heart(const Offset(66.6, 138), 2.4), 0.5, chalk);
    k.line(flow([34, 167, 40, 165.4, 46, 168, 54, 165.6, 60, 167.4, 66, 166]), 0.5, chalk);
  }
  k.shutter(const Offset(50, 150), 13, ring: k.a, cap: k.b, cupped: false);
  k.dial(BodyUse.light, const Offset(82, 143.4), 8, color: k.a);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(11, 140.6, 15, 6), ink: BodyColours.light.at(0.8));
  k.key(BodyUse.roll, const Offset(18, 161.6), w: 13, h: 8, round: 4, color: k.a);
  k.key(BodyUse.turn, const Offset(73, 162), w: 10, h: 8, round: 4, color: k.a);
  k.key(BodyUse.controls, const Offset(86.6, 161.4), w: 10, h: 8, round: 4, color: k.a);
}

void half(Kit k) {
  k.block(box(3, 5.6, 94, 169, 9), of: Stuff.satin, deep: 2, bevel: 1.6);
  k.fill(box(3, 14, 94, 153, 0.6), Stuff.leather, up(k.a, 0.2), bevel: 0.6);
  k.seamLine(3, 14, 97, 14);
  k.seamLine(3, 167, 97, 167);
  final s = k.fitted(20, w: 75, h: 100);
  k.eyepiece(s, rim: 2.8, round: 1.4, metal: k.a, rubber: k.b);
  // Two pictures share one frame: the small sign says which half is next.
  for (final (i, x) in [46.0, 51.0].indexed) {
    k.line(box(x, 7.6, 3.4, 4.6, 0.4), 0.5, i == 0 ? k.b : down(k.a, 0.5));
  }
  k.count(const Rect.fromLTWH(10, 131.6, 13, 7.4), rest: '72');
  k.shutter(const Offset(50, 151), 13.4, ring: k.a, cap: k.b, cupped: false);
  k.dial(BodyUse.light, const Offset(82, 146), 9.6, color: k.a, face: down(k.b, 0.3));
  k.key(BodyUse.flash, const Offset(28.6, 140), w: 10, h: 7);
  k.key(BodyUse.roll, const Offset(14, 152), w: 12, h: 8);
  k.key(BodyUse.turn, const Offset(29.4, 161), w: 10, h: 7);
  k.key(BodyUse.controls, const Offset(72, 162), w: 11, h: 7);
}

// ---- for the cinema

void neon(Kit k) {
  k.block(box(3, 5.6, 94, 169, 7), deep: 2.4, bevel: 2);
  k.plate(box(6, 126, 88, 46, 4), of: Stuff.leather, color: k.a, high: 0.3, bevel: 0.6);
  // The dot of light over the picture tells that it runs.
  k.glow(const Offset(50, 11), 12, k.b, strength: 0.4);
  k.lamp(const Offset(50, 11), 2.4, k.b);
  k.word('800 T', const Offset(16, 11.4), 3.8, k.b, weight: 720);
  k.word('T 1.3', const Offset(84, 11.4), 3.8, up(k.a, 0.6), weight: 720);
  final s = k.fitted(17.4, w: 78, h: 104);
  k.line(box(s.left - 3.6, s.top - 3.6, s.width + 7.2, s.height + 7.2, 4), 2.4, k.b.at(0.3), blur: 1.4);
  k.screen(s, rim: 2.6, band: k.b);
  k.shutter(const Offset(50, 150), 14, ring: up(k.a, 0.2), cap: k.b, cupped: false);
  k.dial(BodyUse.light, const Offset(82, 144.6), 9.6, color: up(k.a, 0.25), point: k.b);
  k.dial(
    BodyUse.lens,
    const Offset(18, 144.6),
    9.6,
    color: up(k.a, 0.25),
    marks: const ['.5', '1', '2', '5', '8'],
    point: k.b,
  );
  for (final (use, x) in [
    (BodyUse.roll, 13.6),
    (BodyUse.cameras, 28.6),
    (BodyUse.turn, 71.4),
    (BodyUse.controls, 86.4),
  ]) {
    k.key(use, Offset(x, 164.4), w: 11, h: 7, round: 1.6, color: up(k.a, 0.12), ink: k.b);
  }
}

void matinee(Kit k) {
  // Reels above, a tall window, curtains of light: all brass and night.
  k.plate(box(8, 2.6, 84, 16, 7.4), high: 0.6, color: up(k.a, 0.04), bevel: 1.6);
  k.block(box(3, 13, 94, 162, 6), deep: 1.6, bevel: 1.8);
  final s = k.fitted(20, w: 60, h: 118);
  k.plate(box(6, 16.4, 88, s.height + 7.2, 4), of: Stuff.leather, color: k.a, high: 0.2, bevel: 0.6);
  k.eyepiece(s, rim: 3, round: 1.4, metal: k.b);
  k.dial(BodyUse.light, const Offset(14.4, 38), 8.6, marks: const ['T2', 'T4', 'T8', '11', '16']);
  k.dial(BodyUse.lens, const Offset(85.6, 38), 8.6, marks: const ['.5', '1', '2', '5', '8']);
  k.key(BodyUse.roll, const Offset(14, 66), w: 11, h: 9, of: Stuff.brushed, round: 1.6);
  k.key(BodyUse.cameras, const Offset(14, 86), w: 11, h: 9, of: Stuff.brushed, round: 1.6);
  k.key(BodyUse.turn, const Offset(86, 66), w: 11, h: 9, of: Stuff.brushed, round: 1.6);
  k.key(BodyUse.controls, const Offset(86, 86), w: 11, h: 9, of: Stuff.brushed, round: 1.6);
  for (final x in [14.0, 86.0]) {
    k.lens(
      Offset(x, 114),
      8.4,
      [(1, Ring.metal, k.b), (0.88, Ring.black, k.a), (0.4, Ring.metal, k.b)],
      glass: 0.01,
      high: 0.8,
    );
    for (var i = 0; i < 3; i++) {
      k.hole(disc(turn(Offset(x, 114), 5.2, i * 2 * pi / 3 + 0.5), 1.6), color: _black, deep: 0.4);
    }
  }
  k.shutter(const Offset(50, 158), 13, ring: k.b, cap: k.b);
  k.word('2.39', const Offset(20, 158), 5.4, k.b, weight: 700);
  k.word('24 a second', const Offset(80, 158), 3.4, k.b, weight: 620);
}

void drain(Kit k) {
  k.block(box(3, 5.6, 94, 169, 5), of: Stuff.steel, deep: 2.4, bevel: 1.6);
  for (final (x, y) in [(7.4, 10.4), (92.6, 10.4), (7.4, 170.0), (92.6, 170.0)]) {
    k.screw(Offset(x, y), 1.8, angle: x + y);
  }
  k.word('ISO 100 K   5600   180', const Offset(50, 10.6), 3.2, BodyColours.deep, weight: 620, cutIn: 0.4);
  final s = k.fitted(18, w: 76.5, h: 102);
  k.screen(s, rim: 3.4, round: 0.8, color: k.b);
  k.plate(box(6.4, 127, 87.2, 45, 3), of: Stuff.matte, color: up(k.b, 0.06), high: 0.4, bevel: 0.7);
  k.shutter(const Offset(50, 150), 14, ring: k.a, cap: BodyColours.lampRed, cupped: false);
  k.dial(BodyUse.light, const Offset(82, 144), 9.6, color: BodyColours.steel);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(9.6, 134, 10, 26), color: BodyColours.steel, of: Stuff.steel);
  k.key(BodyUse.roll, const Offset(29, 137), w: 10, h: 7, round: 1.2, color: k.a, of: Stuff.steel);
  k.key(BodyUse.cameras, const Offset(29, 163.6), w: 10, h: 7, round: 1.2, color: k.a, of: Stuff.steel);
  k.key(BodyUse.turn, const Offset(72, 163.6), w: 10, h: 7, round: 1.2, color: k.a, of: Stuff.steel);
  k.key(BodyUse.controls, const Offset(87, 163.6), w: 10, h: 7, round: 1.2, color: k.a, of: Stuff.steel);
}
