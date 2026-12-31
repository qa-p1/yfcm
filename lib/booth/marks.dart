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
List<Part> markOn(PencilMark m, Rect cell, double tall, int photo) {
  final dice = Random(photo * 31 + m.index);
  double r(double v) => (dice.nextDouble() - 0.5) * v;
  // In parts of the width of the page.
  final c = Offset(cell.center.dx, cell.center.dy * tall);
  final w = cell.width / 2, h = cell.height * tall / 2, s = min(w, h);
  final lines = [<Offset>[]];
  var p = lines.first;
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
      for (final (i, (from, to)) in [
        (Offset(-a, -a + r(a * 0.25)), Offset(a * 1.05, a + r(a * 0.25))),
        (Offset(a, -a * 1.08 + r(a * 0.25)), Offset(-a * 1.04, a + r(a * 0.25))),
      ].indexed) {
        if (i > 0) lines.add(p = []);
        for (var i = 0; i <= 10; i++) {
          final t = i / 10;
          p.add(c + Offset.lerp(from, to, t)! + Offset(sin(t * pi) * s * 0.07, 0));
        }
      }
    case PencilMark.tick:
      final a = s * 0.62;
      for (final (from, to) in [
        (Offset(-a * 0.8, a * 0.05 + r(a * 0.1)), Offset(-a * 0.3, a * 0.75)),
        (Offset(-a * 0.3, a * 0.75), Offset(a * 1.5, -a * 1.2 + r(a * 0.2))),
      ]) {
        for (var i = 0; i <= 8; i++) {
          final t = i / 8;
          p.add(c + Offset.lerp(from, to, t)! + Offset(-sin(t * pi) * s * 0.06, 0));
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
  return [
    for (final p in lines)
      {
        'ink': pencilRed,
        'wide': short(max(0.0026, s * 0.075)),
        'soft': true,
        'mark': m.name,
        'photo': photo,
        'points': [
          for (final o in p) ...[short(o.dx), short(o.dy / tall)],
        ],
      },
  ];
}

/// Puts the mark onto a photo, or takes the same one away.
PageDoc marked(PageDoc d, PencilMark m, int photo) {
  final has = d.strokes.any((s) => s['mark'] == m.name && s['photo'] == photo);
  return d.with_('strokes', [
    for (final s in d.strokes)
      if (!(s['photo'] == photo && s['mark'] == m.name)) s,
    if (!has) ...markOn(m, placeOf(d.cells[photo]), d.tall, photo),
  ]);
}

/// The marks follow their photos when the strips are laid anew.
PageDoc remarked(PageDoc d) {
  if (d.strokes.isEmpty) return d;
  final done = <(Object?, Object?)>{};
  return d.with_('strokes', [
    for (final s in d.strokes)
      if (PencilMark.values.asNameMap()[s['mark']] case final m?) ...[
        // A cross is two lines, and both are drawn again at once.
        if (s['photo'] case final int i when i < d.cells.length && done.add((m, i)))
          ...markOn(m, placeOf(d.cells[i]), d.tall, i),
      ] else
        s,
  ]);
}

/// Without the line that was drawn last. A cross goes as a whole.
PageDoc withoutLast(PageDoc d) {
  if (d.strokes.isEmpty) return d;
  final last = d.strokes.last, own = last['mark'] == null;
  return d.with_('strokes', [
    for (final (i, s) in d.strokes.indexed)
      if (own ? i < d.strokes.length - 1 : s['mark'] != last['mark'] || s['photo'] != last['photo']) s,
  ]);
}
