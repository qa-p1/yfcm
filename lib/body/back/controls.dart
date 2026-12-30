import 'package:flutter/widgets.dart' show IconData;
import 'package:yf_kit/yf_kit.dart' show PhBold, PhFill;

import '../kit.dart';

const _w = BodyColours.light, _k = BodyColours.deep;

const useIcons = <BodyUse, IconData>{
  BodyUse.shutter: PhFill.circle,
  BodyUse.flash: PhFill.lightning,
  BodyUse.light: PhFill.sun,
  BodyUse.lens: PhBold.magnifyingGlassPlus,
  BodyUse.roll: PhFill.play,
  BodyUse.turn: PhBold.arrowsClockwise,
  BodyUse.cameras: PhFill.camera,
  BodyUse.controls: PhBold.list,
};

/// Everything a thumb can press, turn, push or pull. What moves is drawn again for each state, the hollow around it
/// belongs to the still part.
extension Working on Kit {
  void shutter(
    Offset at,
    double r, {
    Color ring = BodyColours.chrome,
    Color cap = BodyColours.chrome,
    bool cupped = true,
    String? word,
  }) {
    flat(disc(at + const Offset(0.3, 0.45), r + 0.5), _w.at(0.28));
    hole(disc(at, r + 0.3), color: down(ring, 0.8), deep: 0.8, light: 0);
    hoop(at, r, Ring.metal, ring);
    hoop(at, r * 0.9, Ring.cup, ring);
    flat(disc(at, r * 0.8), _k.at(0.92));
    works(BodyUse.shutter, BodyKind.button, Rect.fromCircle(center: at, radius: r), round: true, (v) {
      final p = at + Offset(0, 0.35 * v), q = r * (0.755 - 0.025 * v);
      cast(disc(p, q), high: 1.5 * (1 - v) + 0.1, dark: 0.7);
      hoop(p, q, Ring.metal, cap);
      if (cupped) {
        hoop(p, q * 0.86, Ring.cup, cap);
      } else {
        ball(p, q * 0.9, cap, flat: true);
      }
      flat(disc(p, q), _k.at(0.22 * v));
      glow(p - Offset(q * 0.35, q * 0.45), q * 0.8, _w, strength: 0.35 * (1 - v * 0.6));
      if (word != null) this.word(word, p, r * 0.3, inkOn(cap), weight: 700);
    });
  }

  /// A shutter that is a bar, for cameras without a round one.
  void bar(Rect r, {required Color cap, Stuff of = Stuff.gloss, double round = 4, IconData? sign}) {
    hole(box(r.left - 0.7, r.top - 0.7, r.width + 1.4, r.height + 1.4, round + 0.7), color: down(cap, 0.8), deep: 0.8);
    works(BodyUse.shutter, BodyKind.button, r, (v) {
      final q = r.shift(Offset(0, 0.4 * v)).deflate(0.25 * v);
      plate(
        box(q.left, q.top, q.width, q.height, round),
        of: of,
        color: mix(cap, _k, 0.16 * v),
        high: 1.4 * (1 - v) + 0.1,
        bevel: 1.2,
      );
      if (sign != null) icon(sign, q.center, r.height * 0.5, inkOn(cap));
    });
  }

  /// A key with the sign of what it does.
  void key(
    BodyUse wish,
    Offset at, {
    double w = 10,
    double h = 7,
    double round = 3,
    Color? color,
    Stuff of = Stuff.gloss,
    Color? ink,
    double size = 4.8,
    Path? shape,
    IconData? sign,
    double high = 1.1,
  }) {
    final use = fitting(wish);
    final c = color ?? b;
    final p = shape ?? box(at.dx - w / 2, at.dy - h / 2, w, h, round);
    line(p, 0.7, _k.at(0.5));
    line(p.shift(const Offset(0.25, 0.4)), 0.4, _w.at(0.3));
    works(use, BodyKind.button, Rect.fromCenter(center: at, width: w, height: h), (v) {
      final q = p.shift(Offset(0, 0.35 * v));
      cast(q, high: high * (1 - v) + 0.1, dark: 0.55);
      fill(q, of, mix(c, _k, 0.15 * v), bevel: 0.7, shine: false);
      icon((use == wish ? sign : null) ?? useIcons[use]!, at + Offset(0, 0.35 * v), size, ink ?? inkOn(c));
    });
  }

  /// A dial that faces us. It is lit from the same side however far it is turned.
  void dial(
    BodyUse use,
    Offset at,
    double r, {
    Color? color,
    Color? face,
    List<String> marks = const ['-2', '-1', '0', '1', '2'],
    Ring edge = Ring.knurl,
    IconData? sign,
    double swing = 0.62,
    Color? point,
  }) {
    final c = color ?? b, f = face ?? down(c, 0.75);
    cast(disc(at, r), high: 1.7, dark: 0.6);
    flat(
      poly([at.dx - 1.1, at.dy - r - 2.4, at.dx + 1.1, at.dy - r - 2.4, at.dx, at.dy - r - 0.7]),
      point ?? inkOn(a).at(0.9),
    );
    works(use, BodyKind.dial, Rect.fromCircle(center: at, radius: r), round: true, (v) {
      final angle = v * swing * (marks.length - 1) / 2;
      spin = angle;
      hoop(at, r, edge, c);
      spin = 0;
      hoop(at, r * 0.84, Ring.metal, c);
      hoop(at, r * 0.79, Ring.words, f);
      for (final (i, m) in marks.indexed) {
        final x = angle - pi / 2 + (i - (marks.length - 1) / 2) * -swing;
        word(
          m,
          turn(at, r * 0.59, x),
          r * 0.27,
          i == marks.length ~/ 2 ? BodyColours.lampOrange : inkOn(f),
          weight: 680,
          angle: x + pi / 2,
        );
      }
      hoop(at, r * 0.38, Ring.metal, c);
      hoop(at, r * 0.32, Ring.cup, c);
      icon(sign ?? useIcons[use]!, at, r * 0.4, inkOn(c));
    });
  }

  /// A wheel that looks out of a slit, turned by the thumb.
  void thumbWheel(BodyUse use, Rect r, Color color, {bool upright = false, bool sign = true}) {
    hole(box(r.left - 0.8, r.top - 0.8, r.width + 1.6, r.height + 1.6, 1.8), color: BodyColours.black, deep: 0.8);
    if (sign) {
      final o = upright ? Offset(r.center.dx, r.top - 4) : Offset(r.left - 4, r.center.dy);
      icon(useIcons[use]!, o, 3.8, inkOn(a).at(0.8));
    }
    works(use, BodyKind.dial, r, (v) {
      final p = box(r.left, r.top, r.width, r.height, 1);
      sweep(
        p,
        [down(color, 0.7), up(color, 0.2), up(color, 0.5), color, down(color, 0.75)],
        stops: [0, 0.2, 0.36, 0.6, 1],
        from: upright ? Alignment.topCenter : Alignment.centerLeft,
        to: upright ? Alignment.bottomCenter : Alignment.centerRight,
      );
      inside(p, () {
        final long = upright ? r.height : r.width, mid = upright ? r.center.dy : r.center.dx;
        const n = 11;
        for (var i = -n; i <= n; i++) {
          final t = (i + (v * 5) % 1) / n;
          if (t.abs() > 1) continue;
          final o = mid + sin(t * pi / 2) * long / 2;
          for (final (d, w, colour) in [(0.0, 0.55, _k.at(0.6)), (0.5, 0.3, _w.at(0.4))]) {
            upright
                ? stroke(Offset(r.left, o + d), Offset(r.right, o + d), w, colour)
                : stroke(Offset(o + d, r.top), Offset(o + d, r.bottom), w, colour);
          }
        }
      });
    });
  }

  /// A line of light on glass with a knob that follows the finger.
  void slide(BodyUse use, Rect r, {required Color color, Color? knob}) {
    final y = r.center.dy;
    icon(useIcons[use]!, Offset(r.left - 4.6, y), 4.2, color.at(0.85));
    stroke(Offset(r.left, y), Offset(r.right, y), 1, color.at(0.3));
    stroke(Offset(r.center.dx, y - 1.6), Offset(r.center.dx, y + 1.6), 0.6, color.at(0.5));
    works(use, BodyKind.dial, r, (v) {
      final x = r.center.dx + (r.width / 2 - 3) * v;
      stroke(Offset(r.center.dx, y), Offset(x, y), 1, knob ?? color);
      cast(disc(Offset(x, y), 3), high: 0.9);
      ball(Offset(x, y), 3, knob ?? color, flat: true);
    });
  }

  /// A switch in a slit. The sign stands beside it, a dot shows when it is on.
  void toggle(
    BodyUse use,
    Rect r, {
    Color? color,
    int places = 3,
    bool upright = false,
    Color on = BodyColours.lampOrange,
    bool sign = true,
    Color? ink,
  }) {
    if (fitting(use) != use) {
      return key(use, r.center, w: max(11, r.width * 0.8), h: r.height + 1.4, color: color, of: Stuff.satin);
    }
    final c = color ?? b, i = ink ?? inkOn(a).at(0.85);
    hole(box(r.left, r.top, r.width, r.height, 9), color: BodyColours.black, deep: 0.9);
    if (sign)
      icon(useIcons[use]!, upright ? Offset(r.center.dx, r.top - 3.8) : Offset(r.center.dx, r.top - 3.8), 4.4, i);
    works(use, BodyKind.toggle, sign ? Rect.fromLTRB(r.left, r.top - 6, r.right, r.bottom) : r, places: places, (v) {
      final s = min(r.width, r.height) + 1;
      final at = upright
          ? Offset(r.center.dx, r.bottom - s / 2 + 0.5 - (r.height - s + 1) * v)
          : Offset(r.left + s / 2 - 0.5 + (r.width - s + 1) * v, r.center.dy);
      if (v > 0) glow(at, s, on, strength: 0.35 * v);
      plate(box(at.dx - s / 2, at.dy - s / 2, s, s, s * 0.36), of: Stuff.satin, color: c, high: 0.9, bevel: 0.7);
      lamp(at, s * 0.13, on, on: v > 0);
    });
  }

  /// A lever around a pivot. It is pulled and springs back.
  void lever(
    BodyUse use,
    Offset at,
    double long,
    double angle, {
    Color? color,
    double w = 4.6,
    Color? tip,
    double pull = 0.7,
  }) {
    final c = color ?? b;
    cast(disc(at, w * 0.95), high: 1.2);
    final end = turn(at, long, angle);
    works(use, BodyKind.lever, Rect.fromPoints(at, end).inflate(w * 0.5), (v) {
      turned(at, angle + pull * v, () {
        final p = Path()
          ..moveTo(0, -w * 0.42)
          ..lineTo(long * 0.6, -w * 0.3)
          ..quadraticBezierTo(long * 0.8, -w * 0.5, long, -w * 0.5)
          ..arcToPoint(Offset(long, w * 0.5), radius: Radius.circular(w * 0.5))
          ..quadraticBezierTo(long * 0.8, w * 0.5, long * 0.6, w * 0.3)
          ..lineTo(0, w * 0.42)
          ..close();
        plate(p, of: Stuff.steel, color: c, high: 1.3, bevel: 0.6);
        if (tip != null)
          plate(
            box(long * 0.72, -w * 0.5, long * 0.36, w, w * 0.45),
            of: Stuff.satin,
            color: tip,
            high: 0.4,
            bevel: 0.6,
          );
      });
      hoop(at, w * 0.95, Ring.knurl, c);
      hoop(at, w * 0.72, Ring.metal, c);
      icon(useIcons[use]!, at, w * 0.8, inkOn(c));
    });
  }

  /// A key that tips to one end or the other, near and far.
  void rocker(BodyUse use, Rect r, {Color? color, bool upright = true, Stuff of = Stuff.satin}) {
    final c = color ?? b;
    hole(box(r.left - 0.6, r.top - 0.6, r.width + 1.2, r.height + 1.2, 9), color: BodyColours.black, deep: 0.8);
    works(use, BodyKind.rocker, r, (v) {
      final p = box(r.left, r.top, r.width, r.height, 9);
      plate(p, of: of, color: c, high: 0.6, bevel: 0.9, shine: false);
      final from = upright ? Alignment.topCenter : Alignment.centerLeft,
          to = upright ? Alignment.bottomCenter : Alignment.centerRight;
      if (v != 0)
        sweep(
          p,
          v > 0 ? [_k.at(0.4 * v), _k.at(0), _w.at(0.25 * v)] : [_w.at(-0.25 * v), _k.at(0), _k.at(-0.4 * v)],
          from: from,
          to: to,
        );
      final d = upright ? Offset(0, r.height * 0.3) : Offset(-r.width * 0.3, 0);
      icon(PhBold.plus, r.center - d, 3.8, inkOn(c));
      icon(PhBold.minus, r.center + d, 3.8, inkOn(c));
      if (sees(0.4)) {
        final m = upright ? Offset(r.width * 0.26, 0) : Offset(0, r.height * 0.26);
        for (final o in [-0.9, 0.9]) {
          final s = upright ? Offset(0, o) : Offset(o, 0);
          stroke(r.center - m + s, r.center + m + s, 0.4, _k.at(0.35));
        }
      }
    });
  }

  /// A round pad: four keys in a ring, and the shutter in its middle.
  void pad(Offset at, double r, List<BodyUse> uses, {Color? color, Color? cap, Color? ring, bool middle = true}) {
    final c = color ?? b;
    flat(disc(at + const Offset(0.3, 0.5), r + 0.4), _w.at(0.25));
    flat(disc(at, r + 0.5), _k.at(0.75));
    final inner = r * 0.47;
    for (final (i, use) in uses.map(fitting).indexed) {
      final m = -pi / 2 + i * pi / 2, g = 0.035;
      final p = Path()
        ..arcTo(Rect.fromCircle(center: at, radius: r), m - pi / 4 + g, pi / 2 - g * 2, true)
        ..arcTo(Rect.fromCircle(center: at, radius: inner), m + pi / 4 - g, -pi / 2 + g * 2, false)
        ..close();
      final o = turn(at, r * 0.755, m);
      works(use, BodyKind.button, Rect.fromCenter(center: o, width: 14, height: 14), (v) {
        // The whole ring is one round pillow, so its light runs over all four.
        inside(p, () => hoop(at, r, Ring.metal, mix(c, _k, 0.2 * v)));
        edge(p, 0.6, light: 0.35 * (1 - v), dark: 0.3);
        icon(useIcons[use]!, o + Offset(0, 0.3 * v), 4.8, inkOn(c));
      });
    }
    if (middle) shutter(at, inner - 0.6, ring: ring ?? BodyColours.chrome, cap: cap ?? BodyColours.chrome);
  }

  /// The small window that says how many pictures there are.
  void count(Rect r, {String rest = '24', Color frame = BodyColours.black, Color glass = BodyColours.bone}) {
    display(r, words: '', frame: frame, glass: glass);
    moving.add((s) => word(s.count ?? rest, r.center, r.height * 0.74, BodyColours.displayInk, weight: 700, width: 84));
  }

  // ---- what is around the picture

  /// A screen under one sheet of dark glass.
  void screen(
    Rect r, {
    double rim = 3,
    double round = 1.2,
    Color color = BodyColours.black,
    double low = 0,
    Color? band,
  }) {
    final p = box(r.left - rim, r.top - rim, r.width + rim * 2, r.height + rim * 2 + low, round + rim);
    if (band != null) {
      final q = box(
        r.left - rim - 1.1,
        r.top - rim - 1.1,
        r.width + rim * 2 + 2.2,
        r.height + rim * 2 + low + 2.2,
        round + rim + 1,
      );
      plate(q, of: Stuff.steel, color: band, high: 0.5, bevel: 0.5);
    }
    plate(p, of: Stuff.gloss, color: color, high: band == null ? 0.5 : 0.1, bevel: 0.6, shine: false);
    line(box(r.left - 0.35, r.top - 0.35, r.width + 0.7, r.height + 0.7, round), 0.5, _k);
    place(r, round: round);
  }

  /// The end of a finder, with a soft frame for the eye.
  void eyepiece(
    Rect r, {
    double rim = 4,
    double round = 2.4,
    Color rubber = BodyColours.rubber,
    Color? metal,
    bool lit = true,
  }) {
    if (metal != null) {
      plate(
        box(
          r.left - rim - 1.6,
          r.top - rim - 1.6,
          r.width + rim * 2 + 3.2,
          r.height + rim * 2 + 3.2,
          round + rim + 1.4,
        ),
        of: Stuff.satin,
        color: metal,
        high: 0.9,
        bevel: 0.8,
      );
    }
    final outer = box(r.left - rim, r.top - rim, r.width + rim * 2, r.height + rim * 2, round + rim);
    plate(outer, of: Stuff.rubber, color: rubber, high: metal == null ? 1.6 : 0.6, bevel: 1.8);
    final inner = box(r.left - 1.2, r.top - 1.2, r.width + 2.4, r.height + 2.4, round + 1);
    line(inner, 1.6, _k.at(0.7), blur: 0.7);
    flat(inner, _k);
    line(box(r.left - 0.5, r.top - 0.5, r.width + 1, r.height + 1, round), 0.3, _w.at(0.3));
    place(r, round: round, lit: lit);
  }

  /// A frame that lies in the body: dark slopes down to the glass.
  void well(Rect r, {double rim = 3.4, double round = 1, Color? color, bool lit = false}) {
    final c = color ?? down(a, 0.4);
    final o = r.inflate(rim), p = box(o.left, o.top, o.width, o.height, round + rim * 0.6);
    line(p.shift(const Offset(0.2, 0.3)), 0.6, _w.at(0.35));
    inside(p, () {
      sweep(
        poly([o.left, o.top, o.right, o.top, r.right, r.top, r.left, r.top]),
        [down(c, 0.8), down(c, 0.55)],
        from: Alignment.topCenter,
        to: Alignment.bottomCenter,
      );
      sweep(
        poly([o.left, o.top, r.left, r.top, r.left, r.bottom, o.left, o.bottom]),
        [down(c, 0.72), down(c, 0.45)],
        from: Alignment.centerLeft,
        to: Alignment.centerRight,
      );
      sweep(
        poly([o.right, o.top, r.right, r.top, r.right, r.bottom, o.right, o.bottom]),
        [up(c, 0.08), down(c, 0.2)],
        from: Alignment.centerRight,
        to: Alignment.centerLeft,
      );
      sweep(
        poly([o.left, o.bottom, o.right, o.bottom, r.right, r.bottom, r.left, r.bottom]),
        [up(c, 0.3), c],
        from: Alignment.bottomCenter,
        to: Alignment.topCenter,
      );
    });
    line(p, 0.4, _k.at(0.6));
    flat(Path()..addRect(r.inflate(0.2)), down(c, 0.46));
    line(box(r.left - 0.3, r.top - 0.3, r.width + 0.6, r.height + 0.6, round), 0.7, _k);
    place(r, round: round, lit: lit);
  }

  /// Four little angles that show the frame in a finder, drawn outside of the picture on its rim.
  void ticks(Rect r, Color color, {double long = 4, double off = 1.6}) {
    final o = r.inflate(off);
    for (final (x, y, dx, dy) in [
      (o.left, o.top, 1.0, 1.0),
      (o.right, o.top, -1.0, 1.0),
      (o.left, o.bottom, 1.0, -1.0),
      (o.right, o.bottom, -1.0, -1.0),
    ]) {
      line(
        Path()
          ..moveTo(x + dx * long, y)
          ..lineTo(x, y)
          ..lineTo(x, y + dy * long),
        0.4,
        color,
      );
    }
  }
}

extension Small on Kit {
  /// The little window of an optical finder over a screen. Only a window, the picture is on the screen.
  void eyeHole(Rect r, Color frame, {bool soft = false}) {
    if (soft)
      plate(
        box(r.left - 3, r.top - 2.4, r.width + 6, r.height + 4.8, 5),
        of: Stuff.rubber,
        color: up(BodyColours.rubber, 0.03),
        high: 1.2,
        bevel: 1.4,
      );
    window(r, frame: frame, rim: 1.4, round: 2);
  }
}

extension Sweet on Color {
  /// Milk in a colour.
  Color soften() => mix(this, BodyColours.light, 0.42);
}
