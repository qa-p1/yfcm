import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/sight.dart' as rust;
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/originals.dart';
import 'package:yfcm/core/room.dart';
import 'package:yfcm/core/seen.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/doubles.dart';
import 'package:yfcm/roll/grid_page.dart';
import 'package:yfcm/roll/room_page.dart';
import 'package:yfcm/roll/same_page.dart';

import '../help/app.dart';
import 'collections_test.dart' show ways;
import 'search_test.dart' show NoCable;
import 'sorting_test.dart' show shot;

void main() {
  group('doubles', () {
    Seen seen(String sign, {double edge = 2, int tone = 100}) =>
        Seen(of: 1, sign: sign.padRight(32, '0'), fields: base64Encode(List.filled(48, tone)), edge: edge);
    final day = DateTime(2026, 5, 9, 12);

    test('the same picture is found years apart, and nearly the same within a moment', () {
      final all = [
        shot(0, at: day),
        shot(1, at: day.add(const Duration(minutes: 1))),
        shot(2, at: DateTime(2023)),
        shot(3, at: day.add(const Duration(minutes: 2))),
        shot(4, at: DateTime(2022)),
      ];
      final eyes = {
        's0': seen('ffff0000ffff00001234', edge: 3),
        // Ten bits more: only near because it was taken a moment later.
        's1': seen('ffff03ffffff00001234', edge: 2),
        's2': seen('ffff0001ffff00001234', edge: 5),
        's3': seen('0f0f0f0f0f0f0f0f0f0f'),
        // The same signs and quite another colour.
        's4': seen('ffff0000ffff00001234', tone: 190),
      };
      final [g] = doubles(all, eyes);
      expect([for (final s in g) s.id], ['s1', 's0', 's2'], reason: 'the sharpest first');
      expect(doubles([for (final s in all) s.copyWith(heart: s.id == 's2')], eyes).single.first.id, 's2');
      expect(doubles(all, const {}), isEmpty);
    });

    test('ten thousand photos are compared in a moment', () {
      var v = 7;
      String hex() =>
          [for (var i = 0; i < 32; i++) ((v = v * 1103515245 + 12345 & 0x7FFFFFFF) >> 16 & 15).toRadixString(16)]
              .join();
      final all = [for (var i = 0; i < 10000; i++) shot(i, at: day.subtract(Duration(minutes: i * 7)))];
      final eyes = {for (final s in all) s.id: seen(hex())};
      final clock = Stopwatch()..start();
      expect(doubles(all, eyes).length, lessThan(3));
      expect(clock.elapsedMilliseconds, lessThan(3000));
    });

    test('a blurred photo with a heart is meant that way', () {
      final all = [shot(0), shot(1, heart: true), shot(2)];
      final eyes = {'s0': seen('1', edge: 9), 's1': seen('2', edge: 9), 's2': seen('3', edge: 2)};
      expect([for (final s in blurred(all, eyes, 6.4)) s.id], ['s0']);
    });
  });

  group('originals', () {
    test('go only when the person said so, and never those of films, pages and hearts', () {
      final now = DateTime(2026, 5, 9);
      Shot old(int days, {bool heart = false, Map<String, Object?> rest = const {}, String camera = 'ruby'}) => Shot(
        id: 'x',
        folder: '',
        taken: now.subtract(Duration(days: days)),
        original: 'original.jpg',
        camera: camera,
        seen: 1,
        heart: heart,
        rest: rest,
      );
      expect(mayGo(old(900), KeepOriginals.all, now), isFalse);
      expect(mayGo(old(8), KeepOriginals.hearts, now), isTrue);
      expect(mayGo(old(6), KeepOriginals.hearts, now), isFalse);
      expect(mayGo(old(900, heart: true), KeepOriginals.hearts, now), isFalse);
      expect(mayGo(old(31, heart: true), KeepOriginals.month, now), isTrue);
      expect(mayGo(old(29), KeepOriginals.month, now), isFalse);
      expect(mayGo(old(99, rest: {'page': 'collage'}), KeepOriginals.month, now), isFalse);
      expect(mayGo(old(99, rest: {'flat': true}), KeepOriginals.month, now), isFalse);
      expect(mayGo(old(99, camera: 'none'), KeepOriginals.month, now), isFalse);
      expect(mayGo(old(99).copyWith(gone: () => now), KeepOriginals.month, now), isFalse);
    });

    late Places places;
    ProviderContainer open(KeepOriginals keep) {
      final c = ProviderContainer(
        overrides: [
          placesProvider.overrideWithValue(places),
          settingsProvider.overrideWith(() => Settings({'originals': keep.name})),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    void sample() {
      places = tempPlaces();
      fillRoll(places, 1, from: DateTime(2024, 5, 4));
      final f = places.shots
          .listSync(recursive: true)
          .whereType<File>()
          .firstWhere((f) => f.path.endsWith('original.jpg'));
      File('assets/samples/coffee.jpg').copySync(f.path);
      File('${f.parent.path}/original.dng').writeAsBytesSync([1, 2, 3]);
      File(
        '${f.parent.path}/recipe.json',
      ).writeAsStringSync('{"version":3,"camera":"ruby","p":{"sat":0,"mono":1,"mw":[30,59,11]},"seed":1,"shape":1.0}');
    }

    test('the finished picture stands for the original, looks the same, and comes back after a crash', () async {
      sample();
      final c = open(KeepOriginals.hearts);
      await c.read(shotsProvider.notifier).ready;
      final before = await c.read(darkroomProvider.notifier).finished(c.read(shotsProvider).single);
      expect(await c.read(originalsProvider.notifier).letGo(), 1);
      final s = c.read(shotsProvider).single;
      expect((s.original, s.raw, s.camera, s.isFlat), ('finished.jpg', null, 'ruby', true));
      final names = {for (final f in Directory(s.folder).listSync()) f.uri.pathSegments.last};
      expect(names, {'finished.jpg', 'recipe.json', 'recipe-before.json', 'shot.json', 'view.jpg'});
      // Developed anew it is the same picture: the look is not laid over it twice.
      final now = await c.read(darkroomProvider.notifier).finished(s);
      expect(now.path, isNot(before.path));
      final one = await rust.sightOf(view: before.path), two = await rust.sightOf(view: now.path);
      expect(two.sign, one.sign);
      expect(two.light, closeTo(one.light, 0.003));
      expect((one.chroma < 0.004, two.chroma < 0.004), (true, true));
      expect(await c.read(originalsProvider.notifier).letGo(), 0, reason: 'once is enough');
    });

    test('what broke off in the middle is finished by the next start', () async {
      sample();
      var c = open(KeepOriginals.all);
      await c.read(shotsProvider.notifier).ready;
      final s = c.read(shotsProvider).single;
      File('assets/samples/cat.jpg').copySync('${s.folder}/finished.jpg');
      places.file('letting-go.json').writeAsStringSync(jsonEncode({'id': s.id}));
      expect(await c.read(originalsProvider.notifier).letGo(), 0);
      expect(c.read(shotsProvider).single.original, 'finished.jpg');
      expect(places.file('letting-go.json').existsSync(), isFalse);
      expect(File('${s.folder}/original.jpg').existsSync(), isFalse);
      expect((await c.read(shotsProvider).single.recipe()).camera, 'none');
    });

    test('a finished picture that is broken leaves the original where it is', () async {
      sample();
      final c = open(KeepOriginals.month);
      await c.read(shotsProvider.notifier).ready;
      final s = c.read(shotsProvider).single;
      File(s.originalPath).writeAsBytesSync([0xFF, 0xD8, 1, 2]);
      expect(await c.read(originalsProvider.notifier).letGo(), 0);
      expect(File(s.originalPath).existsSync(), isTrue);
      expect(c.read(shotsProvider).single.original, 'original.jpg');
    });
  });

  test('room is counted by kind, and only what can be made again is freed', () async {
    final places = tempPlaces();
    fillRoll(places, 2);
    final c = ProviderContainer(overrides: [placesProvider.overrideWithValue(places)]);
    addTearDown(c.dispose);
    await c.read(shotsProvider.notifier).ready;
    final [a, b] = c.read(shotsProvider);
    File('${a.folder}/original.dng').writeAsBytesSync(List.filled(5000, 1));
    File('${places.data.path}/private/x/a')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(700, 1));
    final old = DateTime.now().subtract(const Duration(hours: 1));
    for (final (name, n) in [('ready/1-0/yfcm-a.jpg', 9000), ('samples/x.jpg', 100), ('seen.json', 50)]) {
      File('${places.cache.path}/$name')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(n, 1))
        ..setLastModifiedSync(old);
    }
    File('${places.cache.path}/out/now.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    await c.read(shotsProvider.notifier).change(b.id, (s) => s.copyWith(gone: () => DateTime.now()));
    final room = await c.read(roomProvider.future);
    expect(room[RoomFor.raw], 5000);
    expect(room[RoomFor.hidden], 700);
    expect(room[RoomFor.again], 9153);
    expect(room[RoomFor.bin], greaterThan(tinyJpeg.length * 2));
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(await freeRoom(places), 9100);
    expect(File('${places.cache.path}/out/now.jpg').existsSync(), isTrue);
    expect(File('${places.cache.path}/seen.json').existsSync(), isTrue);
    expect(File(a.originalPath).existsSync(), isTrue);
  });

  for (final (size, words) in [
    (const Size(320, 568), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('room and doubles on the page at $size', (t) async {
      asPhone(t, size: size, words: words);
      final places = tempPlaces();
      fillRoll(places, 3, from: DateTime(2024, 5, 4));
      final views = [
        for (final f in places.shots.listSync(recursive: true).whereType<File>())
          if (f.path.endsWith('.jpg')) f,
      ];
      for (final f in views) {
        File('assets/samples/${f.path.contains('-12002-') ? 'night' : 'coffee'}.jpg').copySync(f.path);
      }
      await t.pumpWidget(
        inApp(
          const RoomPage(),
          places: places,
          others: {...ways, '/same': (_) => const SamePage(), '/bin': (_) => const BinPage()},
          overrides: [systemEyesProvider.overrideWithValue(const NoCable())],
        ),
      );
      await onDisk(t, until: find.text('Originals of photos'));
      await t.scrollUntilVisible(find.text('Keep all for 30 days'), 200, scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Keep all for 30 days'));
      await onDisk(t, until: find.text('Let originals go?'));
      expect(find.textContaining('Now this is true for 3 photos'), findsOneWidget);
      await t.ensureVisible(find.text('Keep them all'));
      await t.pumpAndSettle();
      await t.tap(find.text('Keep them all'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Doubles and blurred photos'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Doubles and blurred photos'));
      final put = find.text('Put 1 photo into the bin');
      await onDisk(t, until: put);
      final best = find.bySemanticsLabel(RegExp('the sharpest'));
      await onDisk(t, until: best);
      expect(best, findsOneWidget);
      await t.tap(put);
      await onDisk(t, until: find.text('Nothing to clear up'));
      expect(t.takeException(), isNull);
    });
  }
}
