import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/seen.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/grid_page.dart';
import 'package:yfcm/roll/mine.dart';
import 'package:yfcm/roll/mine_page.dart';
import 'package:yfcm/roll/word.dart';
import 'package:yfcm/roll/word_page.dart';
import 'package:yfcm/roll/year_page.dart';

import '../help/app.dart';
import 'collections_test.dart' show tell, ways;
import 'search_test.dart' show NoCable;

Shot shot(String id, DateTime at, {bool heart = false, String camera = 'ruby', Map<String, Object?> rest = const {}}) =>
    Shot(
      id: id,
      folder: '/$id',
      taken: at,
      original: 'original.jpg',
      camera: camera,
      seen: 1,
      heart: heart,
      rest: rest,
    );

void main() {
  group('words', () {
    final words = File('assets/words.txt').readAsLinesSync();

    test('there are 365, each once, each one word', () {
      expect(words.length, 365);
      expect(words.toSet().length, 365);
      expect(words.every(RegExp(r'^[a-z]+$').hasMatch), isTrue);
    });

    test('a day has one word at any hour, and no word comes twice in a year', () {
      expect(wordOf(DateTime(2027, 3, 28, 0, 1), words), wordOf(DateTime(2027, 3, 28, 23, 59), words));
      expect({for (var i = 0; i < 365; i++) wordOf(DateTime(2027, 1, 1 + i), words)}.length, 365);
      expect(wordOf(DateTime(2020), words), isNotEmpty);
    });
  });

  group('numbers', () {
    test('cameras, hours, days and light are counted, and what was brought in is not', () {
      final m = Mine.of(
        [
          shot('a', DateTime(2026, 5, 4, 18), heart: true),
          shot('b', DateTime(2026, 5, 4, 19), camera: 'ruby~soft'),
          shot('c', DateTime(2026, 6, 1, 8), camera: 'frost'),
          shot('d', DateTime(2020, 6, 1, 3), rest: const {'from': 'x.jpg'}),
          shot('e', DateTime(2026, 6, 2, 18), camera: 'none'),
        ],
        const {'a': Seen(of: 1, iso: 50), 'b': Seen(of: 1, iso: 1600), 'c': Seen(of: 1)},
      );
      expect((m.photos, m.hearts, m.days), (4, 1, 3));
      expect(m.since, DateTime(2026, 5, 4, 18));
      expect(m.cameras, [('ruby', 2), ('frost', 1)]);
      expect(m.hour, 18);
      expect(m.best, (DateTime(2026, 5, 4), 2));
      expect(m.light, (1, 0, 1));
      expect(Mine.of(const [], const {}).hour, isNull);
    });
  });

  group('a year', () {
    test('hearts come first, days are spread, and bursts give one', () {
      final y = YearOf.of(2026, [
        for (var i = 0; i < 40; i++) shot('m$i', DateTime(2026, 5, 4, 12, 0, i)),
        shot('h', DateTime(2026, 5, 4, 12, 0, 50), heart: true),
        shot('x', DateTime(2026, 5, 9)),
        shot('z', DateTime(2026, 11, 9)),
        shot('old', DateTime(2025, 11, 9)),
      ], const {});
      expect([for (final m in y.months) m.month], [5, 11]);
      expect(y.months.first.count, 42);
      expect([for (final s in y.months.first.picks) s.id], ['h', 'x']);
      expect(y.cover!.id, 'h');
      expect([for (final s in y.best(2)) s.id], ['h', 'z']);
      expect(yearsOf([shot('a', DateTime(2024)), shot('b', DateTime(2026))]), [2026, 2024]);
    });

    test('rows are full and cut nothing', () {
      final rows = rowsOf([0.75, 0.75, 1.5, 0.75, 1.0], (r) => r, 400);
      expect([for (final (_, r) in rows) ...r], [0.75, 0.75, 1.5, 0.75, 1.0]);
      for (final (high, r) in rows.take(rows.length - 1)) {
        expect(high * r.fold(0.0, (a, b) => a + b) + 4 * (r.length - 1), closeTo(400, 0.01));
      }
    });
  });

  group('pages', () {
    Future<Places> open(
      WidgetTester t,
      Widget page, {
      Size? size,
      double words = 1,
      Map<String, Object?> set = const {},
      void Function(Places)? how,
    }) async {
      asPhone(t, size: size ?? const Size(390, 844), words: words);
      final places = tempPlaces();
      final now = DateTime.now();
      fillRoll(places, 5, from: DateTime(now.year, now.month, now.day, 0, 30));
      how?.call(places);
      await t.pumpWidget(
        inApp(
          page,
          places: places,
          settings: set,
          others: {...ways, '/word': (_) => const WordPage()},
          overrides: [systemEyesProvider.overrideWithValue(const NoCable())],
        ),
      );
      await onDisk(t);
      return places;
    }

    for (final (size, words) in const [(Size(390, 844), 1.0), (Size(320, 568), 1.6), (Size(1280, 800), 1.0)]) {
      testWidgets('all three fit at ${size.width} with words of $words', (t) async {
        await open(t, const MinePage(), size: size, words: words);
        expect(find.text('Your numbers'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('ruby, 5 photos')), findsOneWidget);
        await open(t, const YearPage(), size: size, words: words);
        expect(find.text('${DateTime.now().year}'), findsWidgets);
        await open(t, const WordPage(), size: size, words: words, set: const {'dayWord': true});
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('the word is off until it is turned on, and then the roll says it', (t) async {
      final word = wordOf(DateTime.now(), File('assets/words.txt').readAsLinesSync());
      final said = '${word[0].toUpperCase()}${word.substring(1)}';
      await open(t, const GridPage());
      expect(find.textContaining(said), findsNothing);
      await open(t, const WordPage());
      expect(find.text(said), findsNothing);
      await t.tap(find.text('A word each day'));
      await onDisk(t, until: find.text(said));
      await open(t, const GridPage(), set: const {'dayWord': true});
      await t.tap(find.text('Today: $said'));
      await t.pumpAndSettle();
      // The photo of today is chosen for it.
      await t.tap(find.bySemanticsLabel(RegExp('^Choose the photo of 0:30')));
      await onDisk(t);
      final ref = ProviderScope.containerOf(t.element(find.byType(WordPage)));
      expect(ref.read(wordShotsProvider).single.word, word);
    });

    testWidgets('only one photo of a day has its word', (t) async {
      await open(
        t,
        const WordPage(),
        set: const {'dayWord': true},
        how: (places) => tell(places, (i, s) {
          if (i > 1) return;
          final now = DateTime.now();
          s['taken'] = DateTime(now.year, now.month, now.day, 0, 10 + i).toIso8601String();
          if (i == 0) s['word'] = 'old';
        }),
      );
      await t.tap(find.bySemanticsLabel(RegExp('^Choose the photo of 0:11')));
      await onDisk(t);
      final ref = ProviderScope.containerOf(t.element(find.byType(WordPage)));
      expect(ref.read(wordShotsProvider).single.taken.minute, 11);
    });
  });
}
