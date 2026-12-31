import 'dart:math';
import 'dart:ui';

import 'page_doc.dart';

/// What a red pencil says about a photo on a contact sheet.
enum PencilMark {
  ring('Ring'),
  cross('Cross'),
  tick('Tick'),
  crop('Crop');

  const PencilMark(this.word);
  final String word;
}

const pencilRed = '#c8322c';

/// Draws a mark around or on a photo, as a hand would: never the same twice, and always the same for one photo.
Part markOn(PencilMark m, Rect cell, double tall, int photo) {
  final dice = Random(photo * 31 + m.index);
  double r(double v) => (dice.nextDouble() - 0.5) * v;
  // In parts of the width of the page.
  final c = Offset(cell.center.dx, cell.center.dy * tall);
  final w = cell.width / 2, h = cell.height * tall / 2, s = min(w, h);
  final p = <Offset>[];
  switch (m) {
    case PencilMark.ring:
      final from = -2.0 + r(0.6), lean = r(0.12), grow = 1.08 + r(0.06);
      for (var i = 0; i <= 44; i++) {
        final t = from + i / 44 * (2 * pi + 0.55);
        final k = grow + 0.09 * i / 44 + 0.02 * sin(t * 3 + photo);
        final o = Offset(cos(t) * w * k, sin(t) * h * k);
        p.add(c + Offset(o.dx - o.dy * lean, o.dy + o.dx * lean));
      }
    case PencilMark.cross:
      final a = s * (0.72 + r(0.1));
      // One line without lifting: down, up beside it, and down again.
      for (final (from, to) in [
        (Offset(-a, -a + r(a * 0.2)), Offset(a, a + r(a * 0.2))),
        (Offset(a, a), Offset(a * 1.06, -a)),
        (Offset(a * 1.06, -a), Offset(-a, a + r(a * 0.2))),
      ]) {
        for (var i = 0; i <= 8; i++) {
          final t = i / 8;
          p.add(c + Offset.lerp(from, to, t)! + Offset(0, sin(t * pi) * s * 0.05));
        }
      }
    case PencilMark.tick:
      final a = s * 0.62;
      for (final (from, to) in [
        (Offset(-a * 0.9, a * 0.05 + r(a * 0.1)), Offset(-a * 0.25, a * 0.75)),
        (Offset(-a * 0.25, a * 0.75), Offset(a * 1.15, -a * 1.05 + r(a * 0.2))),
      ]) {
        for (var i = 0; i <= 8; i++) {
          final t = i / 8;
          p.add(c + Offset.lerp(from, to, t)! + Offset(sin(t * pi) * s * 0.04, 0));
        }
      }
    case PencilMark.crop:
      final kx = w * (0.66 + r(0.1)), ky = h * (0.70 + r(0.1)), o = Offset(r(w * 0.14), r(h * 0.12));
      final corners = [Offset(-kx, -ky), Offset(kx, -ky), Offset(kx, ky), Offset(-kx, ky), Offset(-kx, -ky * 1.06)];
      for (var k = 0; k < 4; k++) {
        for (var i = 0; i <= 8; i++) {
          p.add(c + o + Offset.lerp(corners[k], corners[k + 1], i / 8)! + Offset(r(s * 0.02), r(s * 0.02)));
        }
      }
  }
  return {
    'ink': pencilRed,
    'wide': short(max(0.0022, s * 0.055)),
    'soft': true,
    'mark': m.name,
    'photo': photo,
    'points': [
      for (final o in p) ...[short(o.dx), short(o.dy / tall)],
    ],
  };
}

/// Puts the mark onto a photo, or takes the same one away.
PageDoc marked(PageDoc d, PencilMark m, int photo) {
  final has = d.strokes.any((s) => s['mark'] == m.name && s['photo'] == photo);
  return d.with_('strokes', [
    for (final s in d.strokes)
      if (!(s['photo'] == photo && s['mark'] == m.name)) s,
    if (!has) markOn(m, placeOf(d.cells[photo]), d.tall, photo),
  ]);
}

/// The marks follow their photos when the strips are laid anew.
PageDoc remarked(PageDoc d) => d.strokes.isEmpty
    ? d
    : d.with_('strokes', [
        for (final s in d.strokes)
          if (PencilMark.values.asNameMap()[s['mark']] case final m?) ...[
            if (s['photo'] case final int i when i < d.cells.length) markOn(m, placeOf(d.cells[i]), d.tall, i),
          ] else
            s,
      ]);
