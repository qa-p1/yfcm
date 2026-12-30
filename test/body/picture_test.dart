import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/body/painter.dart';
import 'package:yfcm/body/picture.dart';
import 'package:yfcm/core/cameras.dart';

void main() {
  final all = readCameras(File('assets/cameras.jsonl').readAsStringSync());

  Future<void> show(WidgetTester t, Widget child) =>
      t.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: child));

  /// Pictures are made outside of the time of the test.
  Future<void> finish(WidgetTester t, BodyCache cache, int drawn) async {
    for (var i = 0; i < 400 && cache.length < drawn; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump();
    }
    await t.pumpAndSettle();
  }

  Widget grid(BodyCache cache, Iterable<Camera> cameras) => Wrap(
    children: [for (final c in cameras) BodyPicture(c, size: 48, cache: cache, key: ValueKey(c.id))],
  );

  testWidgets('a body is drawn once and then only copied', (t) async {
    final cache = BodyCache();
    addTearDown(cache.clear);
    await show(t, grid(cache, all.take(6)));
    expect(tester(t), everyElement(isFalse));
    await finish(t, cache, 6);
    expect(cache.drawn, 6);
    expect(tester(t), everyElement(isTrue));

    // Away and back again: there at once, and nothing is drawn.
    await show(t, const SizedBox());
    await show(t, grid(cache, all.take(6)));
    expect(tester(t), everyElement(isTrue));
    await t.pumpAndSettle();
    expect(cache.drawn, 6);
  });

  testWidgets('two that ask for the same get one drawing', (t) async {
    final cache = BodyCache();
    addTearDown(cache.clear);
    await show(
      t,
      Row(
        textDirection: TextDirection.ltr,
        children: [for (var i = 0; i < 3; i++) BodyPicture(all[0], size: 40, cache: cache)],
      ),
    );
    await finish(t, cache, 1);
    expect(cache.drawn, 1);
    expect(tester(t), everyElement(isTrue));
  });

  testWidgets('the cache keeps to its room and throws away what was not used for longest', (t) async {
    // 48 px at 3 pixels each are 144 by 108: 62208 bytes.
    final cache = BodyCache(room: 62208 * 3);
    addTearDown(cache.clear);
    await t.runAsync(() async {
      for (final c in all.take(5)) {
        (await cache.draw(BodySketch.of(c), 144))!.dispose();
      }
    });
    expect(cache.length, 3);
    expect(cache.bytes, lessThanOrEqualTo(cache.room));
    expect(cache.ready(BodySketch.of(all[0]), 144), isNull);
    cache.ready(BodySketch.of(all[4]), 144)!.dispose();
  });

  testWidgets('a large body is painted at once and is a picture soon after', (t) async {
    final cache = BodyCache();
    addTearDown(cache.clear);
    final painted = find.descendant(of: find.byType(BodyPicture), matching: find.byType(CustomPaint));
    await show(t, Center(child: BodyPicture(all[0], size: 400, cache: cache)));
    expect(painted, findsOneWidget);
    await finish(t, cache, 1);
    expect(painted, findsNothing);
    expect(tester(t), [true]);
  });

  testWidgets('what has scrolled away is not drawn', (t) async {
    final cache = BodyCache();
    addTearDown(cache.clear);
    await show(t, grid(cache, all.take(20)));
    await show(t, grid(cache, all.skip(30).take(1)));
    await finish(t, cache, 1);
    expect(cache.drawn, lessThan(4));
  });

  testWidgets('the back holds the live picture exactly in its window', (t) async {
    final cache = BodyCache();
    addTearDown(cache.clear);
    const live = Key('live');
    await show(
      t,
      Center(
        child: SizedBox(
          width: 300,
          height: 534,
          child: BodyBack(
            all[0],
            cache: cache,
            child: const SizedBox.expand(key: live),
          ),
        ),
      ),
    );
    await finish(t, cache, 1);
    final window = BodyPainter.layoutOf(BodySketch.of(all[0], BodySide.back)).picture;
    final at = t.getRect(find.byKey(live)), from = t.getTopLeft(find.byType(BodyBack));
    expect(at.width, closeTo(window.width * 3, 0.01));
    expect(at.left - from.dx, closeTo(window.left * 3, 0.01));
    expect(at.top - from.dy, closeTo(window.top * 3, 0.01));
  });
}

/// Which of the shown bodies have their picture.
List<bool> tester(WidgetTester t) => [
  for (final e in find.byType(BodyPicture).evaluate())
    find.descendant(of: find.byElementPredicate((x) => x == e), matching: find.byType(RawImage)).evaluate().isNotEmpty,
];
