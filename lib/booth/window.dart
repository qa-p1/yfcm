import 'dart:math';
import 'dart:ui';

import 'page_doc.dart';

/// Where a cell lies on a page that is `size` large on the screen. The same drawing as `window` in
/// `rust/engine/src/draw/page.rs`, so what a finger moves is what is printed.
class Window {
  Window(Part c, this.size) : _cell = c {
    final at = placeOf(c);
    box = Rect.fromLTWH(at.left * size.width, at.top * size.height, at.width * size.width, at.height * size.height);
    turn = c.number('turn') * pi / 180;
    final edge = c['edge'] != null;
    final rim = edge ? max(0.0, c.number('rim')) * size.width : 0.0;
    final foot = edge ? max(0.0, c.number('foot')) * size.width : 0.0;
    inner = Rect.fromLTWH(
      box.left + rim,
      box.top + rim,
      max(0.01, box.width - 2 * rim),
      max(0.01, box.height - 2 * rim - foot),
    );
    final round = c.number('round') * size.width;
    path = _shape(inner, round);
    paper = !edge ? null : (rim + foot > 0 ? _shape(box, round + rim * 0.4) : _shape(inner, round));
  }

  final Part _cell;
  final Size size;

  /// All of it and the photo alone, before they are turned around the middle of [box].
  late final Rect box;
  late final Rect inner;
  late final double turn;
  late final Path path;
  late final Path? paper;

  /// Where a photo of this size is drawn, larger than its window, and still not turned.
  Rect photo(Size p) {
    final k = max(inner.width / p.width, inner.height / p.height) * max(1.0, _cell.number('zoom', 1));
    final wide = p.width * k, high = p.height * k;
    final (x, y) = pairOf(_cell, 'shift');
    return Rect.fromCenter(
      center:
          inner.center -
          Offset(x.clamp(-1.0, 1.0) * (wide - inner.width) / 2, y.clamp(-1.0, 1.0) * (high - inner.height) / 2),
      width: wide,
      height: high,
    );
  }

  /// From the page into the cell as if it were not turned.
  Offset back(Offset o) => turnedBy(o - box.center, -turn) + box.center;

  /// Whether a finger hits it. A window that is thinner than a finger is a little larger for it.
  bool hit(Offset o) {
    final q = back(o);
    if ((paper ?? path).contains(q)) return true;
    return box.shortestSide < 44 && box.inflate((44 - box.shortestSide) / 2).contains(q);
  }

  Path _shape(Rect r, double round) {
    switch (_cell['shape']) {
      case 'oval':
        return Path()..addOval(r);
      case 'heart':
        double x(double v) => r.left + (v - 2) / 96 * r.width;
        double y(double v) => r.top + (v - 3) / 93 * r.height;
        final p = Path()..moveTo(x(50), y(96));
        for (final [a, b, c, d, e, f] in _heart) {
          p.cubicTo(x(a), y(b), x(c), y(d), x(e), y(f));
        }
        return p..close();
      case 'arch':
        final h = min(r.width / 2, r.height);
        return Path()
          ..moveTo(r.left, r.bottom)
          ..lineTo(r.left, r.top + h)
          ..arcTo(Rect.fromLTRB(r.left, r.top, r.right, r.top + 2 * h), pi, pi, false)
          ..lineTo(r.right, r.bottom)
          ..close();
      case 'points':
        final n = [...?(_cell['points'] as List?)?.cast<num>()];
        return _corners([
          for (var i = 0; i + 1 < n.length; i += 2) Offset(r.left + n[i] * r.width, r.top + n[i + 1] * r.height),
        ], round);
      default:
        return Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(max(0, min(round, r.shortestSide / 2)))));
    }
  }

  static const _heart = <List<double>>[
    [18, 70, 2, 50, 2, 29],
    [2, 12, 14, 3, 28, 3],
    [39, 3, 46, 9, 50, 17],
    [54, 9, 61, 3, 72, 3],
    [86, 3, 98, 12, 98, 29],
    [98, 50, 82, 70, 50, 96],
  ];

  static Path _corners(List<Offset> p, double round) {
    if (p.length < 3) return Path();
    if (round <= 0) return Path()..addPolygon(p, true);
    final out = Path();
    for (final (i, b) in p.indexed) {
      final a = p[(i + p.length - 1) % p.length], c = p[(i + 1) % p.length];
      final u = a - b, v = c - b;
      final lu = max(u.distance, 1e-6), lv = max(v.distance, 1e-6);
      final half = max(0.05, acos(((u.dx * v.dx + u.dy * v.dy) / (lu * lv)).clamp(-1.0, 1.0)) / 2);
      final cut = min(round / tan(half), min(lu, lv) / 2);
      final from = b + u / lu * cut, to = b + v / lv * cut;
      i == 0 ? out.moveTo(from.dx, from.dy) : out.lineTo(from.dx, from.dy);
      out.quadraticBezierTo(b.dx, b.dy, to.dx, to.dy);
    }
    return out..close();
  }
}

Offset turnedBy(Offset o, double turn) =>
    Offset(o.dx * cos(turn) - o.dy * sin(turn), o.dx * sin(turn) + o.dy * cos(turn));
