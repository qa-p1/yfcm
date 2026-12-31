import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/collections_page.dart';
import 'package:yfcm/roll/grid_page.dart';
import 'package:yfcm/roll/moments.dart';
import 'package:yfcm/roll/roll_page.dart';

import '../help/app.dart';

/// Every page that the roll leads to, so that a test can walk through it.
Map<String, Widget Function(GoRouterState)> ways = {
  '/roll/:id': (s) => RollPage(start: s.pathParameters['id']!, within: s.extra as List<String>?),
  '/album': (s) => AlbumPage(name: s.uri.queryParameters['name'] ?? '', roll: s.uri.queryParameters['roll']),
  '/collections': (_) => const CollectionsPage(),
  '/bin': (_) => const BinPage(),
};

/// Changes what the disk says about shots before the app starts.
void tell(Places places, void Function(int i, Map<String, Object?> shot) how) {
  final index = places.file('index.json');
  final all = jsonDecode(index.readAsStringSync()) as Map<String, Object?>;
  for (final (i, v) in all.values.indexed) {
    how(i, v! as Map<String, Object?>);
  }
  index.writeAsStringSync(jsonEncode(all));
}

void main() {
  test('one year ago is one year ago, also around new year', () {
    Shot at(DateTime t) => Shot(id: '$t', folder: '', taken: t, original: 'o.jpg', camera: 'ruby');
    final now = DateTime(2026, 1, 1, 9);
    expect(memoryOf([at(DateTime(2025, 12, 31))], now), isNull);
    final m = memoryOf([at(DateTime(2024, 12, 31, 23)), at(DateTime(2023, 1, 1))], now)!;
    expect((m.words, m.shots.length), ('One year ago', 1));
    expect(memoryOf([at(DateTime(2023, 1, 2))], now)!.words, '3 years ago');
    expect(memoryOf([at(DateTime(2023, 1, 4))], now), isNull);
    expect(memoryOf([at(DateTime(2024, 2, 29))], DateTime(2025, 2, 28))!.years, 1);
  });

  for (final (size, words) in [
    (const Size(320, 568), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('albums are made, filled, opened and taken apart at $size', (t) async {
      asPhone(t, size: size, words: words);
      final places = tempPlaces();
      fillRoll(places, 4, from: DateTime(2024, 5, 4));
      tell(places, (i, s) => s['albums'] = [if (i < 2) 'Goa']);
      await t.pumpWidget(inApp(const CollectionsPage(), places: places, others: ways));
      await onDisk(t);
      expect(find.bySemanticsLabel('Goa, 2 photos'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Goa, 2 photos'));
      await t.pumpAndSettle();
      expect(find.text('3 to 4 May 2024'), findsOneWidget);
      await t.tap(find.text('New photos go here'));
      await t.pumpAndSettle();
      expect(find.text('Remember its camera'), findsOneWidget);
      // One photo becomes the cover.
      final second = find.bySemanticsLabel(RegExp('^Photo with ruby, 3 May'));
      if (second.evaluate().isEmpty) await t.drag(find.byType(CustomScrollView), const Offset(0, -200));
      await t.pumpAndSettle();
      await t.longPress(second);
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('More'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Make it the cover'));
      await t.tap(find.text('Make it the cover'));
      await t.pumpAndSettle();
      await t.drag(find.byType(CustomScrollView), const Offset(0, 400));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Change the album'));
      await t.pumpAndSettle();
      await t.tap(find.text('Take the album apart'));
      await t.pumpAndSettle();
      await t.tap(find.text('Take it apart'));
      await onDisk(t, until: find.text('Collections'));
      expect(find.bySemanticsLabel(RegExp('^Goa')), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('the bin says how long, gives back and empties itself', (t) async {
    asPhone(t);
    final places = tempPlaces();
    fillRoll(places, 3, from: DateTime(2024, 5, 4));
    final gone = DateTime.now().subtract(const Duration(days: 28, hours: 2));
    tell(places, (i, s) => s['gone'] = i == 0 ? null : gone.toIso8601String());
    await t.pumpWidget(inApp(const BinPage(), places: places, others: ways));
    await onDisk(t);
    expect(find.text('2 d'), findsNWidgets(2));
    await t.tap(find.bySemanticsLabel(RegExp('^Photo with ruby, 3 May')));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Bring back'));
    await onDisk(t);
    expect(find.text('2 d'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Empty the bin'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete for good'));
    await onDisk(t, until: find.text('The bin is empty'));
    expect(places.shots.listSync(recursive: true).where((f) => f.path.endsWith('original.jpg')), hasLength(2));
  });
}
