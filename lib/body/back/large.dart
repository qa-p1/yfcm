import '../kit.dart';
import 'controls.dart';

const _black = BodyColours.black, _chrome = BodyColours.chrome, _brass = BodyColours.brass;

/// The hood that one looks down into: four walls of tin around the ground glass.
void _hood(Kit k, Rect s, {required Color color, double rim = 8}) {
  final o = s.inflate(rim);
  k.plate(
    box(o.left - 1.6, o.top - 1.6, o.width + 3.2, o.height + 3.2, 3),
    of: Stuff.satin,
    color: up(color, 0.12),
    high: 2.2,
    bevel: 0.8,
  );
  k.well(s, rim: rim, round: 0.4, color: color, lit: true);
  // The folds in the corners.
  for (final (a, b) in [
    (o.topLeft, s.topLeft),
    (o.topRight, s.topRight),
    (o.bottomLeft, s.bottomLeft),
    (o.bottomRight, s.bottomRight),
  ]) {
    k.stroke(a, b, 0.5, BodyColours.deep.at(0.7));
    k.stroke(a + const Offset(0.4, 0), b + const Offset(0.4, 0), 0.25, BodyColours.light.at(0.25));
  }
}

void square(Kit k) {
  k.block(box(3, 5.6, 94, 169, 5), of: Stuff.satin, color: k.b, deep: 2, bevel: 1.6);
  k.fill(box(6, 9, 88, 162, 3), k.stuff, k.a, bevel: 0.7);
  // Two eyes look out over the upper edge.
  _hood(k, k.fitted(21, w: 76, h: 76), color: up(_black, 0.05), rim: 7.4);
  k.plate(box(8, 109.6, 84, 11, 2.4), of: Stuff.satin, color: k.b, high: 0.6, bevel: 0.8);
  k.word('75 mm  1:3.5', const Offset(27, 115.2), 3.4, k.inkOn(k.b), cutIn: 0.6);
  k.count(const Rect.fromLTWH(76, 111.4, 11, 7.4), rest: '12');
  k.plate(box(8, 128, 84, 40, 14), of: Stuff.satin, color: k.b, high: 1.2, bevel: 1.2);
  k.plate(box(10, 130, 80, 36, 12.4), of: Stuff.leather, color: k.a, high: 0.1, bevel: 0.5);
  k.shutter(const Offset(50, 148), 14);
  k.dial(BodyUse.light, const Offset(23, 143), 9, marks: const ['3m', '2', '1.5', '1', '.8']);
  // The crank for the film: one half turn.
  k.lever(BodyUse.lens, const Offset(73, 139), 13, 0.12, color: k.b, tip: _black);
  k.key(BodyUse.roll, const Offset(28.6, 160), w: 10, h: 7);
  k.key(BodyUse.turn, const Offset(71.4, 160), w: 10, h: 7);
  k.key(BodyUse.controls, const Offset(84.6, 156), w: 9, h: 7);
}

void north(Kit k) {
  k.block(box(3, 5.6, 94, 108, 5), of: Stuff.satin, color: k.b, deep: 2, bevel: 1.6);
  k.fill(box(6, 8.6, 88, 102, 3), k.stuff, k.a, bevel: 0.6);
  _hood(k, k.fitted(18.6, w: 78, h: 78), color: down(k.b, 0.6), rim: 6);
  // The film back is a box of its own that hangs below.
  k.block(box(5, 112, 90, 62.6, 5), of: Stuff.metal, color: down(k.b, 0.3), deep: 0.8, bevel: 1.6);
  k.plate(box(9, 117, 82, 53, 3), color: k.a, high: 0.3, bevel: 0.6);
  // The dark slide, pulled out a little.
  k.plate(box(24, 109.6, 52, 5, 1.4), of: Stuff.steel, color: _chrome, high: 0.8, bevel: 0.5);
  k.ribs(const Rect.fromLTWH(42, 110.8, 16, 2.6), 9, _chrome);
  k.shutter(const Offset(50, 145), 14.4, ring: k.b, cap: BodyColours.lampBlue, cupped: false);
  // The needle looks north whichever way it is held; around it the light is set.
  k.dial(
    BodyUse.light,
    const Offset(21.6, 134),
    10,
    marks: const ['W', '-1', 'N', '+1', 'E'],
    face: BodyColours.bone,
    swing: 0.8,
    point: BodyColours.lampRed,
  );
  k.lever(BodyUse.lens, const Offset(76, 129), 13, 0.06, color: k.b, tip: _black);
  k.count(const Rect.fromLTWH(74, 137.4, 13, 7.6), rest: '12');
  k.key(BodyUse.roll, const Offset(17.4, 158.6), w: 11, h: 8, round: 1.8);
  k.key(BodyUse.cameras, const Offset(32.4, 162.4), w: 11, h: 8, round: 1.8);
  k.key(BodyUse.turn, const Offset(68, 162.4), w: 11, h: 8, round: 1.8);
  k.key(BodyUse.controls, const Offset(83, 158.6), w: 11, h: 8, round: 1.8);
}

void wide(Kit k) {
  k.block(box(3, 4.6, 94, 170, 11), deep: 2, bevel: 2);
  k.fill(box(7, 9, 86, 161, 7), Stuff.leather, k.a, bevel: 0.7);
  // The window is as tall as the camera when it stands. Brass runs along both sides.
  final s = k.fitted(14, w: 52, h: 128);
  k.eyepiece(s, rim: 3, round: 1.6, metal: k.b);
  // A spirit level: the bubble has to rest between the two lines.
  k.plate(box(8.6, 51, 9, 34, 4.5), of: Stuff.brushed, color: k.b, high: 0.8, upright: true);
  k.sweep(box(10.4, 54, 5.4, 28, 2.7), [BodyColours.lampYellow, up(BodyColours.lampGreen, 0.4), BodyColours.lampGreen]);
  k.edge(box(10.4, 54, 5.4, 28, 2.7), 0.8, sunk: true, dark: 0.5);
  k.flat(oval(const Rect.fromLTWH(11.3, 64.6, 3.6, 6.8)), BodyColours.light.at(0.75));
  for (final y in [63.0, 73.0]) {
    k.stroke(Offset(10.4, y), Offset(15.8, y), 0.4, _black);
  }
  k.dial(BodyUse.light, const Offset(13.4, 32), 8.4);
  k.key(BodyUse.cameras, const Offset(13.2, 101), w: 11, h: 9, round: 2, of: Stuff.brushed);
  k.key(BodyUse.roll, const Offset(13.2, 122), w: 11, h: 9, round: 2, of: Stuff.brushed);
  k.rocker(BodyUse.lens, const Rect.fromLTWH(81.6, 22, 10, 28), of: Stuff.brushed);
  k.word('65 : 24', const Offset(87, 74), 5.4, k.b, weight: 680, angle: pi / 2);
  k.key(BodyUse.turn, const Offset(86.8, 101), w: 11, h: 9, round: 2, of: Stuff.brushed);
  k.key(BodyUse.controls, const Offset(86.8, 122), w: 11, h: 9, round: 2, of: Stuff.brushed);
  k.shutter(const Offset(50, 158.4), 11.4, ring: k.b, cap: k.b);
}

/// A corner of brass on a frame of wood.
void _corners(Kit k, Rect r, double w, Color metal) {
  for (final (x, y) in [(r.left, r.top), (r.right - w, r.top), (r.left, r.bottom - w), (r.right - w, r.bottom - w)]) {
    k.plate(box(x, y, w, w, 1), of: Stuff.brushed, color: metal, high: 0.3, bevel: 0.5);
    k.screw(Offset(x + w / 2, y + w / 2), w * 0.14, color: metal, angle: x + y);
  }
}

void plate(Kit k) {
  // Below stand the legs, above hangs the dark cloth under which one looks.
  for (final (x0, x1) in [(24.0, 10.0), (50.0, 50.0), (76.0, 90.0)]) {
    k.plate(
      poly([x0 - 5, 128, x0 + 5, 128, x1 + 3, 177, x1 - 3, 177]),
      of: Stuff.wood,
      high: 1,
      upright: true,
      bevel: 0.8,
    );
  }
  k.block(box(4, 9, 92, 125, 2.4), deep: 1.8, bevel: 1.8, upright: true);
  _corners(k, const Rect.fromLTWH(4, 9, 92, 125), 9, k.b);
  k.well(k.fitted(18, w: 82, h: 102.5), rim: 3, round: 0.5, color: down(k.a, 0.2), lit: true);
  final cloth = Path()
    ..moveTo(0, 0)
    ..lineTo(100, 0)
    ..lineTo(100, 46)
    ..cubicTo(97, 52, 95, 42, 94, 32)
    ..cubicTo(93, 18, 86, 15.4, 76, 14.6)
    ..cubicTo(62, 13, 40, 15.6, 24, 14.4)
    ..cubicTo(12, 13.4, 7.4, 19, 6.4, 34)
    ..cubicTo(5.8, 44, 3, 54, 0, 47)
    ..close();
  k.cast(cloth, high: 1.8);
  k.fill(cloth, Stuff.matte, up(_black, 0.05), bevel: 1.6);
  k.inside(cloth, () {
    for (final (x, y, dx) in [
      (14.0, 0.0, -9.0),
      (28.0, 0.0, -5.0),
      (44.0, 0.0, 3.0),
      (61.0, 0.0, -2.0),
      (76.0, 0.0, 6.0),
      (90.0, 0.0, 7.0),
    ]) {
      final p = flow([x, y, x + dx * 0.4, 7, x + dx, 16, x + dx * 1.3, 44]);
      k.line(p, 2.4, BodyColours.light.at(0.14), blur: 1);
      k.line(p.shift(const Offset(2.2, 0)), 2.4, BodyColours.deep.at(0.6), blur: 1);
    }
  });
  k.plate(box(6, 130, 88, 40, 3), high: 1.8, bevel: 1.4);
  k.shutter(const Offset(50, 150), 14, ring: k.b, cap: k.b);
  // Light is a matter of seconds, counted aloud.
  k.dial(BodyUse.light, const Offset(82, 146), 9.6, marks: const ['1s', '2s', '4s', '8s', '15'], swing: 0.75);
  k.lever(BodyUse.lens, const Offset(26, 141), 13, pi, pull: -0.7);
  k.key(BodyUse.roll, const Offset(14, 161), w: 11, h: 8, round: 1.4, of: Stuff.brushed);
  k.key(BodyUse.turn, const Offset(29.4, 161), w: 11, h: 8, round: 1.4, of: Stuff.brushed);
  k.key(BodyUse.controls, const Offset(72, 163.6), w: 11, h: 7.6, round: 1.4, of: Stuff.brushed);
}

void petal(Kit k) {
  k.block(box(3, 5.6, 94, 169, 4), deep: 2, bevel: 1.8, upright: true);
  // The red bellows looks out around the ground glass, like petals around a heart.
  final s = k.fitted(20, w: 76, h: 95);
  final o = s.inflate(9);
  k.hole(box(o.left, o.top, o.width, o.height, 2), color: down(BodyColours.wax, 0.6), deep: 1.4);
  for (var i = 0; i < 8; i++) {
    final r = s.inflate(8.6 - i * 0.85);
    k.sweep(
      box(r.left, r.top, r.width, r.height, 2),
      i.isEven
          ? [up(BodyColours.wax, 0.34), BodyColours.wax, down(BodyColours.wax, 0.35)]
          : [down(BodyColours.wax, 0.6), down(BodyColours.wax, 0.4), down(BodyColours.wax, 0.7)],
    );
  }
  k.plate(
    box(s.left - 1.8, s.top - 1.8, s.width + 3.6, s.height + 3.6, 1.4),
    of: Stuff.brushed,
    color: k.b,
    high: 0.8,
    bevel: 0.6,
  );
  k.place(s, round: 0.6, lit: true);
  // The rubber ball, on its hose: press it.
  k.cord(flow([50, 136, 40, 131, 22, 129.6, 8, 131, 1.6, 128]), 1.6, _black);
  k.lens(const Offset(50, 150), 16, [(1, Ring.metal, k.b), (0.92, Ring.cup, k.b)], glass: 0.01, high: 0.8);
  k.works(BodyUse.shutter, BodyKind.button, Rect.fromCircle(center: const Offset(50, 150), radius: 14), round: true, (
    v,
  ) {
    k.cast(disc(const Offset(50, 150), 13.6 - v), high: 2.4 * (1 - v * 0.7), dark: 0.6);
    k.ball(const Offset(50, 150), 13.6 - v * 0.9, mix(BodyColours.wax, BodyColours.deep, 0.12 * v));
  });
  k.dial(BodyUse.light, const Offset(82, 143.6), 9.6);
  k.dial(BodyUse.lens, const Offset(18, 145), 8.6, marks: const ['.5', '1', '2', '5', '8']);
  k.key(BodyUse.roll, const Offset(14, 163.6), w: 11, h: 7.6, round: 3.6, of: Stuff.brushed);
  k.key(BodyUse.turn, const Offset(29.4, 165.4), w: 10, h: 7.6, round: 3.6, of: Stuff.brushed);
  k.key(BodyUse.cameras, const Offset(70.6, 165.4), w: 10, h: 7.6, round: 3.6, of: Stuff.brushed);
  k.key(BodyUse.controls, const Offset(86, 163.6), w: 11, h: 7.6, round: 3.6, of: Stuff.brushed);
}

void attic(Kit k) {
  k.block(box(3, 5.6, 94, 169, 2), deep: 2.2, bevel: 2);
  for (final y in [11.0, 126.6, 163.0]) {
    k.plate(box(3, y, 94, 6, 0.4), of: Stuff.brushed, color: k.b, high: 0.5, bevel: 0.6);
    for (final x in [8.0, 92.0]) {
      k.screw(Offset(x, y + 3), 1.4, color: k.b, angle: x + y);
    }
  }
  k.word('1905', const Offset(50, 14.2), 4.4, k.inkOn(k.b), weight: 640, cutIn: 0.5);
  k.well(k.fitted(21, w: 75, h: 100), rim: 3.4, round: 0.4, color: down(k.a, 0.1), lit: true);
  // The slide of the plate holder has a ring to pull it.
  k.line(disc(const Offset(50, 7.4), 2.6), 1, down(k.b, 0.3));
  k.shutter(const Offset(50, 147.4), 13.4, ring: k.b, cap: down(k.a, 0.2), cupped: false);
  k.dial(BodyUse.light, const Offset(82, 145), 9.4, marks: const ['f8', '11', '16', '22', '32'], swing: 0.78);
  k.lever(BodyUse.lens, const Offset(25.4, 140), 13, pi, pull: 0.7);
  k.key(BodyUse.roll, const Offset(13, 154), w: 11, h: 7.4, round: 0.8, of: Stuff.brushed);
  k.key(BodyUse.turn, const Offset(28.2, 154), w: 11, h: 7.4, round: 0.8, of: Stuff.brushed);
  k.key(BodyUse.controls, const Offset(50, 170), w: 14, h: 7, round: 0.8, of: Stuff.brushed);
  if (k.sees(0.4)) {
    for (var i = 0; i < 150; i++) {
      final at = Offset(k.wild(4, 96), k.wild(7, 174));
      if (!k.picture.contains(at)) k.flat(disc(at, k.wild(0.08, 0.34)), BodyColours.paper.at(k.wild(0.15, 0.5)));
    }
  }
}

void ortho(Kit k) {
  final p = box(3, 5.6, 94, 169, 26);
  k.block(p, deep: 2, bevel: 2);
  k.line(box(5, 7.6, 90, 165, 24), 1.4, k.b);
  k.line(box(5, 7.6, 90, 165, 24), 0.5, up(k.b, 0.8));
  k.eyepiece(k.fitted(18, w: 76.5, h: 102), rim: 3, round: 7, metal: k.b, rubber: down(_black, 0.2));
  // The little red window with the number of the picture is the button.
  k.shutter(const Offset(50, 150), 14, ring: k.b, cap: BodyColours.lampRed, cupped: false);
  // The key that winds the film, shaped like a wing.
  k.dial(BodyUse.light, const Offset(82, 144), 9, marks: const ['T', 'B', '25', '50', '1h'], swing: 0.75);
  k.lever(BodyUse.lens, const Offset(24.6, 141), 13, pi, pull: 0.7);
  k.key(BodyUse.roll, const Offset(18, 157.4), w: 10, h: 7, of: Stuff.steel);
  k.key(BodyUse.turn, const Offset(33.6, 166.4), w: 10, h: 7, of: Stuff.steel);
  k.key(BodyUse.cameras, const Offset(66.4, 166.4), w: 10, h: 7, of: Stuff.steel);
  k.key(BodyUse.controls, const Offset(80.6, 161.6), w: 10, h: 7, of: Stuff.steel);
}

// ---- pictures at once

/// The mouth at the lower edge, with the edge of a picture in it.
void _mouth(Kit k, double y, {double x = 14, bool paper = true, Color? lip}) {
  if (lip != null)
    k.plate(box(x - 3, y - 2.6, 106 - x * 2, 7.4, 3.4), of: Stuff.satin, color: lip, high: 0.6, bevel: 0.8);
  k.hole(box(x, y, 100 - x * 2, 2.6, 1.3), color: _black, deep: 0.7);
  if (!paper) return;
  final p = box(x + 5, y + 1.2, 90 - x * 2, 5, 0.4);
  k.cast(p, high: 0.8);
  k.sweep(
    p,
    [down(BodyColours.paper, 0.35), BodyColours.paper],
    stops: const [0, 0.5],
    from: Alignment.topCenter,
    to: Alignment.bottomCenter,
  );
}

void snap(Kit k) {
  k.block(box(3, 6, 94, 168, 34), deep: 2.4, bevel: 4);
  k.plate(box(9, 18, 82, 86, 14), of: Stuff.satin, color: k.b, high: 1, bevel: 1.4);
  k.eyepiece(k.fitted(23, w: 74, h: 74), rim: 2.6, round: 8, rubber: up(k.a, 0.2));
  k.shutter(const Offset(50, 131), 17, ring: up(k.a, 0.3), cap: k.b, cupped: false);
  k.key(
    BodyUse.flash,
    const Offset(18, 116),
    w: 13,
    h: 13,
    round: 6.5,
    color: BodyColours.light,
    of: Stuff.steel,
    size: 6,
  );
  k.dial(BodyUse.light, const Offset(83, 121), 8.6, marks: const ['far', '1', 'near'], swing: 1);
  k.key(BodyUse.roll, const Offset(20, 138), w: 13, h: 9, round: 4.5);
  k.key(BodyUse.turn, const Offset(80, 142), w: 13, h: 9, round: 4.5);
  k.key(BodyUse.controls, const Offset(50, 156), w: 14, h: 6.4, round: 3.2);
  _mouth(k, 165, x: 24, paper: false);
}

void mini(Kit k) {
  final p = Path()
    ..moveTo(50, 5.6)
    ..cubicTo(88, 5.6, 97, 18, 97, 60)
    ..cubicTo(97, 98, 93, 104, 94, 128)
    ..cubicTo(95, 164, 84, 174.6, 50, 174.6)
    ..cubicTo(16, 174.6, 5, 164, 6, 128)
    ..cubicTo(7, 104, 3, 98, 3, 60)
    ..cubicTo(3, 18, 12, 5.6, 50, 5.6)
    ..close();
  k.block(p, of: Stuff.gloss, deep: 2.2, bevel: 4.4);
  k.eyepiece(k.fitted(16, w: 72, h: 96), rim: 3, round: 11, rubber: k.b);
  // The ring turns between sun and party, the button sits in it.
  k.lens(const Offset(50, 142), 17.4, [(1, Ring.gloss, k.b), (0.94, Ring.ribs, up(k.a, 0.4))], glass: 0.01, high: 1.2);
  k.shutter(const Offset(50, 142), 13, ring: k.b, cap: up(k.a, 0.15), cupped: false);
  k.dial(BodyUse.light, const Offset(82, 134), 8);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(11, 131, 15, 6.4));
  k.key(BodyUse.roll, const Offset(20, 150), w: 12, h: 8, round: 4);
  k.key(BodyUse.controls, const Offset(79.6, 152.4), w: 12, h: 8, round: 4);
  k.key(BodyUse.turn, const Offset(26, 163.4), w: 11, h: 7, round: 3.5);
  for (final (x, y, r) in [
    (74.0, 166.0, 3.0),
    (68.4, 170.4, 1.7),
    (80.0, 162.4, 1.5),
    (13.0, 20.0, 2.6),
    (10.0, 27.0, 1.5),
  ]) {
    k.ball(Offset(x, y), r, up(k.a, 0.35));
  }
}

void broad(Kit k) {
  k.block(box(3, 5.6, 94, 169, 15), deep: 2.4, bevel: 2.6);
  k.inside(k.shell!, () => k.fill(box(3, 5.6, 94, 8.4), Stuff.satin, k.b, bevel: 0.8));
  // The picture stands upright here; where it lies on the paper, the mouth is as wide as the body.
  final s = k.fitted(20, w: 68, h: 109);
  k.eyepiece(s, rim: 3, round: 3, metal: k.b);
  for (final (i, x) in [6.0, 88.4].indexed) {
    k.plate(box(x, 40, 5.6, 66, 2.8), of: Stuff.rubber, color: down(k.a, 0.2), high: 0.8);
    if (i == 0) k.lamp(const Offset(8.8, 28), 1, BodyColours.lampGreen);
  }
  k.shutter(const Offset(50, 147), 11.6, ring: k.b, cap: BodyColours.lampOrange, cupped: false);
  k.dial(BodyUse.light, const Offset(84, 141), 8.4);
  k.key(BodyUse.roll, const Offset(13, 141), w: 11, h: 8);
  k.key(BodyUse.flash, const Offset(28.6, 141), w: 11, h: 8);
  k.key(BodyUse.turn, const Offset(13, 156.4), w: 11, h: 8);
  k.key(BodyUse.controls, const Offset(28.6, 156.4), w: 11, h: 8);
  k.count(const Rect.fromLTWH(67, 153, 10, 6.4), rest: '10', glass: BodyColours.display);
  _mouth(k, 165.6, x: 9, lip: k.b);
}

void blackout(Kit k) {
  k.block(
    Path.combine(PathOperation.union, box2(8, 5.6, 84, 120, 10, 0), box2(3, 116, 94, 58.6, 5, 9)),
    deep: 2.2,
    bevel: 2.2,
    color: up(k.a, 0.03),
  );
  k.eyepiece(k.fitted(17, w: 74, h: 74), rim: 4.4, round: 1.6, rubber: down(k.a, 0.2));
  // Nothing but black: shapes tell what is what.
  k.plate(box(14, 100, 72, 11, 3), of: Stuff.gloss, color: k.a, high: 0.4, bevel: 0.7);
  k.lamp(const Offset(80, 105.4), 1.1, BodyColours.lampRed);
  k.count(const Rect.fromLTWH(19, 101.8, 11, 7.4), rest: '8', glass: down(k.b, 0.3));
  final dark = up(k.a, 0.08);
  k.bar(const Rect.fromLTWH(35, 125, 30, 26), cap: dark, of: Stuff.gloss, round: 6);
  k.dial(BodyUse.light, const Offset(82, 134), 9.4, color: dark);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(10, 130, 16, 6.6), color: k.b, ink: k.b);
  k.key(BodyUse.roll, const Offset(18, 149), w: 14, h: 9, round: 2, color: dark, ink: up(k.b, 0.35));
  k.key(BodyUse.turn, const Offset(74, 153.4), w: 11, h: 8, round: 2, color: dark, ink: up(k.b, 0.35));
  k.key(BodyUse.controls, const Offset(88.4, 153.4), w: 11, h: 8, round: 2, color: dark, ink: up(k.b, 0.35));
  k.seamLine(3, 160, 97, 160, w: 0.5);
  _mouth(k, 166, x: 20, paper: false);
}

/// The back of one that folds: the head stands above, its neck goes down into the wide base.
void _wedge(Kit k, {required Path head, required Stuff of, required Color color, Color? base}) {
  k.sweep(soft([16, 104, 84, 104, 94, 126, 6, 126], 1), [up(_black, 0.14), _black]);
  for (final d in [-1.0, 1.0]) {
    for (var i = 0; i < 6; i++) {
      k.stroke(
        Offset(50 + d * (31 - i * 1.7), 104),
        Offset(50 + d * (41 - i * 2), 124),
        0.5,
        BodyColours.light.at(0.1),
      );
    }
  }
  k.block(box2(3, 118, 94, 56.6, 4, 8), of: of, color: base ?? color, deep: 2, bevel: 1.8);
  k.cast(head, high: 1.6);
  k.block(head, of: of, color: color, deep: 1.8, bevel: 2);
}

void six(Kit k) {
  _wedge(k, head: box2(8, 5, 84, 104, 9, 4), of: k.stuff, color: k.a);
  k.eyepiece(k.fitted(17.6, w: 74, h: 74), rim: 3.4, round: 2);
  for (final p in [box(8, 98, 84, 4), box(3, 158.4, 94, 4)]) {
    k.sweep(p, [up(k.b, 0.35), k.b, down(k.b, 0.3)], from: Alignment.topLeft, to: Alignment.bottomRight);
  }
  // A cake on the last page: six pictures, six candles.
  for (var i = 0; i < 6; i++) {
    final x = 36.0 + i * 5.6;
    k.plate(
      box(x - 0.9, 7.6, 1.8, 5, 0.4),
      of: Stuff.gloss,
      color: i.isEven ? k.b : BodyColours.bone,
      high: 0.3,
      bevel: 0.3,
    );
    k.glow(Offset(x, 6.6), 2.6, BodyColours.lampYellow, strength: 0.8);
    k.flat(oval(Rect.fromCenter(center: Offset(x, 6.4), width: 1.1, height: 1.9)), BodyColours.lampYellow);
  }
  k.shutter(const Offset(50, 140), 13.6, ring: up(k.a, 0.2), cap: BodyColours.bone, cupped: false);
  k.dial(BodyUse.light, const Offset(82, 132), 8.4, color: up(k.a, 0.12), point: k.b);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(10.6, 130.6, 15, 6.4), color: k.b);
  k.key(BodyUse.roll, const Offset(17, 149), w: 13, h: 8, color: up(k.a, 0.12), ink: k.b);
  k.key(BodyUse.turn, const Offset(74, 149.4), w: 10, h: 8, color: up(k.a, 0.12), ink: k.b);
  k.key(BodyUse.controls, const Offset(88.4, 149.4), w: 10, h: 8, color: up(k.a, 0.12), ink: k.b);
  _mouth(k, 166, x: 14);
}

void cream(Kit k) {
  _wedge(k, head: box2(8, 5, 84, 104, 26, 4), of: k.stuff, color: k.a);
  k.stitches(box2(10.8, 7.8, 78.4, 98.4, 23, 2), up(k.a, 0.6));
  k.eyepiece(k.fitted(22.6, w: 71, h: 71), rim: 3, round: 6, metal: k.b);
  k.fill(box2(3, 118, 94, 7, 4, 0), Stuff.brushed, k.b, bevel: 0.6);
  k.stitches(flow([6, 171.4, 50, 171.8, 94, 171.4]), up(k.a, 0.6));
  k.shutter(const Offset(50, 143), 14, ring: k.b, cap: BodyColours.bone, cupped: false);
  k.dial(BodyUse.light, const Offset(82, 138), 9, color: _brass);
  k.dial(BodyUse.lens, const Offset(18, 138), 9, color: _brass, marks: const ['.5', '1', '2', '5', '8']);
  k.key(BodyUse.roll, const Offset(13, 157), w: 11, h: 7, color: k.b, of: Stuff.brushed);
  k.key(BodyUse.cameras, const Offset(28.6, 157.6), w: 11, h: 7, color: k.b, of: Stuff.brushed);
  k.key(BodyUse.turn, const Offset(71.4, 157.6), w: 11, h: 7, color: k.b, of: Stuff.brushed);
  k.key(BodyUse.controls, const Offset(87, 157), w: 11, h: 7, color: k.b, of: Stuff.brushed);
  _mouth(k, 165, x: 16, lip: k.b);
}

void burnt(Kit k) {
  _wedge(k, head: box2(8, 5, 84, 104, 5, 3), of: k.stuff, color: up(k.a, 0.06), base: k.a);
  k.plate(box(11, 8, 78, 90, 3), of: Stuff.plastic, color: k.b, high: 0.4, bevel: 0.8);
  k.eyepiece(k.fitted(14.6, w: 71, h: 71), rim: 2.6, round: 1.6, rubber: down(k.a, 0.5));
  k.shutter(const Offset(50, 142), 14, ring: down(k.a, 0.3), cap: k.b, cupped: false);
  k.dial(BodyUse.light, const Offset(82, 134), 9, color: up(k.a, 0.1), point: k.b);
  k.key(BodyUse.cameras, const Offset(17, 132), w: 14, h: 9, round: 1.6);
  k.key(BodyUse.roll, const Offset(17, 150), w: 14, h: 9, round: 1.6);
  k.key(BodyUse.turn, const Offset(73.4, 153.6), w: 10, h: 8, round: 1.6);
  k.key(BodyUse.controls, const Offset(88.4, 153.6), w: 10, h: 8, round: 1.6);
  _mouth(k, 165.6, x: 14);
  // Where it lay in the sun the plastic is brown, and it has cracked right through.
  k.inside(k.shell!, () {
    for (final (x, y, r) in [(12.0, 100.0, 20.0), (88.0, 12.0, 16.0)]) {
      k.line(disc(Offset(x, y), r * 0.2), r * 0.7, BodyColours.film.at(0.14), blur: r * 0.24);
    }
  });
  void crack(List<double> xy) {
    final p = Path()..moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      p.lineTo(xy[i], xy[i + 1]);
    }
    k.line(p.shift(const Offset(0.35, 0.4)), 0.5, BodyColours.light.at(0.45));
    k.line(p, 0.7, BodyColours.deep.at(0.9));
  }

  crack([92, 86, 88.6, 91, 90, 95, 82, 99, 80, 105, 74, 109]);
  crack([90, 95, 92, 101]);
  crack([3, 120, 9, 123, 10, 126]);
  crack([97, 160, 92, 163, 94, 167, 88, 170, 89, 174]);
}

void peel(Kit k) {
  k.block(box(3, 5.6, 90, 169, 6), deep: 2.2, bevel: 1.8);
  // The paper tabs look out at the side: first the white one, then the yellow one.
  k.plate(
    soft([90, 30, 97, 29, 99.4, 35, 97, 41, 90, 40], 1),
    of: Stuff.card,
    color: BodyColours.paper,
    high: 0.8,
    bevel: 0.3,
  );
  k.plate(
    soft([90, 50, 97, 49, 99.4, 55, 97, 61, 90, 60], 1),
    of: Stuff.card,
    color: BodyColours.lampYellow,
    high: 0.8,
    bevel: 0.3,
  );
  k.fill(box(87.6, 22, 4, 48, 1.4), Stuff.steel, k.b, bevel: 0.6, upright: true);
  k.eyepiece(k.fitted(15.4, w: 75, h: 93.75, x: 47), rim: 3, round: 1.6, metal: k.b);
  k.plate(box(6.4, 119, 83.2, 51.6, 4), of: Stuff.leather, color: _black, high: 0.3, bevel: 0.7);
  k.shutter(const Offset(48, 143), 14.4, ring: k.b, cap: BodyColours.lampRed, cupped: false);
  // One sets the seconds to wait, then the picture is peeled off.
  k.dial(BodyUse.light, const Offset(77.6, 137), 10, marks: const ['15', '30', '60', '90', '2m'], swing: 0.78);
  k.lever(BodyUse.lens, const Offset(24.6, 131), 12, pi, color: k.b, pull: -0.7, tip: BodyColours.lampYellow);
  k.key(BodyUse.roll, const Offset(17, 146), w: 12, h: 8, of: Stuff.steel);
  k.key(BodyUse.cameras, const Offset(24, 161.6), w: 12, h: 8, of: Stuff.steel);
  k.key(BodyUse.turn, const Offset(66, 161.6), w: 11, h: 8, of: Stuff.steel);
  k.key(BodyUse.controls, const Offset(81, 158), w: 11, h: 8, of: Stuff.steel);
}
