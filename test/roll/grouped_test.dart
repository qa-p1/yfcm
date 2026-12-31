import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/roll/grouped_grid.dart';

void main() {
  test('every square that is seen is asked for, and no other row', () {
    final dice = Random(3);
    final counts = [for (var i = 0; i < 40; i++) dice.nextInt(23)];
    final all = GroupedLayout(counts, columns: 4, wide: 390, head: 50);
    expect(all.children, counts.fold<int>(0, (a, b) => a + b) + 40);
    final places = [for (var i = 0; i < all.children; i++) all.getGeometryForChildIndex(i)];
    expect(places.last.scrollOffset + places.last.mainAxisExtent, lessThanOrEqualTo(all.high));
    for (var top = 0.0; top < all.high - 700; top += 37) {
      final (a, b) = (all.getMinChildIndexForScrollOffset(top), all.getMaxChildIndexForScrollOffset(top + 700));
      for (final (i, g) in places.indexed) {
        final seen = g.scrollOffset + g.mainAxisExtent > top + 2 && g.scrollOffset < top + 700;
        if (seen) expect(i, inInclusiveRange(a, b), reason: 'at $top');
        // One row before or after may come along.
        final far = g.scrollOffset + g.mainAxisExtent < top - 110 || g.scrollOffset > top + 700 + 110;
        if (far) expect(i >= a && i <= b, isFalse, reason: '$i at $top');
      }
    }
    expect(all.groupOf(0), (0, -1));
    expect(all.groupOf(counts[0] + 2), (1, counts[1] == 0 ? -1 : 0));
  });

  test('fifty thousand squares are found at once', () {
    final all = GroupedLayout([for (var i = 0; i < 5000; i++) 10], columns: 3, wide: 390, head: 50);
    final watch = Stopwatch()..start();
    for (var i = 0; i < 10000; i++) {
      all.getMinChildIndexForScrollOffset(all.high * i / 10000);
    }
    expect(watch.elapsedMilliseconds, lessThan(200));
  });
}
