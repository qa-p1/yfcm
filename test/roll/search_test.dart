import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/place.dart';
import 'package:yfcm/core/seen.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/search.dart';
import 'package:yfcm/roll/search_page.dart';

import '../help/app.dart';
import 'collections_test.dart' show ways;
import 'sorting_test.dart' show shot;

class NoCable extends SystemEyes {
  const NoCable();
  @override
  Future<bool> charging() async => false;
}

void main() {
  final now = DateTime(2026, 5, 9);
  final all = [
    findable(
      shot(0, at: DateTime(2026, 5, 9, 8), heart: true, albums: ['Hampta Pass']),
      cameraName: 'marigold',
      kind: 'film',
      now: now,
      seen: const Seen(of: 1, colours: {'green': 0.4, 'grey': 0.2}, sky: 0.3, faces: 2, words: ['mountain', 'outdoor']),
    ),
    findable(
      shot(1, at: DateTime(2025, 12, 31, 22)),
      cameraName: 'ruby',
      kind: 'compact',
      town: 'Indore, India',
      now: now,
      seen: const Seen(of: 1, colours: {'black': 0.6, 'red': 0.1}, light: 0.2),
    ),
    findable(
      shot(2, at: DateTime(2024, 5, 31, 13)),
      cameraName: 'mono',
      kind: 'mono',
      now: now,
    ),
  ];
  List<String> ask(String words) => [for (final s in found(all, words)) s.id];

  test('photos are found by what people type', () {
    expect(ask(''), isEmpty);
    expect(ask('may'), ['s0', 's2']);
    expect(ask('May 2026'), ['s0']);
    expect(ask('photos from the 31 december'), ['s1']);
    expect(ask('today'), ['s0']);
    expect(ask('marigold'), ['s0']);
    expect(ask('mari'), ['s0']);
    expect(ask('red'), ['s1']);
    expect(ask('grey'), isEmpty, reason: 'a fifth of grey is on every photo');
    expect(ask('black and white'), ['s2']);
    expect(ask('hampta pass'), ['s0']);
    expect(ask('indore'), ['s1']);
    expect(ask('people'), ['s0']);
    expect(ask('hill'), ['s0']);
    expect(ask('night'), ['s1']);
    expect(ask('sky green heart'), ['s0']);
    expect(ask('sky red'), isEmpty);
    expect(ask('3'), isEmpty, reason: '3 is not 31');
    expect(ask('banana'), isEmpty);
  });

  test('only what is true for some photos is offered', () {
    expect(
      offers(all).map((o) => o.$1),
      containsAll(['heart', 'face', 'sky', 'night', 'morning', 'red', 'green', 'dark']),
    );
    expect(offers([all.first]), isEmpty);
  });

  /// Photos of the samples on the disk, as finished ones.
  Places samples(List<String> names) {
    final places = tempPlaces();
    fillRoll(places, names.length, from: DateTime(2024, 5, 4));
    final folders = places.shots.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('view.jpg'));
    final by = {for (final f in folders) f.path.split('-1200').last.split('-').first: f};
    for (final (i, n) in names.indexed) {
      for (final to in [by['$i']!.path, by['$i']!.path.replaceAll('view.jpg', 'original.jpg')]) {
        File('assets/samples/$n.jpg').copySync(to);
      }
    }
    return places;
  }

  test('the library looks at photos, keeps what it saw, and waits for a cable unless somebody asks', () async {
    final places = samples(['coffee', 'night', 'house']);
    ProviderContainer open() {
      final c = ProviderContainer(
        overrides: [placesProvider.overrideWithValue(places), systemEyesProvider.overrideWithValue(const NoCable())],
      );
      addTearDown(c.dispose);
      return c;
    }

    final c = open();
    await c.read(shotsProvider.notifier).ready;
    final keeper = c.read(seenProvider.notifier);
    keeper.enough();
    keeper.watch();
    expect(c.read(seenProvider).all, isEmpty);
    await keeper.ask();
    final all = c.read(seenProvider).all;
    expect(all.length, 3);
    final [coffee, night, house] = [for (final s in c.read(shotsProvider)) all[s.id]!];
    expect(coffee.colours.keys, containsAll(['orange', 'red']));
    expect(coffee.edge, lessThan(6.4));
    expect(night.light, lessThan(house.light));
    expect(house.sky, greaterThan(0.15));
    expect(coffee.faces, isNull);
    await keeper.save();
    // The next start knows it already.
    expect(open().read(seenProvider).all.length, 3);
    keeper.forget([c.read(shotsProvider).first.id]);
    expect(c.read(seenProvider).all.length, 2);
  });

  for (final (size, words) in [
    (const Size(320, 568), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('typing finds photos, and a tap on a word does too, at $size', (t) async {
      asPhone(t, size: size, words: words);
      final places = samples(['coffee', 'night', 'house']);
      await t.pumpWidget(
        inApp(
          const SearchPage(),
          places: places,
          others: ways,
          overrides: [
            systemEyesProvider.overrideWithValue(const NoCable()),
            worldProvider.overrideWith((_) => World.read(File('assets/world.map').readAsBytesSync())),
          ],
        ),
      );
      final red = find.bySemanticsLabel('Red, 1 photo');
      await onDisk(t, until: red);
      expect(find.text('What are you looking for?'), findsOneWidget);
      // All three were looked at.
      for (var i = 0; i < 100 && find.textContaining('Looking at').evaluate().isNotEmpty; i++) {
        await onDisk(t);
      }
      await t.ensureVisible(red);
      await t.tap(red);
      await t.pumpAndSettle();
      expect(find.text('1 photo'), findsOneWidget);
      await t.enterText(find.byType(EditableText), '2024 may');
      await t.pumpAndSettle();
      expect(find.text('3 photos'), findsOneWidget);
      await t.enterText(find.byType(EditableText), 'banana');
      await t.pumpAndSettle();
      expect(find.text('Nothing fits'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
