import '../kit.dart';

const _black = BodyColours.black, _chrome = BodyColours.chrome, _brass = BodyColours.brass;

/// A lens for film cameras: a mount, a ring to turn, a line of colour, words, much glass.
void filmLens(
  Kit k,
  Offset at,
  double r, {
  Color? mount,
  Color barrel = _black,
  Color? line,
  Ring grip = Ring.ribs,
  String words = '50 mm  1:1.8',
  double glass = 0.6,
  Color one = BodyColours.violet,
  Color two = BodyColours.amber,
}) => k.lens(
  at,
  r,
  [
    (1, Ring.metal, mount ?? _chrome),
    (0.93, Ring.black, barrel),
    (0.9, grip, barrel),
    (0.79, Ring.metal, line ?? up(barrel, 0.35)), //
    (0.765, Ring.words, barrel), (0.63, Ring.metal, down(barrel, 0.2)),
  ],
  glass: glass,
  one: one,
  two: two,
  words: words,
  wordsAt: 0.695,
  wordSize: r * 0.105,
  wordColor: k.inkOn(barrel),
  high: 2.8,
);

/// A camera with a mirror: top with a prism, skin around the body, bottom plate. [prism] is its outline.
void _mirror(
  Kit k, {
  required Color metal,
  Stuff? top,
  List<double> prism = const [40, 26, 47, 9, 73, 9, 80, 26],
  double soft_ = 3,
  Color? skin,
  bool lever = true,
  bool out = false,
  Stuff? hide,
  void Function()? straps,
}) {
  final m = top ?? Stuff.satin;
  k.ground(60, 78, 104);
  straps?.call();
  // From left to right as we see it: the lever and the shutter, the dial of times, the prism, the crank for the film.
  if (lever) k.winder(24, 21.4, 17, metal, out: out);
  k.knob(19.6, 21, 13, 4, metal);
  k.knob(19.6, 17.2, 6, 1.8, up(metal, 0.2), knurled: false);
  k.knob(33.6, 21, 9, 3, metal);
  k.knob(98, 21, 14, 4.2, metal);
  k.knob(98, 16.8, 9, 1.4, metal, knurled: false);
  final hump = soft(prism, soft_);
  k.cast(hump, high: 0.6);
  k.fill(hump, m, up(metal, 0.04), bevel: 1.5);
  k.block(box2(7, 22, 106, 54, 6, 5), of: m, color: metal, deep: 1.6, bevel: 1.4);
  k.fill(
    soft([
      ...prism.sublist(0, 2),
      prism[2] + 3,
      prism[3] + 11,
      prism[4] - 3,
      prism[5] + 11,
      ...prism.sublist(6),
      prism[6],
      33,
      prism[0],
      33,
    ], 2),
    m,
    metal,
    bevel: 0.6,
  );
  final wrap = box(7, 33, 106, 37.6, 0.8);
  k.fill(wrap, hide ?? k.stuff, skin ?? k.a, bevel: 0.6);
  k.seamLine(7.3, 33, 112.5, 33, w: 0.4);
  k.seamLine(7.3, 70.6, 112.5, 70.6, w: 0.4);
  k.lug(const Offset(6.6, 28), color: metal);
  k.lug(const Offset(113.4, 28), color: metal);
}

/// The lever of the self timer.
void _timer(Kit k, Offset at, Color metal, {Color? dot}) {
  k.plate(
    box(at.dx - 1.7, at.dy - 1, 3.4, 11, 1.6),
    of: Stuff.steel,
    color: metal,
    high: 0.9,
    bevel: 0.4,
    upright: true,
  );
  k.screw(at, 2.6, color: metal, angle: 1.2);
  if (dot != null) k.rivet(at + const Offset(0, 7.6), 0.9, dot);
}

void marigold(Kit k) {
  _mirror(k, metal: k.b);
  // The flower of its name, cut into the prism.
  const at = Offset(60, 18.4);
  for (var i = 0; i < 10; i++) {
    k.turned(at, i * pi / 5, () => k.flat(oval(const Rect.fromLTWH(1.2, -0.95, 3.6, 1.9)), BodyColours.lampOrange));
  }
  k.rivet(at, 1.5, BodyColours.lampYellow);
  _timer(k, const Offset(28.6, 44), k.b, dot: BodyColours.lampOrange);
  filmLens(
    k,
    const Offset(60, 51),
    25.6,
    line: BodyColours.lampOrange,
    one: BodyColours.amber,
    two: BodyColours.violet,
    words: 'gold coated  50 mm  1:1.8',
  );
  k.word('1/1000', const Offset(98, 28.4), 2.6, k.inkOn(k.b), cutIn: 0.6);
}

void linen(Kit k) {
  _mirror(
    k,
    metal: k.b,
    prism: const [42, 26, 45, 11, 75, 11, 78, 26],
    soft_: 7,
    // Woven linen for the strap, sewn at the ends. It runs behind the camera.
    straps: () {
      final linen = down(k.a, 0.06);
      k.cord(flow([6.6, 29, 1.8, 42, 3.4, 60, 16, 74]), 4.4, linen, flatStrap: true, stitched: true);
      k.cord(flow([113.4, 29, 118.2, 42, 116.6, 60, 104, 74]), 4.4, linen, flatStrap: true, stitched: true);
    },
  );
  for (final x in [16.0, 104.0]) {
    k.stitches(flow([x, 35, x, 52, x, 69]), up(k.a, 0.6));
  }
  k.window(const Rect.fromLTWH(94, 25.4, 7, 4.4), rim: 0.7, tint: BodyColours.amber);
  filmLens(
    k,
    const Offset(60, 51),
    24.6,
    mount: k.b,
    barrel: up(_black, 0.06),
    line: k.a,
    grip: Ring.knurl,
    one: BodyColours.amber,
    two: BodyColours.cyan,
    words: 'soft  45 mm  1:2',
  );
}

void poppy(Kit k) {
  _mirror(k, metal: k.b, prism: const [39, 26, 50, 8.4, 70, 8.4, 81, 26], soft_: 2);
  // The flap in front of the mirror and the button that lifts it.
  k.plate(box(45, 22.8, 30, 7.4, 2), of: Stuff.gloss, color: k.a, high: 0.4, bevel: 0.6);
  k.word('28  35  50', const Offset(60, 26.6), 2.4, up(k.a, 0.8));
  k.plate(box(88.4, 41, 7, 12, 3.4), of: Stuff.satin, color: k.b, high: 1.2);
  k.lamp(const Offset(25, 28), 1.3, BodyColours.lampRed);
  filmLens(
    k,
    const Offset(60, 51),
    26,
    line: BodyColours.lampRed,
    barrel: up(_black, 0.02),
    one: BodyColours.rose,
    two: BodyColours.green,
    words: '35 mm  1:1.4',
    glass: 0.66,
  );
  // Four petals inside the first ring.
  for (var i = 0; i < 4; i++) {
    k.line(
      Path()..addArc(Rect.fromCircle(center: const Offset(60, 51), radius: 20.9), i * pi / 2 + 0.25, pi / 2 - 0.5),
      0.8,
      BodyColours.lampRed,
    );
  }
}

void velour(Kit k) {
  _mirror(k, metal: up(k.a, 0.05), top: Stuff.matte, prism: const [33, 28, 44, 3.4, 76, 3.4, 87, 28], soft_: 4);
  // The prism is so large that it carries a plate of its own.
  k.plate(soft([46, 8, 74, 8, 79, 21, 41, 21], 2.4), of: Stuff.leather, color: k.a, high: 0.3, bevel: 0.6);
  k.shoe(60, 4.4, w: 12, color: k.b);
  _timer(k, const Offset(26, 44), k.b);
  filmLens(
    k,
    const Offset(60, 52),
    26.4,
    mount: k.b,
    line: k.b,
    barrel: k.a,
    glass: 0.61,
    one: BodyColours.violet,
    two: BodyColours.blue,
    words: '85 mm  1:1.2',
  );
  k.plate(box(88, 60, 14, 5, 1), of: Stuff.metal, color: k.b, high: 0.4);
  k.word('motor', const Offset(95, 62.5), 2.6, _black, weight: 700);
}

void slate(Kit k) {
  _mirror(k, metal: k.b, top: Stuff.brushed, prism: const [44, 26, 47, 12, 73, 12, 76, 26], soft_: 1.4);
  // A needle that shows the light, under a small glass.
  k.plate(box(88, 22.6, 20, 7.4, 1.6), of: Stuff.satin, color: down(k.b, 0.4), high: 0.2);
  k.sweep(box(89.4, 23.8, 17.2, 5, 0.8), [BodyColours.bone, down(BodyColours.bone, 0.2)]);
  for (var i = 0; i < 9; i++) {
    k.stroke(Offset(91 + i * 1.8, 24.4), Offset(91 + i * 1.8, i == 4 ? 26.6 : 25.6), 0.25, _black);
  }
  k.stroke(const Offset(98, 28.6), const Offset(100.6, 24.2), 0.4, BodyColours.lampRed);
  _timer(k, const Offset(27, 43), k.b);
  filmLens(
    k,
    const Offset(60, 51),
    25.4,
    mount: k.b,
    grip: Ring.knurl,
    line: k.b,
    barrel: _black,
    one: BodyColours.steel,
    two: BodyColours.blue,
    words: 'mono  40 mm  1:2.8',
  );
}

void noir(Kit k) {
  // Nothing on it that a hand would not feel: no word, no number, no bright edge.
  k.ground(60, 78, 104);
  k.knob(21, 21, 15, 3.4, k.b, knurled: false);
  k.knob(99, 21, 13, 3.4, k.b, knurled: false);
  final whole = Path.combine(PathOperation.union, box(7, 22, 106, 54, 9), soft([34, 40, 43, 6.6, 77, 6.6, 86, 40], 6));
  k.block(whole, color: up(k.a, 0.05), top: k.b, deep: 1.6, bevel: 2);
  k.plate(box(12, 31, 17, 40, 7), of: Stuff.rubber, color: up(k.a, 0.06), high: 1);
  k.flash(const Rect.fromLTWH(48, 11.6, 24, 6.4), frame: k.b, tint: BodyColours.iron);
  k.lens(
    const Offset(60, 50),
    26,
    [
      (1, Ring.black, up(k.a, 0.1)),
      (0.95, Ring.ribs, up(k.a, 0.07)),
      (0.78, Ring.cup, up(k.a, 0.04)),
      (0.72, Ring.black, k.a), //
    ],
    glass: 0.62,
    one: k.b,
    two: k.b,
    high: 2.8,
  );
  k.line(disc(const Offset(60, 50), 20.5), 0.35, k.b.at(0.8));
}

void prism(Kit k) {
  _mirror(k, metal: _chrome, prism: const [41, 26, 49, 9, 71, 9, 79, 26]);
  filmLens(k, const Offset(60, 51), 26, line: k.b, one: k.b, two: BodyColours.cyan, words: '');
  // A cut glass in front of the lens throws the light into its colours.
  const at = Offset(60, 51);
  k.inside(box(7, 33, 106, 37.6), () {
    for (final (i, colour) in BodyColours.rainbow.indexed) {
      final a = -0.02 + i * 0.085;
      k.flat(
        Path()
          ..moveTo(at.dx + 16, at.dy + 4)
          ..lineTo(at.dx + 60, at.dy + 4 + tan(a) * 60)
          ..lineTo(at.dx + 60, at.dy + 4 + tan(a + 0.088) * 60)
          ..close(),
        colour.at(0.55),
      );
    }
  });
  final edges = [for (var i = 0; i < 3; i++) turn(at, 21, -pi / 2 + i * 2 * pi / 3)];
  final glass = Path()..addPolygon(edges, true);
  k.cast(glass, high: 2.4, dark: 0.5);
  k.c.save();
  k.flat(glass, down(k.b, 0.5).at(0.35));
  for (var i = 0; i < 3; i++) {
    final a = edges[i], b = edges[(i + 1) % 3], m = at + const Offset(-1.6, -1);
    k.sweep(
      poly([a.dx, a.dy, b.dx, b.dy, m.dx, m.dy]),
      [
        [BodyColours.light.at(0.18), k.b.at(0.3), BodyColours.cyan.at(0.25)],
        [k.b.at(0.45), BodyColours.deep.at(0.35)],
        [BodyColours.light.at(0.6), k.b.at(0.12)],
      ][i],
    );
    k.stroke(a, m, 0.35, BodyColours.light.at(0.7));
  }
  k.line(glass, 0.9, BodyColours.light.at(0.55));
  k.stroke(edges[2], edges[0], 1.1, BodyColours.light.at(0.95));
  k.c.restore();
  k.glow(edges[0], 5, BodyColours.light, strength: 0.7);
}

void rosewood(Kit k) {
  // It lives in its field case: thick leather, sewn, with a strap.
  _mirror(
    k,
    metal: k.a,
    top: Stuff.metal,
    hide: Stuff.leather,
    prism: const [40, 26, 46, 10, 74, 10, 80, 26],
    skin: down(k.a, 0.5),
    soft_: 4,
  );
  final hide = mix(BodyColours.cork, k.b, 0.1);
  final cover = cut(box2(3.6, 37, 112.8, 41.6, 2, 9), disc(const Offset(60, 50), 27));
  k.plate(cover, of: Stuff.leather, color: hide, high: 1.8, bevel: 1.6);
  k.stitches(flow([6, 41, 34, 41]), BodyColours.bone);
  k.stitches(flow([86, 41, 114, 41]), BodyColours.bone);
  k.stitches(flow([6.6, 42, 6.8, 70, 13, 75.4, 60, 75.6, 107, 75.4, 113.2, 70, 113.4, 42]), BodyColours.bone);
  for (final x in [18.0, 102.0]) {
    k.plate(box(x - 3, 30, 6, 24, 2.6), of: Stuff.leather, color: down(hide, 0.2), high: 1);
    k.rivet(Offset(x, 50), 1.7, _brass);
    k.rivet(Offset(x, 33.6), 1, _brass);
  }
  filmLens(
    k,
    const Offset(60, 50),
    24.6,
    mount: k.a,
    barrel: _black,
    line: k.b,
    one: BodyColours.rose,
    two: BodyColours.green,
    words: 'field  58 mm  1:2',
  );
  k.word('no 58', const Offset(60, 20.6), 3, up(k.a, 0.6), weight: 660);
}

void twice(Kit k) {
  _mirror(k, metal: k.b, prism: const [42, 26, 48, 9, 72, 9, 78, 26], soft_: 5, lever: false);
  // The lever stands up and stays there: the film does not move, the next picture falls onto the last one.
  k.turned(const Offset(24, 17), -0.62, () {
    k.plate(box(-2.4, -1.6, 27, 4.4, 2.2), of: Stuff.steel, color: BodyColours.copper, high: 1);
    k.ribs(const Rect.fromLTWH(15, -1, 8, 3.2), 5, BodyColours.copper);
  });
  k.knob(19.6, 19, 12, 2.4, k.b);
  for (final (dx, colour) in [(-2.4, BodyColours.copper), (2.4, k.a)]) {
    k.line(disc(Offset(60 + dx, 18.6), 4), 1, colour);
  }
  // Two pictures, one over the other, in the glass too.
  filmLens(
    k,
    const Offset(60, 51),
    25.4,
    line: BodyColours.copper,
    one: BodyColours.violet,
    two: BodyColours.amber,
    words: '1 + 1  50 mm  1:2',
    glass: 0.62,
  );
  k.line(disc(const Offset(56.6, 51), 9), 0.7, BodyColours.amber.at(0.55));
  k.line(disc(const Offset(63.4, 51), 9), 0.7, BodyColours.violet.at(0.75));
  _timer(k, const Offset(93, 44), k.b);
}

// ---- cameras with a window beside the lens

/// A long body with round ends, a stepped top and windows. The windows are drawn by the camera itself.
void _finder(
  Kit k, {
  required Color metal,
  Stuff? top,
  double round = 19,
  Color? skin,
  double step = 60,
  Stuff? hide,
  void Function()? straps,
}) {
  final m = top ?? Stuff.satin;
  k.ground(60, 77, 104);
  straps?.call();
  k.knob(22, 24.4, 14, 5.4, metal);
  k.knob(38.6, 24.4, 9.6, 3.4, metal);
  k.knob(38.6, 21, 4, 1.4, up(metal, 0.2), knurled: false);
  k.knob(100, 18.2, 13, 4.4, metal);
  final whole = Path.combine(
    PathOperation.union,
    Path.combine(PathOperation.union, box2(7, 30, 106, 46, 6, round), box2(8, 26, 104, 20, 7, 0)),
    box2(step, 19, 112 - step, 20, 5, 0),
  );
  k.block(whole, of: m, color: metal, deep: 1.6, bevel: 1.4);
  k.fill(both(whole, box(0, 37, 120, 33)), hide ?? k.stuff, skin ?? k.a, bevel: 0.6);
  k.inside(whole, () {
    k.seamLine(6, 37, 114, 37, w: 0.4);
    k.seamLine(6, 70, 114, 70, w: 0.4);
  });
}

void postcard(Kit k) {
  _finder(k, metal: k.a, top: Stuff.brushed, hide: Stuff.leather, skin: k.b);
  // Brass comes through where hands and pockets were for forty years.
  k.worn(const [
    (9.4, 31, 3.6),
    (110, 22.6, 3.4),
    (62, 20.6, 2.2),
    (12, 72.4, 3.2),
    (108, 72, 3),
    (88, 19.8, 2),
  ], _brass);
  k.window(const Rect.fromLTWH(94, 23.4, 12.4, 8), rim: 1.2, frame: down(k.a, 0.6), tint: BodyColours.amber);
  k.window(const Rect.fromLTWH(66, 24.8, 5.6, 5), rim: 0.9, frame: down(k.a, 0.6), tint: BodyColours.cyan);
  k.word('1954', const Offset(82.4, 28), 3.4, k.inkOn(k.a), weight: 640, cutIn: 0.5);
  filmLens(
    k,
    const Offset(58, 51),
    21.4,
    mount: k.a,
    barrel: k.a,
    grip: Ring.knurl,
    line: _brass,
    glass: 0.5,
    one: BodyColours.amber,
    two: BodyColours.blue,
    words: '5 cm  1:3.5  collapsible',
  );
  // The tongue that one finger moves.
  k.plate(soft([39, 58, 33.6, 64, 37, 68, 43.6, 62.6], 1.6), of: Stuff.brushed, color: _brass, high: 1);
}

void harbour(Kit k) {
  _finder(
    k,
    metal: k.b,
    round: 9,
    step: 56,
    // A rope and a ring of brass, as on a ship.
    straps: () {
      k.rope(flow([7.4, 32, 1.8, 44, 3.6, 62, 18, 75]), 2.6, BodyColours.bone);
      k.rope(flow([112.6, 32, 118.2, 44, 116.4, 62, 102, 75]), 2.6, BodyColours.bone);
    },
  );
  k.window(const Rect.fromLTWH(91, 22.6, 15, 9), rim: 1.2);
  k.window(const Rect.fromLTWH(74.6, 23.6, 11, 7), rim: 0.8, tint: BodyColours.flashShade, bright: true);
  k.window(const Rect.fromLTWH(61, 24.6, 5.6, 5), rim: 0.8, tint: BodyColours.cyan);
  k.lug(const Offset(7.4, 32), r: 2.3, color: _brass);
  k.lug(const Offset(112.6, 32), r: 2.3, color: _brass);
  filmLens(
    k,
    const Offset(58, 51),
    22,
    mount: _brass,
    barrel: k.b,
    grip: Ring.ribs,
    line: k.a,
    one: BodyColours.blue,
    two: BodyColours.green,
    words: '35 mm  1:2  m 0.7',
    glass: 0.54,
  );
  k.plate(box(88, 42, 3.4, 13, 1.7), of: Stuff.steel, color: k.b, high: 1, upright: true);
  k.rivet(const Offset(89.7, 44), 2.2, k.b);
}

void oak(Kit k) {
  _finder(k, metal: k.b, round: 21, step: 48);
  // Tiny windows, close together, as the first ones were.
  k.lens(
    const Offset(63, 28),
    3.6,
    [(1, Ring.metal, k.b), (0.8, Ring.black, _black)],
    glass: 0.6,
    one: BodyColours.cyan,
    high: 0.6,
  );
  k.window(const Rect.fromLTWH(74, 25.6, 6, 4.6), rim: 0.8);
  k.lens(
    const Offset(91, 28),
    3.6,
    [(1, Ring.metal, k.b), (0.8, Ring.black, _black)],
    glass: 0.6,
    one: BodyColours.amber,
    high: 0.6,
  );
  k.screw(const Offset(104.6, 28), 1.4);
  filmLens(
    k,
    const Offset(56, 51),
    21,
    mount: k.b,
    barrel: k.b,
    grip: Ring.knurl,
    line: down(k.b, 0.5),
    one: BodyColours.blue,
    two: BodyColours.violet,
    words: '5 cm  1:2  m 1',
    glass: 0.52,
  );
  if (k.own) return;
  // The seal: wax with an oak leaf pressed into it, and a thread under it.
  const at = Offset(94, 53);
  k.cord(flow([104, 38, 99, 45, 94, 52, 87, 60, 84, 70]), 1.1, BodyColours.wax);
  final wax = Path();
  for (var i = 0; i <= 60; i++) {
    final a = i / 60 * 2 * pi, r = 8.2 + 0.6 * sin(a * 3 + 1) + 0.45 * sin(a * 7);
    final o = turn(at, r, a);
    i == 0 ? wax.moveTo(o.dx, o.dy) : wax.lineTo(o.dx, o.dy);
  }
  k.plate(wax..close(), of: Stuff.gloss, color: BodyColours.wax, high: 1.4, bevel: 1.6, shine: false);
  k.edge(disc(at, 6), 0.8, sunk: true, dark: 0.5, light: 0.5);
  k.leaf(at, 4.8, down(BodyColours.wax, 0.4));
}

void press(Kit k) {
  _finder(k, metal: up(k.a, 0.04), top: Stuff.gloss, round: 8, step: 54);
  k.worn(const [
    (9, 30, 4),
    (111, 22, 4.4),
    (55, 21, 3),
    (10, 73, 4),
    (109, 73, 4),
    (76, 19.6, 3),
    (30, 26.6, 2.6),
    (96, 36, 2.2),
    (44, 27, 1.8),
  ], _brass);
  k.shoe(70, 17.6, w: 10, color: _brass);
  k.window(const Rect.fromLTWH(92, 22.6, 14, 9), rim: 1.2);
  k.window(const Rect.fromLTWH(77, 23.8, 10, 6.6), rim: 0.8, tint: BodyColours.flashShade, bright: true);
  k.window(const Rect.fromLTWH(60, 24.6, 5.6, 5), rim: 0.8, tint: BodyColours.cyan);
  filmLens(
    k,
    const Offset(56, 51),
    22.6,
    mount: k.b,
    barrel: _black,
    grip: Ring.ribs,
    line: _brass,
    one: BodyColours.violet,
    two: BodyColours.amber,
    words: '35 mm  1:1.4  no 400',
    glass: 0.58,
  );
  // The card of a newspaper, stuck on.
  k.turned(const Offset(96, 53.6), 0.05, () {
    k.plate(box(-11, -7.6, 22, 15.2, 0.8), of: Stuff.card, color: BodyColours.paper, high: 0.6, bevel: 0.3);
    k.word('PRESS', const Offset(0, -1.4), 5.4, BodyColours.lampRed, weight: 800, width: 76);
    k.word('push to 400', const Offset(0, 3.6), 2.5, _black);
  });
  k.tape(const Offset(96, 46), 12, 3.4, 0.03);
}

// ---- small ones for the pocket

void cross(Kit k) {
  k.ground(60, 76, 92);
  k.knob(88, 19.4, 11, 2.2, k.b, knurled: false);
  k.block(box(14, 21, 92, 55, 14), deep: 2, bevel: 1.8);
  k.plate(box(37, 21.6, 30, 53.8, 1), of: Stuff.gloss, color: down(k.a, 0.4), high: 0.2, shine: false);
  k.window(const Rect.fromLTWH(45, 25, 13, 6), rim: 0.8);
  k.lens(
    const Offset(51.6, 50.6),
    15,
    [(1, Ring.gloss, k.a), (0.88, Ring.paint, k.b), (0.82, Ring.words, _black), (0.62, Ring.grooves, _black)],
    glass: 0.5,
    one: BodyColours.green,
    two: BodyColours.magenta,
    words: 'cross  32 mm  1:2.8',
    wordsAt: 0.715,
    wordSize: 1.9,
  );
  // The clam: half of the front, slid to the side, round where it held the lens.
  final clam = cut(box(60, 18.8, 49.6, 59.4, 15), disc(const Offset(51.6, 50.6), 18.4));
  k.plate(clam, high: 2.4, bevel: 2, dark: 0.7);
  k.ribs(const Rect.fromLTWH(98, 38, 6, 22), 8, k.b, upright: false);
  // Colours cross over: its sign.
  k.turned(const Offset(85, 49), pi / 4, () {
    k.flat(box(-8, -1.7, 16, 3.4, 1.7), k.b);
    k.flat(box(-1.7, -8, 3.4, 16, 1.7), BodyColours.magenta.at(0.85));
  });
  k.flash(const Rect.fromLTWH(20, 26, 12, 9), frame: k.a);
}

void meadow(Kit k) {
  k.ground(60, 77, 84);
  k.knob(37, 21.4, 12, 2.4, k.b, knurled: false);
  k.knob(54, 21.4, 8, 2, k.b);
  // The flash stands up on a hinge at the side.
  k.plate(box(80, 10.6, 19, 25, 4), of: Stuff.gloss, high: 0.8);
  k.flash(const Rect.fromLTWH(83, 13.6, 13, 8.4), frame: k.b);
  k.block(box(18, 23.6, 84, 53, 11), deep: 2.2, bevel: 2);
  k.plate(box(23, 28, 74, 14, 6), of: Stuff.satin, color: k.b, high: 0.4, bevel: 0.7);
  k.window(const Rect.fromLTWH(48, 31, 14, 7.4), rim: 1);
  k.window(const Rect.fromLTWH(30, 32, 6.4, 5.4), tint: BodyColours.cyan);
  k.word('35', const Offset(86, 35.4), 6, k.a, weight: 740, width: 80);
  toyRing(k);
  // Blades of grass, printed along the lower edge.
  if (!k.own)
    k.inside(box(18, 23.6, 84, 53, 11), () {
      for (var i = 0; i < 46; i++) {
        final x = 18 + i * 1.86 + k.wild(-0.6, 0.6), h = k.wild(5, 13);
        k.flat(
          Path()
            ..moveTo(x - 0.7, 78)
            ..quadraticBezierTo(x, 78 - h * 0.6, x + k.wild(-3, 3), 78 - h)
            ..quadraticBezierTo(x + 0.9, 78 - h * 0.5, x + 0.8, 78),
          up(k.a, k.wild(0.15, 0.55)).at(0.8),
        );
      }
    });
  k.lens(
    const Offset(55, 56),
    15.4,
    [(1, Ring.metal, k.b), (0.88, Ring.black, _black), (0.62, Ring.grooves, _black)],
    glass: 0.5,
    one: BodyColours.green,
    two: BodyColours.amber,
    words: 'pocket  35 mm  1:3.5',
    wordsAt: 0.75,
    wordSize: 2,
  );
  k.lug(const Offset(102.6, 44), color: k.b);
}

/// A soft hollow in the shell, where the lens of a pocket camera sits.
void toyRing(Kit k) => k.lens(const Offset(55, 56), 18.6, [(1, Ring.cup, k.a)], glass: 0.01, high: 0.2);

void atelier(Kit k) {
  k.ground(60, 76, 100);
  k.knob(92, 21.6, 13, 3.6, k.a);
  k.knob(92, 18.2, 6.4, 1.2, BodyColours.lampRed, knurled: false);
  k.knob(74, 21.6, 9, 2.4, k.a);
  k.block(box2(10, 23.4, 100, 52.4, 5, 7), of: Stuff.brushed, deep: 2, bevel: 1.2);
  k.plate(box2(14, 23.6, 28, 52, 0, 4), of: Stuff.leather, color: k.b, high: 0.2, bevel: 0.5);
  // Two doors stand open before the lens, like the shutters of a window.
  k.hole(box(47, 32, 47, 37, 4), color: k.b, deep: 1.8);
  k.lens(
    const Offset(70.5, 50.5),
    15,
    [(1, Ring.metal, k.a), (0.88, Ring.words, _black), (0.68, Ring.grooves, _black)],
    glass: 0.54,
    one: BodyColours.amber,
    two: BodyColours.blue,
    words: '28 mm  1:2.8',
    wordsAt: 0.775,
    wordSize: 2,
    high: 0.8,
  );
  for (final left in [true, false]) {
    final x = left ? 47.0 : 84.0;
    final door = left ? box2(x - 1, 31.4, 11, 38.2, 2, 2) : box2(x, 31.4, 11, 38.2, 2, 2);
    k.plate(door, of: Stuff.brushed, color: up(k.a, 0.1), high: 2, upright: true, dark: 0.7);
    k.ribs(Rect.fromLTWH(left ? x + 5 : x + 2.4, 43, 2.6, 15), 6, k.a, upright: false);
  }
  k.flash(const Rect.fromLTWH(84, 25.8, 18, 3.8), frame: k.a, round: 0.4);
  k.window(const Rect.fromLTWH(60, 25.6, 10, 4.2), rim: 0.5);
  k.word('Ti 22', const Offset(102, 71), 2.8, k.inkOn(k.a), cutIn: 0.6);
}

void titan(Kit k) {
  k.ground(60, 76, 90);
  k.knob(29, 20.4, 13, 4.4, k.a);
  k.knob(45, 20.4, 7, 2, _brass, knurled: false);
  k.knob(90, 20.4, 15, 5, k.a);
  k.knob(90, 15.6, 9.4, 1.2, k.a, knurled: false);
  k.block(box(16, 22.4, 88, 53.4, 7), of: Stuff.satin, deep: 2.2, bevel: 1.8);
  k.seamLine(16, 37, 104, 37, w: 0.4);
  k.inside(box(16, 22.4, 88, 53.4, 7), () => k.fill(box(16, 62, 88, 14), Stuff.satin, down(k.a, 0.2), bevel: 0.5));
  // A very small lens that folds out of a very hard shell.
  k.lens(
    const Offset(60, 52),
    17.4,
    [(1, Ring.cup, down(k.a, 0.1)), (0.9, Ring.metal, up(k.a, 0.1))],
    glass: 0.01,
    high: 0.6,
  );
  k.lens(
    const Offset(60, 52),
    11.6,
    [(1, Ring.metal, k.a), (0.9, Ring.knurl, k.a), (0.74, Ring.words, k.b), (0.5, Ring.grooves, k.b)],
    glass: 0.4,
    one: BodyColours.magenta,
    two: BodyColours.green,
    words: '35 mm 1:2.8 T',
    wordsAt: 0.615,
    wordSize: 1.5,
    high: 1.6,
  );
  k.window(const Rect.fromLTWH(54, 26, 12, 6.4), rim: 1);
  k.window(const Rect.fromLTWH(40, 27, 5.6, 4.4), tint: BodyColours.cyan);
  k.flash(const Rect.fromLTWH(80, 26, 17, 6.8), frame: k.a);
  k.word('titanium', const Offset(28, 66.6), 3, k.inkOn(k.a), weight: 600, cutIn: 0.6);
  for (final (x, y) in [(21.0, 27.6), (99.0, 58.4), (21.0, 58.4)]) {
    k.screw(Offset(x, y), 1.3, color: k.a, angle: x + y);
  }
}

void mono35(Kit k) {
  k.ground(60, 76, 92);
  k.knob(35, 20, 13, 3, k.b, knurled: false);
  k.block(box(14, 22, 92, 54, 9), deep: 2.4, bevel: 2);
  // White like chalk, with one soft belt of mint, and a slate to write on.
  k.fill(both(box(14, 22, 92, 54, 9), box(14, 22, 92, 13)), Stuff.gloss, k.b, bevel: 0.7);
  k.plate(box(74, 41, 26, 27, 2.4), of: Stuff.matte, color: mix(k.b, _black, 0.78), high: 0.4, bevel: 0.6);
  if (k.sees(0.4)) {
    final chalk = BodyColours.light.at(0.85);
    k.line(flow([78, 48, 82, 46, 86, 49, 90, 46, 95, 48]), 0.6, chalk);
    k.line(k.star(const Offset(83, 58), 3, n: 5, waist: 0.5), 0.5, chalk);
    k.line(k.heart(const Offset(92, 58), 2.6), 0.5, chalk);
  }
  k.flash(const Rect.fromLTWH(79, 25.4, 18, 6), frame: k.a);
  k.window(const Rect.fromLTWH(41, 25.4, 12, 6), rim: 0.9, frame: k.a);
  k.lens(
    const Offset(47, 54),
    18.4,
    [(1, Ring.paint, k.a), (0.9, Ring.paint, k.b), (0.82, Ring.words, k.a), (0.6, Ring.grooves, _black)],
    glass: 0.46,
    one: BodyColours.cyan,
    two: BodyColours.rose,
    words: 'chalk  31 mm  1:9',
    wordsAt: 0.71,
    wordSize: 2.4,
    wordColor: _black,
  );
}

void half(Kit k) {
  k.ground(60, 77, 88);
  k.knob(86, 20.4, 13, 2.4, k.a);
  k.knob(33, 20.4, 10, 2, k.b, knurled: false);
  k.block(box(16, 22.4, 88, 54, 7), of: Stuff.satin, deep: 2, bevel: 1.4);
  k.fill(box(16, 37, 88, 33), Stuff.leather, up(k.a, 0.2), bevel: 0.5);
  k.seamLine(16, 37, 104, 37);
  k.seamLine(16, 70, 104, 70);
  // The finder stands upright, because every picture does: two of them share one frame.
  k.window(const Rect.fromLTWH(56, 24.6, 8, 10), rim: 1);
  k.window(const Rect.fromLTWH(27, 27, 7, 5), tint: BodyColours.amber);
  k.flash(const Rect.fromLTWH(82, 26, 15, 6.4), frame: k.b);
  // Little honeycombs around the lens drink the light.
  k.lens(
    const Offset(60, 53.4),
    19.4,
    [(1, Ring.metal, k.a), (0.93, Ring.black, BodyColours.glassEdge)],
    glass: 0.01,
    high: 1.8,
  );
  for (var j = 0; j < 2; j++) {
    for (var i = 0; i < 34 - j * 4; i++) {
      final o = turn(const Offset(60, 53.4), 16.6 - j * 1.9, i * 2 * pi / (34 - j * 4) + j * 0.1);
      k.flat(disc(o, 0.82), mix(BodyColours.blue, BodyColours.light, 0.55).at(0.75));
    }
  }
  k.lens(
    const Offset(60, 53.4),
    12.4,
    [(1, Ring.metal, k.a), (0.88, Ring.words, _black), (0.62, Ring.grooves, _black)],
    glass: 0.46,
    one: BodyColours.blue,
    two: BodyColours.amber,
    words: 'half  28 mm  1:3.5',
    wordsAt: 0.74,
    wordSize: 1.7,
    high: 0.8,
  );
  k.word('72', const Offset(93, 64), 4.4, k.b, weight: 740, width: 80);
}

// ---- loaded for the cinema

/// The square hood before the lens, open to us.
void _hood(Kit k, Rect outer, Rect inner, Color color) {
  final p = box(outer.left, outer.top, outer.width, outer.height, 3);
  k.plate(p, of: Stuff.metal, color: color, high: 3, bevel: 1.2, dark: 0.7);
  final i = box(inner.left, inner.top, inner.width, inner.height, 1.4);
  k.flat(i, BodyColours.deep);
  // Four slopes that go into the dark.
  final o = outer.deflate(3.2);
  k.sweep(
    poly([o.left, o.top, o.right, o.top, inner.right, inner.top, inner.left, inner.top]),
    [down(color, 0.7), down(color, 0.45)],
    from: Alignment.topCenter,
    to: Alignment.bottomCenter,
  );
  k.sweep(
    poly([o.left, o.bottom, o.right, o.bottom, inner.right, inner.bottom, inner.left, inner.bottom]),
    [up(color, 0.12), down(color, 0.35)],
    from: Alignment.bottomCenter,
    to: Alignment.topCenter,
  );
  k.sweep(
    poly([o.left, o.top, inner.left, inner.top, inner.left, inner.bottom, o.left, o.bottom]),
    [down(color, 0.6), down(color, 0.4)],
    from: Alignment.centerLeft,
    to: Alignment.centerRight,
  );
  k.sweep(
    poly([o.right, o.top, inner.right, inner.top, inner.right, inner.bottom, o.right, o.bottom]),
    [up(color, 0.04), down(color, 0.4)],
    from: Alignment.centerRight,
    to: Alignment.centerLeft,
  );
  k.line(box(o.left, o.top, o.width, o.height, 0.6), 0.3, BodyColours.light.at(0.25));
}

void neon(Kit k) {
  k.ground(60, 80, 86);
  k.plate(box(33, 6, 34, 14, 6.6), high: 0.8, color: up(k.a, 0.06));
  k.plate(box(37, 10, 26, 7, 3.4), of: Stuff.rubber, color: _black, high: 0.2);
  k.block(box(20, 20, 80, 59, 5), deep: 2.4, bevel: 1.6);
  k.plate(box(24.6, 24, 18, 50, 3), of: Stuff.leather, color: k.a, high: 0.3);
  k.plate(box(85, 26, 21, 23, 3), color: up(k.a, 0.07), high: 1.2);
  k.knob(95.6, 25.6, 12, 3.4, up(k.a, 0.2));
  k.hole(box(87.4, 29.4, 16.2, 7.2, 1.2), color: _black);
  k.word('24.0', const Offset(95.5, 33), 5, k.b, weight: 700, width: 84);
  k.glow(const Offset(95.5, 33), 8, k.b, strength: 0.25);
  k.word('800 T', const Offset(95.6, 42.4), 3.4, k.b, weight: 720);
  k.lens(
    const Offset(60, 50),
    27,
    [
      (1, Ring.black, up(k.a, 0.1)),
      (0.96, Ring.ribs, k.a),
      (0.84, Ring.paint, k.b),
      (0.8, Ring.words, _black),
      (0.68, Ring.grooves, _black), //
    ],
    glass: 0.58,
    one: BodyColours.magenta,
    two: BodyColours.cyan,
    words: 'T 1.3  40 mm  night',
    wordsAt: 0.738,
    wordSize: 2.6,
    high: 3,
  );
  // Lights of the street in the glass, and the one red lamp over it.
  for (final (x, y, r, colour) in [
    (-6.0, 6.0, 1.7, BodyColours.rose),
    (5.0, 8.6, 1.3, BodyColours.cyan),
    (8.0, -3.0, 1.1, BodyColours.lampOrange),
    (-1.6, 11.0, 0.9, BodyColours.lampYellow),
  ]) {
    k.glow(Offset(60 + x, 50 + y), r * 2.2, colour, strength: 0.9);
    k.line(disc(Offset(60 + x, 50 + y), r), 0.3, up(colour, 0.4).at(0.8));
  }
  k.glow(const Offset(60, 17.4), 15, k.b, strength: 0.5);
  k.lamp(const Offset(60, 17.4), 3.6, k.b);
}

void matinee(Kit k) {
  k.ground(60, 81, 88);
  // Two reels in one flat case above the body.
  k.plate(box(24, 3, 72, 24, 11.6), high: 0.6, color: up(k.a, 0.04), bevel: 1.6);
  for (final x in [37.4, 82.6]) {
    k.lens(
      Offset(x, 15),
      9.4,
      [(1, Ring.metal, k.b), (0.88, Ring.black, k.a), (0.4, Ring.metal, k.b)],
      glass: 0.01,
      high: 0.6,
    );
    for (var i = 0; i < 3; i++) {
      k.hole(disc(turn(Offset(x, 15), 5.7, i * 2 * pi / 3 + 0.5), 1.8), color: _black, deep: 0.4);
    }
  }
  k.block(box(18, 26, 84, 54, 4), deep: 1.4, bevel: 1.6);
  k.plate(box(22, 30, 76, 46, 2), of: Stuff.leather, color: k.a, high: 0.2, bevel: 0.5);
  // The wide lens squeezes the world: its glass is an oval that stands upright.
  k.lens(
    const Offset(60, 53),
    25.4,
    [
      (1, Ring.metal, k.b),
      (0.94, Ring.knurl, k.b),
      (0.84, Ring.black, _black),
      (0.8, Ring.metal, k.b),
      (0.77, Ring.words, _black),
    ],
    glass: 0.01,
    words: 'wide x2  50 mm  T 2.3',
    wordsAt: 0.7,
    wordSize: 2.6,
    wordColor: k.b,
    high: 3,
  );
  k.c.save();
  k.c.translate(60, 53);
  k.c.scale(0.74, 1);
  k.lens(
    Offset.zero,
    15.6,
    [(1, Ring.metal, k.b), (0.92, Ring.grooves, _black)],
    glass: 0.8,
    one: BodyColours.blue,
    two: BodyColours.amber,
    high: 0.4,
  );
  k.c.restore();
  k.stroke(const Offset(52, 55.6), const Offset(68, 55.6), 0.5, BodyColours.cyan.at(0.8), blur: 0.3);
  k.stroke(const Offset(48, 55.6), const Offset(72, 55.6), 0.9, BodyColours.blue.at(0.45), blur: 0.7);
  k.plate(box(26, 66.4, 13, 7, 1), of: Stuff.brushed, color: k.b, high: 0.5);
  k.word('2.39', const Offset(32.5, 70), 3.6, _black, weight: 700);
  k.knob(18, 60, 5, 10, k.b);
}

void drain(Kit k) {
  k.ground(60, 82, 92);
  for (final x in [44.0, 76.0]) {
    k.barrel(Rect.fromLTWH(x - 24, 75.6, 48, 3), BodyColours.steel);
  }
  k.plate(box(40, 4, 42, 7, 3), of: Stuff.leather, color: k.b, high: 0.8);
  k.plate(box(43, 9, 5, 14, 1), of: Stuff.steel, color: k.a, high: 0.5, upright: true);
  k.plate(box(74, 9, 5, 14, 1), of: Stuff.steel, color: k.a, high: 0.5, upright: true);
  k.block(box(14, 21, 92, 55, 4), of: Stuff.steel, deep: 2.4, bevel: 1.4);
  for (final (x, y) in [(18.4, 25.6), (101.6, 25.6), (18.4, 71.4), (101.6, 71.4)]) {
    k.screw(Offset(x, y), 1.7, angle: x + y);
  }
  k.slits(const Rect.fromLTWH(92, 34, 11, 26), 8);
  k.plate(box(16.4, 33, 9.6, 26, 1.4), of: Stuff.matte, color: k.b, high: 0.3);
  k.word('ISO 100 K', const Offset(21.2, 46), 3, BodyColours.bone, angle: -pi / 2);
  _hood(k, const Rect.fromLTWH(29, 23.4, 62, 53), const Rect.fromLTWH(41, 33, 38, 34), up(k.b, 0.16));
  // Two flags of tin, above and at the side.
  k.lens(
    const Offset(60, 50),
    16.6,
    [
      (1, Ring.black, k.b),
      (0.92, Ring.metal, BodyColours.steel),
      (0.86, Ring.words, _black),
      (0.7, Ring.grooves, _black),
    ],
    glass: 0.6,
    one: BodyColours.steel,
    two: BodyColours.blue,
    words: 'T 1.9  32 mm',
    wordsAt: 0.785,
    wordSize: 1.9,
    high: 0.4,
  );
  k.plate(soft([26, 25, 94, 25, 100, 14.6, 20, 14.6], 1.4), of: Stuff.metal, color: up(k.b, 0.1), high: 1.4);
  k.knob(95.4, 42, 5, 4, BodyColours.lampRed);
}
