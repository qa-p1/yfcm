import 'dart:math';
import 'dart:ui';

import 'layouts.dart';
import 'marks.dart';
import 'page_doc.dart';

/// Lays the windows of a page out anew, after its layout, its gaps or its number of photos changed. Photos stay in their
/// windows. A page that is free stays as it is.
PageDoc arranged(PageDoc d) => switch (d.kind) {
  PageKind.strip => _strip(d),
  PageKind.collage => d.free ? d : _collage(d),
  PageKind.contact => remarked(_contact(d)),
  PageKind.story => d,
};

/// Puts photos into windows: each stays where it was, empty windows take those that waited.
PageDoc _seat(PageDoc d, List<Part> windows) {
  final old = d.cells;
  final waits = [
    for (final c in old.skip(windows.length))
      if (hasPhoto(c)) photoOf(c),
    ...d.aside,
  ];
  final cells = <Part>[];
  for (final (i, w) in windows.indexed) {
    final own = i < old.length && hasPhoto(old[i]) ? photoOf(old[i]) : null;
    cells.add({...w, ...?(own ?? (waits.isEmpty ? null : waits.removeAt(0)))});
  }
  return d.with_('cells', cells).make('aside', waits.isEmpty ? null : waits);
}

/// Adds photos: into empty windows first, then a larger layout is taken.
PageDoc withPhotos(PageDoc d, List<Part> photos) {
  if (photos.isEmpty) return d;
  final all = [...photos];
  var cells = [
    for (final c in d.cells) hasPhoto(c) || all.isEmpty ? c : {...c, ...all.removeAt(0)},
  ];
  if (all.isEmpty) return arranged(d.with_('cells', cells));
  if (d.free) {
    // Another print on the heap.
    for (final (i, p) in all.indexed) {
      final n = cells.length + i, wide = 0.36, high = wide / ((p['own'] as num?) ?? 0.8) / d.tall;
      final at = Offset(0.5 + 0.16 * ((n * 2) % 5 - 2) / 2, 0.5 + 0.2 * ((n * 3) % 5 - 2) / 2);
      cells = [
        ...cells,
        {
          'at': shortRect(Rect.fromCenter(center: at, width: wide, height: high)),
          'turn': (n * 37 % 13 - 6).toDouble(),
          ..._print,
          ...p,
        },
      ];
    }
    return d.with_('cells', cells);
  }
  final next = d.with_('cells', cells).make('aside', [...d.aside, ...all]);
  final want = d.filled + photos.length;
  final now = layoutOf(d.made['layout'] as String?);
  if (d.kind == PageKind.collage && (now?.count ?? 0) < want) {
    return arranged(next.make('layout', layoutsFor(want).first.id));
  }
  return arranged(next);
}

/// A photo as paper that lies on the page.
const _print = <String, Object?>{'edge': '#fbfaf6', 'rim': 0.014, 'shadow': 0.7};

/// From now on each photo lies where a finger puts it.
PageDoc freed(PageDoc d) => d
    .with_('cells', [
      for (final c in d.cells) {..._print, ...c},
    ])
    .make('free', true);

// ---- collage

PageDoc _collage(PageDoc d) {
  final layout = layoutOf(d.made['layout'] as String?) ?? layoutsFor(max(1, d.filled)).first;
  final m = d.made;
  final gap = m.number('gap', 0.02), rim = m.number('rim', 0.03), round = m.number('round');
  final edge = m['edge'] as String?, border = m.number('border', 0.012), shadow = m.number('shadow');
  // All in parts of the width of the page.
  final inner = Rect.fromLTRB(rim, rim, 1 - rim, max(rim + 0.01, d.tall - rim));
  Rect page(Rect r) => Rect.fromLTRB(r.left, r.top / d.tall, r.right, r.bottom / d.tall);
  final paper = {
    if (edge != null) ...{'edge': edge, 'rim': short(border)},
    if (shadow > 0) 'shadow': short(shadow),
  };
  return _seat(d, [
    for (final p in layout.panes)
      switch (p.shape) {
        'print' => () {
          final wide = p.box.width * min(inner.width, inner.height);
          return {
            'at': shortRect(
              page(
                Rect.fromCenter(
                  center: Offset(
                    inner.left + p.box.center.dx * inner.width,
                    inner.top + p.box.center.dy * inner.height,
                  ),
                  width: wide,
                  height: wide * 1.22,
                ),
              ),
            ),
            'turn': p.turn,
            'edge': edge ?? '#fbfaf6',
            'rim': short(wide * 0.05),
            'foot': short(wide * 0.13),
            'shadow': shadow > 0 ? short(shadow) : 0.7,
          };
        }(),
        'points' => _cut(p.corners!, inner, gap, round, paper, page),
        _ => () {
          final at = p.box;
          var r = Rect.fromLTRB(
            inner.left + at.left * inner.width,
            inner.top + at.top * inner.height,
            inner.left + at.right * inner.width,
            inner.top + at.bottom * inner.height,
          );
          if (!p.over) {
            double in_(double v) => v > 0.001 && v < 0.999 ? gap / 2 : 0;
            r = Rect.fromLTRB(
              r.left + in_(at.left),
              r.top + in_(at.top),
              r.right - in_(at.right),
              r.bottom - in_(at.bottom),
            );
          }
          if (p.shape == 'oval' && p.over) {
            // On a page of another shape it stays a circle.
            final side = min(r.width, r.height);
            r = Rect.fromLTWH(r.left, r.top, side, side);
          }
          return {
            'at': shortRect(page(r)),
            if (p.shape != 'box') 'shape': p.shape,
            if (round > 0 && p.shape == 'box') 'round': short(min(round, min(r.width, r.height) / 2)),
            ...paper,
            if (p.over) ...{'edge': edge ?? d.ground['colour'] ?? '#f6f5f1', 'rim': short(max(border, gap * 0.7))},
          };
        }(),
      },
  ]);
}

/// A window with corners. Sides that meet another window step back by half a gap, those at the margin stay.
Part _cut(List<Offset> corners, Rect inner, double gap, double round, Part paper, Rect Function(Rect) page) {
  final n = corners.length;
  Offset at(Offset o) => Offset(inner.left + o.dx * inner.width, inner.top + o.dy * inner.height);
  final p = [for (final c in corners) at(c)];
  var area = 0.0;
  for (var i = 0; i < n; i++) {
    final a = p[i], b = p[(i + 1) % n];
    area += a.dx * b.dy - b.dx * a.dy;
  }
  // Each side as a line, moved inwards.
  final lines = <(Offset, Offset)>[];
  for (var i = 0; i < n; i++) {
    final a = corners[i], b = corners[(i + 1) % n];
    final outer = [0.0, 1.0].any((v) => (a.dx == v && b.dx == v) || (a.dy == v && b.dy == v));
    final from = p[i], way = p[(i + 1) % n] - from;
    final aside = Offset(-way.dy, way.dx) / way.distance * (area > 0 ? 1 : -1) * (outer ? 0 : gap / 2);
    lines.add((from + aside, way));
  }
  final out = <Offset>[];
  for (var i = 0; i < n; i++) {
    final (a, u) = lines[(i + n - 1) % n];
    final (b, v) = lines[i];
    final cross = u.dx * v.dy - u.dy * v.dx;
    final t = cross.abs() < 1e-9 ? 1.0 : ((b.dx - a.dx) * v.dy - (b.dy - a.dy) * v.dx) / cross;
    out.add(a + u * t);
  }
  var box = out.first & Size.zero;
  for (final o in out) {
    box = box.expandToInclude(o & Size.zero);
  }
  return {
    'at': shortRect(page(box)),
    'shape': 'points',
    'points': [
      for (final o in out) ...[short((o.dx - box.left) / box.width), short((o.dy - box.top) / box.height)],
    ],
    if (round > 0) 'round': short(round),
    ...paper,
    // A rim would eat into a slanted window from its box and not from its sides.
    if (paper['edge'] != null) 'rim': 0,
  };
}

// ---- strip of the booth

/// The three papers of the booth, in millimetres.
enum StripSize {
  slim('Slim', '5 × 15 cm', 50, 150, across: 1, rim: 3, gap: 2.4, foot: 16),
  long('Long', '5 × 20 cm', 50, 200, across: 1, rim: 3, gap: 2.4, foot: 18),
  card('Card', '10 × 15 cm', 100, 150, across: 2, rim: 5, gap: 4, foot: 23);

  const StripSize(
    this.word,
    this.says,
    this.wide,
    this.high, {
    required this.across,
    required this.rim,
    required this.gap,
    required this.foot,
  });
  final String word;
  final String says;
  final double wide;
  final double high;
  final int across;
  final double rim;
  final double gap;
  final double foot;

  static StripSize of(Object? name) => values.asNameMap()[name] ?? slim;

  /// A window, in millimetres.
  Size get window => Size(
    (wide - 2 * rim - (across - 1) * gap) / across,
    (high - rim - foot - (4 ~/ across - 1) * gap) / (4 ~/ across),
  );
  double get shape => window.width / window.height;

  /// Pixels across, for more than 500 on an inch.
  int get pixels => across * 1200;
}

PageDoc _strip(PageDoc d) {
  final s = StripSize.of(d.made['size']);
  final w = s.window;
  final round = d.made.number('round');
  final next = _seat(d, [
    for (var i = 0; i < 4; i++)
      {
        'at': shortRect(
          Rect.fromLTWH(
            (s.rim + (i % s.across) * (w.width + s.gap)) / s.wide,
            (s.rim + (i ~/ s.across) * (w.height + s.gap)) / s.high,
            w.width / s.wide,
            w.height / s.high,
          ),
        ),
        if (round > 0) 'round': short(round),
      },
  ]);
  return next.with_('ratio', short(s.wide / s.high)).make('mm', [s.wide, s.high]).make('wide', s.pixels)
  // The words at the foot go along.
  .with_('words', [
    for (final l in d.words)
      l['foot'] == true
          ? {
              ...l,
              'at': [0.5, short(1 - s.foot * 0.52 / s.high)],
              'size': short(min(l.number('size', 0.12), s.foot * 0.62 / s.wide)),
            }
          : l,
  ]);
}

/// Dark words on light paper and light ones on dark paper.
String inkOn(String? paper) => _bright(paper) < 0.42 ? '#f7f4ec' : '#1c2236';
double _bright(String? hex) {
  final v = int.tryParse((hex ?? '#ffffff').replaceFirst('#', ''), radix: 16) ?? 0xffffff;
  return ((v >> 16 & 255) * 0.3 + (v >> 8 & 255) * 0.59 + (v & 255) * 0.11) / 255;
}

// ---- contact sheet

/// The same as `FILM` in `rust/engine/src/draw/page.rs`: from the edge to the picture, between two pictures, and the whole
/// height, for a picture of height 1.
const (double, double, double) film = (0.232, 0.085, 1.464);

/// Upright for upright photos, as in a camera for half frames, and lying for others.
double _gate(List<Part> photos) {
  final upright = photos.where((c) => c.number('own', 0.75) < 0.95).length;
  return upright * 2 > photos.length ? 0.75 : 1.5;
}

PageDoc _contact(PageDoc d) {
  final photos = [
    for (final c in d.cells)
      if (hasPhoto(c)) photoOf(c),
    ...d.aside,
  ];
  final gate = _gate(photos);
  // So many on a strip that all of them stand on a sheet of 4 by 5, if that is possible.
  const margin = 0.035, head = 0.105, between = 0.16;
  double tall(int n) {
    final unit = (1 - 2 * margin) / (n * (gate + film.$2));
    final rows = max(1, (photos.length / n).ceil());
    return head + rows * unit * film.$3 + (rows - 1) * unit * between + margin;
  }

  final least = gate > 1 ? 4 : 6;
  var n = d.made.number('across').toInt();
  if (n == 0) {
    n = least;
    while (n < 12 && tall(n) > 1.25) {
      n++;
    }
  }
  // Few photos do not need a large sheet.
  final need = tall(n), high = const [0.5, 0.65, 0.8, 1.0, 1.25].firstWhere((h) => h >= need, orElse: () => need);
  final unit = (1 - 2 * margin) / (n * (gate + film.$2));
  final films = <Part>[], cells = <Part>[];
  for (var i = 0, row = 0; i < photos.length; i += n, row++) {
    final here = min(n, photos.length - i);
    final top = head + row * unit * (film.$3 + between);
    final wide = here * (gate + film.$2) * unit;
    films.add({
      'at': shortRect(Rect.fromLTWH(margin, top / high, wide, unit * film.$3 / high)),
      'count': here,
      'first': i + 1,
    });
    for (var k = 0; k < here; k++) {
      final p = photos[i + k];
      final room = Rect.fromLTWH(
        margin + film.$2 * unit / 2 + k * (gate + film.$2) * unit,
        top + film.$1 * unit,
        gate * unit,
        unit,
      );
      // All of the photo is seen: nobody can judge a part of it.
      final own = p.number('own', gate);
      final r = _fit(own, room);
      cells.add({...p, 'at': shortRect(Rect.fromLTWH(r.left, r.top / high, r.width, r.height / high))});
    }
  }
  return d.with_('ratio', short(1 / high)).with_('films', films).with_('cells', cells).make('aside', null).with_(
    'words',
    [
      for (final l in d.words)
        l['head'] == true
            ? {
                ...l,
                'at': [margin, short(head * 0.52 / high)],
              }
            : l,
    ],
  );
}

/// The largest place of a shape in the middle of a room.
Rect _fit(double ratio, Rect room) {
  final wide = min(room.width, room.height * ratio);
  return Rect.fromCenter(center: room.center, width: wide, height: wide / ratio);
}
