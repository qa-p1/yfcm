import 'dart:ui';

import 'package:flutter/foundation.dart';

/// One window of a layout. Its place is in parts of the page inside of the margin.
@immutable
class Pane {
  const Pane(this.box, {this.shape = 'box', this.corners, this.over = false, this.turn = 0});
  final Rect box;

  /// `box`, `oval`, `heart` or `arch`; with [corners] it is what lies between them.
  final String shape;
  final List<Offset>? corners;

  /// It lies on the others, with an edge of its own.
  final bool over;

  /// A print that was dropped onto the page, turned by so many degrees.
  final double turn;
}

/// One way to share a page between photos.
@immutable
class Layout {
  const Layout(this.id, this.panes);

  /// Its number of photos and which one of those it is. It stands in files, so it never changes its meaning.
  final String id;
  final List<Pane> panes;
  int get count => panes.length;
}

// How a layout is written:
//   AAB/AAC        a small map. Each letter is a window, a dot stays empty.
//   oval AB/CD     the same with another shape for all windows
//   cut 0,0 1,0 0,1; ...   windows with corners
//   print x,y,wide,turn; ... prints that lie about, each 4 to 5
//   MAP + oval x,y,wide,high; ...   more windows on top of a map
const _written = <int, List<String>>{
  1: ['A', '..../.AA./.AA./....', 'oval A', 'arch A', 'heart A', 'print 0.5,0.5,0.66,-2'],
  2: [
    'A/B',
    'AB',
    'A/A/B',
    'A/B/B',
    'AAB',
    'ABB',
    'cut 0,0 1,0 0,1; 1,0 1,1 0,1',
    'cut 0,0 1,0 1,0.42 0,0.58; 0,0.58 1,0.42 1,1 0,1',
    'cut 0,0 0.6,0 0.4,1 0,1; 0.6,0 1,0 1,1 0.4,1',
    'A + box 0.6,0.62,0.35,0.33',
    'A + oval 0.06,0.06,0.36,0.36',
    'oval A/B',
    'arch AB',
    'AA./AA./.BB/.BB',
    'print 0.36,0.32,0.5,-5; 0.64,0.68,0.5,4',
  ],
  3: [
    'A/B/C',
    'ABC',
    'AA/BC',
    'AB/CC',
    'AB/AC',
    'AB/CB',
    'AA/AA/BC',
    'AAB/AAC',
    'ABB/CBB',
    'A/A/B/C',
    'A/B/B/C',
    'ABBC',
    'cut 0,0 1,0 1,0.28 0,0.39; 0,0.39 1,0.28 1,0.61 0,0.72; 0,0.72 1,0.61 1,1 0,1',
    'cut 0,0 0.4,0 0.27,1 0,1; 0.4,0 0.73,0 0.6,1 0.27,1; 0.73,0 1,0 1,1 0.6,1',
    'cut 0,0 1,0 0.5,0.5; 0,0 0.5,0.5 0.5,1 0,1; 1,0 1,1 0.5,1 0.5,0.5',
    'A + box 0.05,0.66,0.42,0.29; 0.53,0.66,0.42,0.29',
    'oval A/B/C',
    'arch ABC',
    'print 0.33,0.27,0.44,-6; 0.68,0.45,0.44,5; 0.38,0.75,0.44,-3',
  ],
  4: [
    'AB/CD',
    'A/B/C/D',
    'ABCD',
    'AAA/BCD',
    'ABC/DDD',
    'AAA/AAA/BCD',
    'AB/AC/AD',
    'AB/CB/DB',
    'AAAB/AAAC/AAAD',
    'ABBB/CBBB/DBBB',
    'AA/BC/DD',
    'AAB/CDD',
    'ABB/CCD',
    'AAB/CDB',
    'ABB/ACD',
    'AAB/AAB/CDD',
    'cut 0,0 1,0 0.5,0.5; 1,0 1,1 0.5,0.5; 1,1 0,1 0.5,0.5; 0,1 0,0 0.5,0.5',
    'cut 0,0 0.55,0 0.45,0.55 0,0.45; 0.55,0 1,0 1,0.55 0.45,0.55; 0,0.45 0.45,0.55 0.55,1 0,1; 0.45,0.55 1,0.55 1,1 0.55,1',
    'A + box 0.04,0.72,0.28,0.24; 0.36,0.72,0.28,0.24; 0.68,0.72,0.28,0.24',
    'oval AB/CD',
    'arch AB/CD',
    'heart AB/CD',
    'print 0.3,0.27,0.42,-5; 0.7,0.3,0.42,4; 0.29,0.72,0.42,3; 0.71,0.74,0.42,-4',
  ],
  5: [
    'AABB/CCDD/.EE.',
    'AA/BC/DE',
    'AB/CD/EE',
    'AAABBB/CCDDEE',
    'AABBCC/DDDEEE',
    'AAB/CDB/CEE',
    'AAB/AAC/DEE',
    'ABB/CBB/DEE',
    'AAAA/AAAA/BCDE',
    'BCDE/AAAA/AAAA',
    'AB/AC/DC/DE',
    'AABB/CCCC/DDEE',
    'A/B/C/D/E',
    'ABCDE',
    'oval AABBCC/.DDEE.',
    'print 0.27,0.24,0.38,-6; 0.72,0.24,0.38,5; 0.5,0.52,0.38,-2; 0.27,0.78,0.38,4; 0.73,0.78,0.38,-5',
  ],
  6: [
    'AB/CD/EF',
    'ABC/DEF',
    'AAB/AAC/DEF',
    'ABB/CBB/DEF',
    'ABC/DEE/FEE',
    'ABC/DDE/DDF',
    'AAABBB/CCDDEE/FFFFFF',
    'AA/BC/DD/EF',
    'AB/AC/DC/DE/FE',
    'AAB/CCB/CCD/EFD',
    'oval AB/CD/EF',
    'arch ABC/DEF',
    'print 0.27,0.2,0.36,-5; 0.72,0.2,0.36,4; 0.28,0.5,0.36,3; 0.73,0.5,0.36,-4; 0.27,0.8,0.36,-3; 0.72,0.8,0.36,5',
  ],
  7: [
    'ABC/DDD/EFG',
    'AAA/BCD/EFG',
    'ABC/DEF/GGG',
    'AB/CD/EF/GG',
    'ABC/ADE/FGE',
    'AAB/AAC/DEF/DGG',
    'oval .AABB./CCDDEE/.FFGG.',
  ],
  8: [
    'AB/CD/EF/GH',
    'ABCD/EFGH',
    'ABC/D.E/FGH',
    'AAAA/BBCC/DEFG/HHHH',
    'AABC/AADE/FGHH',
    'AAB/AAC/DEF/DGH',
    'oval ABC/D.E/FGH',
  ],
  9: ['ABC/DEF/GHI', 'AABC/AADE/FGHI', 'ABCD/EFFG/EFFH/IIII', 'oval ABC/DEF/GHI', 'heart ABC/DEF/GHI'],
  10: ['AB/CD/EF/GH/IJ', 'ABCDE/FGHIJ', 'AABC/AADE/FGHH/IJHH', 'ABC/DEF/GHI/JJJ'],
  12: ['ABC/DEF/GHI/JKL', 'ABCD/EFGH/IJKL', 'ABCD/EFFG/HFFI/JKLL', 'ABCD/E..F/G..H/IJKL'],
  16: ['ABCD/EFGH/IJKL/MNOP'],
};

/// All layouts, by their number of photos.
final layouts = <Layout>[
  for (final e in _written.entries)
    for (final (i, w) in e.value.indexed) Layout('${e.key}-${i + 1}', _read(w)),
];

final _byId = {for (final l in layouts) l.id: l};
Layout? layoutOf(String? id) => _byId[id];

/// Those for so many photos, or for the next larger number that there is.
List<Layout> layoutsFor(int photos) {
  final n = _written.keys.firstWhere((k) => k >= photos, orElse: () => _written.keys.last);
  return [
    for (final l in layouts)
      if (l.count == n) l,
  ];
}

/// How many photos a layout can have.
List<int> get layoutCounts => [..._written.keys];

List<double> _numbers(String s) => [for (final n in s.trim().split(RegExp('[ ,]+'))) double.parse(n)];

List<Pane> _read(String w) {
  final parts = w.split(' + ');
  final out = <Pane>[];
  final (kind, rest) = switch (parts.first.split(' ')) {
    [final map] => ('box', map),
    [final k, ...final r] => (k, r.join(' ')),
    _ => ('box', 'A'),
  };
  switch (kind) {
    case 'cut':
      for (final one in rest.split(';')) {
        final n = _numbers(one);
        final p = [for (var i = 0; i < n.length; i += 2) Offset(n[i], n[i + 1])];
        var box = p.first & Size.zero;
        for (final o in p) {
          box = box.expandToInclude(o & Size.zero);
        }
        out.add(Pane(box, shape: 'points', corners: p));
      }
    case 'print':
      for (final one in rest.split(';')) {
        final [x, y, wide, turn] = _numbers(one);
        out.add(
          Pane(
            Rect.fromCenter(center: Offset(x, y), width: wide, height: 0),
            shape: 'print',
            turn: turn,
          ),
        );
      }
    default:
      out.addAll(_map(rest, kind));
  }
  if (parts.length > 1) {
    final [k, ...r] = parts[1].split(' ');
    for (final one in r.join(' ').split(';')) {
      final [x, y, wide, high] = _numbers(one);
      out.add(Pane(Rect.fromLTWH(x, y, wide, high), shape: k, over: true));
    }
  }
  return out;
}

List<Pane> _map(String map, String shape) {
  final rows = map.split('/');
  final wide = rows.first.length, high = rows.length;
  final found = <String, Rect>{};
  for (final (y, row) in rows.indexed) {
    for (var x = 0; x < wide; x++) {
      final c = row[x];
      if (c == '.') continue;
      final r = Rect.fromLTWH(x / wide, y / high, 1 / wide, 1 / high);
      found[c] = found[c]?.expandToInclude(r) ?? r;
    }
  }
  return [for (final k in found.keys.toList()..sort()) Pane(found[k]!, shape: shape)];
}
