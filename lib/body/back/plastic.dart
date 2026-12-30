import 'package:yf_kit/yf_kit.dart' show PhFill;

import '../kit.dart';
import 'controls.dart';

const _black = BodyColours.black, _chrome = BodyColours.chrome;

/// The black core of a camera for one film with its paper around it.
Path _wrapped(Kit k, {double top = 12, double bottom = 168, Color? core, double r = 2}) {
  k.block(box(4, 5.6, 92, 169, 8), of: Stuff.plastic, color: core ?? _black, deep: 2.4, bevel: 1.6);
  final p = box(2.4, top, 95.2, bottom - top, r);
  k.cast(p, high: 0.8);
  k.fill(p, k.stuff, k.a, bevel: 0.6);
  return p;
}

/// A round hole in the paper with a key of plastic in it.
void _stick(Kit k, BodyUse use, Offset at, Color color, {double r = 6}) {
  k.hole(disc(at, r + 1), color: _black, deep: 0.7);
  k.key(use, at, w: r * 2, h: r * 2, round: r, color: color, of: Stuff.plastic, size: r * 0.95, high: 0.7);
}

void sunday(Kit k) {
  final p = _wrapped(k);
  k.inside(p, () {
    const at = Offset(50, 152);
    for (var i = 0; i < 28; i++) {
      final a = i * 2 * pi / 28;
      k.flat(
        poly([
          at.dx,
          at.dy,
          at.dx + cos(a - 0.055) * 200,
          at.dy + sin(a - 0.055) * 200,
          at.dx + cos(a + 0.055) * 200,
          at.dy + sin(a + 0.055) * 200,
        ]),
        up(k.a, 0.42).at(0.75),
      );
    }
    k.flat(disc(at, 21.6), k.a);
    k.flat(disc(at, 19.4), k.b);
  });
  k.eyepiece(k.fitted(16.4, w: 78, h: 104), rim: 2.6, round: 1.6, rubber: _black);
  // The sun is the button.
  k.shutter(const Offset(50, 152), 14, ring: k.a, cap: k.b, cupped: false);
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(76, 129.6, 19, 6), up(_black, 0.3), sign: false);
  k.count(const Rect.fromLTWH(8, 128.6, 11, 8), rest: '27');
  _stick(k, BodyUse.roll, const Offset(15, 157), k.b);
  _stick(k, BodyUse.controls, const Offset(85, 157), k.b);
  _stick(k, BodyUse.turn, const Offset(29.4, 165.6), k.b, r: 4.8);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(22, 141.4, 11, 5), color: k.b, ink: k.b);
}

void party(Kit k) {
  final p = _wrapped(k);
  k.inside(p, () {
    k.sweep(poly([0, 134, 100, 118, 100, 160, 0, 176]), [up(k.b, 0.4), k.b, down(k.b, 0.1)]);
    final colours = [BodyColours.lampYellow, BodyColours.rose, BodyColours.lampBlue, BodyColours.lampOrange, k.b];
    for (var i = 0; i < 130; i++) {
      final at = Offset(k.wild(2, 98), k.wild(12, 168));
      k.turned(
        at,
        k.wild(0, 3),
        () => k.flat(i % 3 == 0 ? disc(Offset.zero, 0.9) : box(-1.2, -0.5, 2.4, 1, 0.3), colours[i % 5]),
      );
    }
  });
  k.eyepiece(k.fitted(16.4, w: 78, h: 104), rim: 2.6, round: 4, rubber: _black);
  k.shutter(const Offset(50, 151), 13.6, ring: _black, cap: BodyColours.lampRed, cupped: false);
  // The switch for the flash is the largest thing beside it.
  k.toggle(
    BodyUse.flash,
    const Rect.fromLTWH(68, 146, 24, 9),
    color: BodyColours.lampOrange,
    on: BodyColours.lampYellow,
    ink: k.a,
  );
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(8, 131.4, 20, 6), up(_black, 0.3), sign: false);
  _stick(k, BodyUse.roll, const Offset(15, 152), k.a);
  _stick(k, BodyUse.turn, const Offset(31, 165.4), k.a, r: 5);
  _stick(k, BodyUse.controls, const Offset(70, 166.4), k.a, r: 5);
}

void expired(Kit k) {
  k.block(box(4, 5.6, 92, 169, 8), of: Stuff.plastic, color: up(_black, 0.12), deep: 2.4, bevel: 1.6);
  final paper = poly([
    2.4,
    12,
    97.6,
    12,
    97.6,
    134,
    95,
    137,
    96,
    141,
    91,
    144,
    90,
    149,
    86,
    151,
    85,
    156,
    79,
    158,
    78,
    163,
    73,
    164,
    71,
    168,
    2.4,
    168,
  ]);
  k.cast(paper, high: 1.2);
  k.flat(paper.shift(const Offset(0.9, 0.9)), BodyColours.paper);
  k.fill(paper, k.stuff, k.a, bevel: 0.5);
  k.inside(paper, () {
    for (var i = 0; i < 4; i++) {
      k.flat(
        poly([0, 122 + i * 6, 100, 104 + i * 6, 100, 107.6 + i * 6, 0, 125.6 + i * 6]),
        mix([k.b, BodyColours.lampOrange, BodyColours.rose, BodyColours.cyan][i], k.a, 0.45),
      );
    }
    k.sweep(Path()..addRect(const Rect.fromLTWH(2, 12, 96, 156)), [k.b.at(0.5), k.b.at(0.1), k.b.at(0), k.b.at(0.35)]);
    if (k.sees(0.3)) {
      for (var i = 0; i < 50; i++) {
        final a = Offset(k.wild(2, 98), k.wild(12, 168));
        k.stroke(a, a + Offset(k.wild(-6, 6), k.wild(-3, 3)), 0.22, BodyColours.paper.at(0.5));
      }
    }
  });
  k.eyepiece(k.fitted(16.4, w: 78, h: 104), rim: 2.6, round: 1.6, rubber: up(_black, 0.08));
  k.shutter(const Offset(50, 149), 13.4, ring: up(_black, 0.2), cap: k.b, cupped: false);
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(48, 167.4, 17, 4.6), up(_black, 0.34), sign: false);
  _stick(k, BodyUse.roll, const Offset(13.6, 137), k.b);
  _stick(k, BodyUse.turn, const Offset(75.6, 136), k.b, r: 5);
  _stick(k, BodyUse.controls, const Offset(30, 160), k.b, r: 5);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(82, 158, 13, 5), color: k.b, ink: k.b, sign: false);
  // Where the date stands that nobody looked at.
  k.turned(const Offset(16, 154), -0.12, () {
    k.plate(box(-9, -4, 18, 8, 0.6), of: Stuff.card, color: BodyColours.paper, high: 0.6, bevel: 0.3);
    k.word('03 / 1998', Offset.zero, 3.4, BodyColours.lampRed, weight: 760, width: 78);
  });
}

void splash(Kit k) {
  // The camera of paper inside its case of clear plastic.
  k.flat(box(3, 6, 94, 169, 16), down(k.a, 0.55).at(0.85));
  k.plate(box(8.4, 12, 83.2, 120, 5), of: Stuff.card, color: k.a, high: 0.8, bevel: 0.4);
  k.inside(box(3, 6, 94, 169, 16), () {
    for (var y = 0; y < 4; y++) {
      final p = Path()..moveTo(-6, 139.0 + y * 7);
      for (var i = 0; i < 9; i++) {
        p.relativeQuadraticBezierTo(7, i.isEven ? -5 : 5, 14, 0);
      }
      k.line(p, 1.6, BodyColours.light.at(0.4 - y * 0.08));
    }
  });
  k.eyepiece(k.fitted(17, w: 76, h: 101), rim: 2.4, round: 3, rubber: k.b);
  k.fill(cut(box(3, 6, 94, 169, 16), box(8.4, 12, 83.2, 112, 6)), k.stuff, k.a, bevel: 1.8);
  k.line(box(6.4, 9.4, 87.2, 162.2, 13), 0.9, BodyColours.light.at(0.4));
  for (final y in [24.0, 104.0]) {
    for (final x in [3.4, 96.6]) {
      k.plate(box(x - 3, y, 6, 15, 2), of: Stuff.gloss, color: k.b, high: 1);
    }
  }
  k.shutter(const Offset(50, 148), 14, ring: k.b, cap: up(k.b, 0.1), cupped: false);
  // The big lever, for hands in gloves: it brings the next lens.
  k.lever(BodyUse.lens, const Offset(18, 167), 22, 0, w: 7, tip: BodyColours.lampRed, pull: -0.5);
  k.dial(BodyUse.light, const Offset(82, 145.4), 9);
  k.key(BodyUse.roll, const Offset(18, 141), w: 14, h: 11, round: 5);
  k.key(BodyUse.controls, const Offset(85, 164.6), w: 11, h: 9, round: 4.4);
  k.key(BodyUse.turn, const Offset(69, 165), w: 11, h: 9, round: 4.4);
}

void pinhole(Kit k) {
  k.block(box(3.4, 5.6, 93.2, 169, 2.6), deep: 2.4, bevel: 1.6, upright: true);
  for (var i = 0; i < 14; i++) {
    if (i.isOdd) continue;
    for (final x in [3.4, 91.6]) {
      k.fill(box(x, 5.6 + i * 169 / 14, 5, 169 / 14, 0.3), k.stuff, down(k.a, 0.24), bevel: 0.4, shine: false);
    }
  }
  final s = k.fitted(18, w: 75, h: 100);
  k.plate(
    box(s.left - 4.6, s.top - 4.6, s.width + 9.2, s.height + 9.2, 2),
    of: Stuff.brushed,
    color: BodyColours.brass,
    high: 1,
    upright: true,
  );
  for (final (x, y) in [
    (s.left - 2.4, s.top - 2.4),
    (s.right + 2.4, s.top - 2.4),
    (s.left - 2.4, s.bottom + 2.4),
    (s.right + 2.4, s.bottom + 2.4),
  ]) {
    k.screw(Offset(x, y), 1.1, color: BodyColours.brass, angle: x + y);
  }
  k.line(box(s.left - 0.4, s.top - 0.4, s.width + 0.8, s.height + 0.8, 0.8), 0.7, BodyColours.deep);
  k.place(s, round: 0.6, lit: true);
  // The shutter is a small board on a pin.
  k.bar(const Rect.fromLTWH(38, 137, 24, 29), cap: down(k.a, 0.3), of: Stuff.wood, round: 1.6, sign: PhFill.circle);
  k.dial(
    BodyUse.light,
    const Offset(18, 146),
    9.4,
    color: BodyColours.brass,
    marks: const ['1s', '4s', '15', '1m', '4m'],
  );
  k.lever(BodyUse.lens, const Offset(76, 143), 13, 0.05, color: BodyColours.brass, w: 4.4);
  k.key(BodyUse.roll, const Offset(16, 165), w: 11, h: 8, round: 1.6, color: BodyColours.brass, of: Stuff.brushed);
  k.key(BodyUse.turn, const Offset(72, 163), w: 11, h: 8, round: 1.6, color: BodyColours.brass, of: Stuff.brushed);
  k.key(
    BodyUse.controls,
    const Offset(86.4, 163),
    w: 11,
    h: 8,
    round: 1.6,
    color: BodyColours.brass,
    of: Stuff.brushed,
  );
}

/// The plain back of a toy: a light plastic door with its latch.
void _door(Kit k, {double r = 8, Color? color, Stuff? of}) {
  k.block(box(3, 5.6, 94, 169, r), color: color, of: of, deep: 2.4, bevel: 2);
  k.seam(box(6, 8.8, 88, 162.6, r - 2), w: 0.45);
}

void plum(Kit k) {
  k.hasBoth = k.flashes;
  _door(k, r: 6);
  k.plate(box(8, 11, 84, 158, 4), of: Stuff.leather, color: k.a, high: 0.2, bevel: 0.6);
  // The square picture leaves room above for the wheel of coloured glass.
  const wheel = Offset(76, 25);
  k.dial(BodyUse.light, wheel, 11, color: up(k.a, 0.1), marks: const ['-1', '0', '1']);
  for (final (i, colour) in [
    BodyColours.lampRed,
    BodyColours.lampYellow,
    BodyColours.lampBlue,
    BodyColours.lampGreen,
  ].indexed) {
    k.lamp(Offset(16.4 + i * 9, 32.6), 2.6, colour);
  }
  k.toggle(BodyUse.flash, const Rect.fromLTWH(15, 20, 24, 6.6), places: 3);
  k.eyepiece(k.fitted(44, w: 78, h: 78), rim: 3, round: 2, rubber: up(k.a, 0.03));
  k.line(box(6.6, 39.6, 86.8, 86.8, 6), 0.7, k.b);
  k.shutter(const Offset(50, 150), 14.6, ring: up(k.a, 0.2), cap: k.b, cupped: false);
  k.key(BodyUse.roll, const Offset(19, 143), w: 14, h: 9);
  k.key(BodyUse.cameras, const Offset(19, 160), w: 14, h: 9, color: up(k.a, 0.1));
  k.key(BodyUse.turn, const Offset(81, 143), w: 14, h: 9, color: up(k.a, 0.1));
  k.key(BodyUse.controls, const Offset(81, 160), w: 14, h: 9);
}

void biscuit(Kit k) {
  // A long biscuit with a waved edge, and cream around the picture.
  final p = Path();
  const n = 520;
  final rim = box(4.4, 7.4, 91.2, 165.4, 30).computeMetrics().first;
  for (var i = 0; i <= n; i++) {
    final t = rim.getTangentForOffset(rim.length * (i % n) / n)!;
    final o = t.position + Offset(t.vector.dy, -t.vector.dx) * (1.1 * cos(i * 2 * pi * 62 / n));
    i == 0 ? p.moveTo(o.dx, o.dy) : p.lineTo(o.dx, o.dy);
  }
  p.close();
  k.block(p, deep: 2, bevel: 3);
  k.inside(p, () {
    k.line(p, 9, down(k.a, 0.45).at(0.5), blur: 3);
    for (var i = 0; i < 420; i++) {
      k.flat(
        oval(
          Rect.fromCenter(
            center: Offset(k.wild(4, 96), k.wild(8, 172)),
            width: k.wild(0.4, 1.5),
            height: k.wild(0.3, 1),
          ),
        ),
        (i.isEven ? down(k.a, 0.5) : up(k.a, 0.35)).at(0.28),
      );
    }
  });
  final s = k.fitted(19, w: 72, h: 96);
  k.plate(
    box(s.left - 5, s.top - 5, s.width + 10, s.height + 10, 13),
    of: Stuff.gloss,
    color: k.b,
    high: 1.4,
    bevel: 2,
    shine: false,
  );
  k.line(box(s.left - 0.8, s.top - 0.8, s.width + 1.6, s.height + 1.6, 8), 1.6, down(k.a, 0.7));
  k.place(s, round: 7.4, lit: true);
  // One button. Everything else is a hole in the biscuit.
  k.shutter(const Offset(50, 145), 14.4, ring: k.b, cap: BodyColours.lampRed, cupped: false);
  for (final (use, x, y) in [
    (BodyUse.flash, 18.0, 134.0),
    (BodyUse.roll, 22.0, 153.0),
    (BodyUse.turn, 78.0, 153.0),
    (BodyUse.controls, 82.0, 134.0),
  ]) {
    k.key(use, Offset(x, y), w: 11, h: 11, round: 5.5, color: down(k.a, 0.55), of: Stuff.gloss, size: 5.2);
  }
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(41, 166, 18, 3.4), down(k.a, 0.3), sign: false);
}

void leaky(Kit k) {
  _door(k);
  k.fill(box(3, 5.6, 94, 9, 6), Stuff.plastic, k.b, bevel: 0.6);
  k.eyepiece(k.fitted(18, w: 76.5, h: 102), rim: 3, round: 1.6);
  k.shutter(const Offset(50, 151), 13.6, ring: _chrome, cap: k.b);
  k.dial(BodyUse.light, const Offset(82, 143), 9);
  k.key(BodyUse.roll, const Offset(26, 164), w: 12, h: 8);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(20, 140, 14, 6));
  k.key(BodyUse.turn, const Offset(74, 165), w: 10, h: 8);
  k.key(BodyUse.controls, const Offset(89, 165), w: 10, h: 8);
  // The hinge on the left lets the light in, whatever one does.
  for (final y in [30.0, 88.0, 146.0]) {
    k.glow(Offset(3, y + 10), 9, BodyColours.lampOrange, strength: 0.5);
  }
  k.barrel(const Rect.fromLTWH(2, 24, 4, 120), k.b, cuts: 5);
  k.tape(const Offset(4, 40), 12, 7, -0.2);
  k.tape(const Offset(5, 72), 13, 7, 0.16);
  k.tape(const Offset(4, 106), 12, 7, -0.1);
  k.tape(const Offset(8, 134), 17, 6.6, 0.3);
}

void holes(Kit k) {
  k.block(box(3, 5.6, 94, 169, 7), of: Stuff.brushed, deep: 2.4, bevel: 1.8, upright: true);
  // The back is open, the film runs beside the window from top to bottom, holes and all.
  final gate = box(7.4, 10.6, 85.2, 126, 2);
  k.hole(gate, color: k.b, deep: 1.6);
  k.inside(gate, () {
    k.sweep(box(9.6, 6, 80.8, 140), [up(BodyColours.film, 0.24), BodyColours.film, down(BodyColours.film, 0.45)]);
    for (var i = 0; i < 19; i++) {
      for (final x in [11.0, 86.0]) {
        final q = box(x, 12.6 + i * 6.8, 3, 3.6, 0.7);
        k.flat(q, BodyColours.deep);
        k.line(q.shift(const Offset(0.1, 0.14)), 0.2, BodyColours.light.at(0.4));
      }
    }
  });
  k.edge(gate, 1.6, sunk: true, dark: 0.8, light: 0.2);
  final s = k.fitted(13.6, w: 68, h: 119);
  k.line(box(s.left - 0.4, s.top - 0.4, s.width + 0.8, s.height + 0.8, 0.6), 0.8, BodyColours.deep);
  k.place(s, round: 0.6, lit: true);
  k.shutter(const Offset(50, 156), 13, ring: _chrome, cap: _chrome);
  k.lever(BodyUse.lens, const Offset(76, 146), 13, 0.1, color: _chrome, w: 5, tip: k.b);
  k.dial(BodyUse.light, const Offset(17.6, 151), 8.8);
  k.key(BodyUse.roll, const Offset(27.6, 166.6), w: 10, h: 7);
  k.key(BodyUse.turn, const Offset(72, 166), w: 10, h: 8);
  k.key(BodyUse.controls, const Offset(88, 166), w: 10, h: 8);
}

void ember(Kit k) {
  final body = box2(3, 5.6, 94, 169, 34, 12);
  k.block(body, color: mix(k.a, k.b, 0.16), deep: 2.4, bevel: 2.6);
  k.inside(body, () {
    k.sweep(
      body,
      [k.b.at(0), k.b.at(0.06), k.b.at(0.9)],
      stops: const [0, 0.55, 1],
      from: Alignment.topCenter,
      to: Alignment.bottomCenter,
    );
    k.glow(const Offset(50, 170), 60, k.b, strength: 0.7);
  });
  k.edge(body, 1.8, light: 0.3);
  k.eyepiece(k.fitted(21, w: 75, h: 100), rim: 3, round: 12, rubber: down(k.a, 0.7));
  // The coal in the middle glows.
  k.glow(const Offset(50, 150), 27, BodyColours.lampYellow, strength: 0.6);
  k.shutter(const Offset(50, 148), 13.8, ring: k.b, cap: mix(k.a, BodyColours.lampOrange, 0.35), cupped: false);
  for (final d in [-1.0, 1.0]) {
    for (var i = 0; i < 4; i++) {
      final p = box(50 + d * (22 + i * 3.6) - 0.8, 160.4 - i * 0.6, 1.6, 10, 0.8);
      k.hole(p, color: up(k.b, 0.25), deep: 0.5);
    }
  }
  final dark = down(k.a, 0.62);
  k.key(BodyUse.roll, const Offset(16, 134), w: 12, h: 9, round: 4.5, color: dark);
  k.key(BodyUse.cameras, const Offset(22, 150), w: 12, h: 9, round: 4.5, color: dark);
  k.key(BodyUse.turn, const Offset(78, 150), w: 12, h: 9, round: 4.5, color: dark);
  k.key(BodyUse.controls, const Offset(84, 134), w: 12, h: 9, round: 4.5, color: dark);
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(41, 168, 18, 3.4), k.b, sign: false);
}

void ink(Kit k) {
  _door(k, r: 5);
  k.eyepiece(k.fitted(13.6, w: 81, h: 108), rim: 3, round: 1.4, rubber: k.b);
  k.sweep(box(3, 128.6, 94, 2.4), [up(k.b, 0.24), k.b]);
  k.shutter(const Offset(50, 153), 14, ring: k.b, cap: k.a, cupped: false);
  k.dial(BodyUse.light, const Offset(82, 145.6), 9.4);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(9, 141.4, 16, 6.4));
  k.key(BodyUse.roll, const Offset(14, 162), w: 11, h: 8, round: 1.6);
  k.key(BodyUse.controls, const Offset(29, 162.6), w: 11, h: 8, round: 1.6);
  k.key(BodyUse.turn, const Offset(72, 164), w: 10, h: 8, round: 1.6);
  if (k.own) return;
  k.turned(const Offset(88.6, 164), -0.1, () {
    k.line(box(-7, -4, 14, 8, 1), 0.6, k.b.at(0.85));
    k.word('No 0417', Offset.zero, 3.2, k.b.at(0.9), weight: 800, width: 76);
  });
  for (final (x, y, r) in [(35.0, 135.4, 1.3), (33.0, 138.0, 0.6), (66.0, 170.4, 0.8)]) {
    k.flat(disc(Offset(x, y), r), k.b.at(0.9));
  }
}

void bubble(Kit k) {
  k.block(box(3, 5.6, 94, 169, 17), deep: 2.4, bevel: 2.4);
  k.fill(box(3, 126, 94, 5), Stuff.gloss, k.b, bevel: 0.4);
  // A round window, as round as what it sees; the picture itself stays square.
  k.lens(
    const Offset(50, 67),
    46,
    [(1, Ring.knurl, up(k.a, 0.06)), (0.955, Ring.paint, k.b), (0.925, Ring.cup, k.a)],
    glass: 0.01,
    high: 2.4,
  );
  k.flat(disc(const Offset(50, 67), 41), BodyColours.deep);
  k.place(k.fitted(67 - 39.4, w: 78.8, h: 78.8), round: 39.4, lit: true);
  k.around('round picture   180 degrees', const Offset(50, 67), 41, 2.2, k.b);
  k.shutter(const Offset(50, 153), 14, ring: k.b, cap: up(k.a, 0.12), cupped: false);
  k.dial(BodyUse.light, const Offset(82, 148), 9.4);
  k.toggle(BodyUse.flash, const Rect.fromLTWH(10, 144, 17, 6.6));
  k.key(BodyUse.roll, const Offset(20, 163.4), w: 13, h: 8, round: 4);
  k.key(BodyUse.turn, const Offset(70.6, 165.6), w: 10, h: 7, round: 3.5);
  k.key(BodyUse.controls, const Offset(85.4, 165.8), w: 10, h: 7, round: 3.5);
}

void sampler(Kit k) {
  final shell = box(3, 5.6, 94, 169, 14);
  k.flat(shell, down(k.a, 0.62).at(0.88));
  k.inside(shell, () {
    k.plate(box(6, 124, 27, 47, 1.4), of: Stuff.matte, color: BodyColours.board, high: 0.8);
    if (k.sees(0.3)) {
      for (var i = 0; i < 14; i++) {
        final x = 10.0 + (i * 11) % 19;
        k.stroke(Offset(7.6, 127 + i * 3.1), Offset(x, 127 + i * 3.1), 0.4, BodyColours.brass);
        k.rivet(Offset(x, 127 + i * 3.1), 0.7, BodyColours.brass);
      }
    }
    k.gear(const Offset(83, 134), 12, BodyColours.brass, 20);
    k.gear(const Offset(70, 166), 9.4, BodyColours.steel, 16);
    k.gear(const Offset(90, 160), 11, k.b, 18);
    final spring = Path()..moveTo(36, 131);
    for (var i = 0; i < 20; i++) {
      spring.relativeLineTo(1.6, i.isEven ? -4 : 4);
    }
    k.line(spring, 0.8, _chrome);
  });
  k.fill(shell, k.stuff, k.a, bevel: 2);
  final s = k.fitted(13.6, w: 78, h: 104);
  k.screen(s, rim: 3, round: 2);
  // Four corners in the colours of the four lenses.
  k.ticks(s, k.b, long: 9);
  k.shutter(const Offset(50, 149), 14, ring: _chrome, cap: k.b, cupped: false);
  for (final (i, (use, x, y)) in [
    (BodyUse.cameras, 18.0, 137.0),
    (BodyUse.roll, 22.0, 160.0),
    (BodyUse.turn, 78.0, 160.0),
    (BodyUse.controls, 82.0, 137.0),
  ].indexed) {
    k.key(
      use,
      Offset(x, y),
      w: 13,
      h: 13,
      round: 6.5,
      size: 6,
      color: [k.b, BodyColours.lampYellow, BodyColours.lampGreen, BodyColours.lampBlue][i],
    );
  }
  k.thumbWheel(BodyUse.light, const Rect.fromLTWH(41, 168.6, 18, 3.4), k.b, sign: false);
  for (final (x, y) in [(8.0, 11.0), (92.0, 11.0), (8.0, 169.6), (92.0, 169.6)]) {
    k.screw(Offset(x, y), 1.6, angle: x * y);
  }
}
