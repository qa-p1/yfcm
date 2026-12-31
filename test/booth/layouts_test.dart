import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/booth/arrange.dart';
import 'package:yfcm/booth/layouts.dart';
import 'package:yfcm/booth/page_doc.dart';

void main() {
  test('there are 120 layouts, and no two are the same', () {
    expect(layouts, hasLength(120));
    expect({for (final l in layouts) l.id}, hasLength(120));
    expect({
      for (final l in layouts) l.panes.map((p) => '${p.box}${p.shape}${p.corners}${p.turn}').join(),
    }, hasLength(120));
    for (final l in layouts) {
      expect(l.count, int.parse(l.id.split('-').first), reason: l.id);
    }
    expect(layoutsFor(4).every((l) => l.count == 4), isTrue);
    expect(layoutsFor(11).first.count, 12);
    expect(layoutsFor(40).first.count, 16);
  });

  test('windows of a map lie inside of the page and never on each other', () {
    for (final l in layouts) {
      for (final (i, a) in l.panes.indexed) {
        if (a.shape == 'print') continue;
        expect(a.box.left >= 0 && a.box.top >= 0 && a.box.right <= 1.0001 && a.box.bottom <= 1.0001, isTrue);
        expect(a.box.width > 0.05 && a.box.height > 0.05, isTrue, reason: l.id);
        for (final b in l.panes.skip(i + 1)) {
          if (a.over || b.over || a.shape == 'points') continue;
          final both = a.box.intersect(b.box);
          expect(both.width < 1e-6 || both.height < 1e-6, isTrue, reason: '${l.id} $a $b');
        }
      }
    }
  });

  PageDoc page(String layout, {double gap = 0.02, double rim = 0.04, double ratio = 0.8}) => arranged(
    PageDoc({
      'ratio': ratio,
      'made': {'kind': 'collage', 'layout': layout, 'gap': gap, 'rim': rim},
    }),
  );

  test('gaps are as wide between all windows, and the margin all around', () {
    final p = page('4-1');
    final [a, b, c, _] = p.cells.map(placeOf).toList();
    expect(a.left, closeTo(0.04, 1e-4));
    expect(a.top * p.tall, closeTo(0.04, 1e-4));
    expect(b.left - a.right, closeTo(0.02, 1e-4));
    expect((c.top - a.bottom) * p.tall, closeTo(0.02, 1e-4));
    expect(b.right, closeTo(0.96, 1e-4));
  });

  test('a slanted cut keeps the same gap', () {
    // Two triangles with the gap along the middle.
    final p = page('2-7', gap: 0.06, rim: 0, ratio: 1);
    final [a, b] = p.cells;
    Offset at(Part c, int i) {
      final n = (c['points']! as List).cast<double>(), r = placeOf(c);
      return Offset(r.left + n[i * 2] * r.width, r.top + n[i * 2 + 1] * r.height);
    }

    // The long side of the first one is off the line from corner to corner by half a gap.
    double off(Offset o) => (o.dx + o.dy - 1).abs() / 1.41421356;
    expect(off(at(a, 1)), closeTo(0.03, 1e-3));
    expect(off(at(a, 2)), closeTo(0.03, 1e-3));
    expect(off(at(b, 0)), closeTo(0.03, 1e-3));
    expect(at(a, 0), Offset.zero);
  });

  test('photos keep their windows when the layout changes, and those without one wait', () {
    var p = page('4-1');
    p = p.with_('cells', [
      for (final (i, c) in p.cells.indexed) {...c, 'shot': 's$i', 'zoom': 1.5},
    ]);
    final two = arranged(p.make('layout', '2-1'));
    expect(two.cells.map((c) => c['shot']), ['s0', 's1']);
    expect(two.aside.map((c) => c['shot']), ['s2', 's3']);
    final five = arranged(two.make('layout', '5-1'));
    expect(five.cells.map((c) => c['shot']), ['s0', 's1', 's2', 's3', null]);
    expect(five.cells.first['zoom'], 1.5);
    expect(five.aside, isEmpty);
  });

  test('free photos stay where they are when gaps change', () {
    final p = freed(page('4-1'));
    expect(p.free, isTrue);
    expect(p.cells.every((c) => c['edge'] != null), isTrue);
    expect(arranged(p.make('gap', 0.1)).cells, p.cells);
    final back = arranged(p.make('free', null));
    expect(placeOf(back.cells.first), placeOf(page('4-1').cells.first));
  });
}
