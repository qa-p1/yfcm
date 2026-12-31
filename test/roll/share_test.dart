import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yfcm/core/bridge/api/photo.dart' as rust;
import 'package:yfcm/core/files/import.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/give.dart';
import 'package:yfcm/core/place.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/make_sheet.dart';

import '../help/app.dart';

Future<Map<String, Object?>> facts(File f) async =>
    jsonDecode(await rust.facts(path: f.path) ?? '{}') as Map<String, Object?>;

/// The strong button for two photos. Computers without a sheet of their own show the files.
final sendTwo = Platform.isLinux || Platform.isWindows ? 'Show 2 files' : 'Send 2 photos';

void main() {
  test('a small file is small with everything around the photo', () {
    const w = GiveWish(small: true, shape: 0.5625);
    expect(w.sideOf(4 / 3), 1152);
    expect(w.sideOf(0.5), 2048);
    expect(const GiveWish(small: true).sideOf(0.75), 2048);
    expect(const GiveWish(shape: 1).sideOf(0.75), 0);
  });

  group('files for other apps', () {
    late ProviderContainer c;
    late Shot shot;
    PhotoGiver giver() => c.read(photoGiverProvider);

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      c = ProviderContainer(
        overrides: [
          placesProvider.overrideWithValue(tempPlaces()),
          settingsProvider.overrideWith(() => Settings({'saveFinished': false})),
        ],
      );
      addTearDown(c.dispose);
      final (shots, _) = await c.read(importerProvider).add([File('assets/samples/lane.jpg')]);
      final s = shots.single;
      shot = (await c
          .read(shotsProvider.notifier)
          .change(s.id, (x) => x.copyWith(rest: {...x.rest, 'place': const Spot(22.72, 75.86).write()})))!;
    });

    test('the finished photo keeps its place to itself until it is asked', () async {
      final [f] = await giver().files([shot], const GiveWish());
      expect((await facts(f))['place'], isNull);
      expect(p.basename(f.path), contains(shot.id));
      final [g] = await giver().files([shot], const GiveWish(place: true));
      final at = Spot.read((await facts(g))['place'])!;
      expect((at.north - 22.72).abs() + (at.east - 75.86).abs(), lessThan(0.001));
    });

    test('without data the name of the file says nothing either', () async {
      final [f] = await giver().files([shot], const GiveWish(data: false));
      expect(p.basename(f.path), 'yfcm-photo.jpg');
      final said = await facts(f);
      expect((said['camera'], said['taken'], said['iso']), (null, null, null));
    });

    test('a shape for an app holds the whole photo', () async {
      final [f] = await giver().files([
        shot,
      ], const GiveWish(shape: 0.5625, small: true, around: '#ffffff', place: true));
      final d = await decodeImageFromList(await f.readAsBytes());
      expect((d.width / d.height - 0.5625).abs(), lessThan(0.002));
      expect(d.height, lessThanOrEqualTo(2048));
      expect((await facts(f))['place'], isNotNull);
    });

    test('the original goes as it is, and says less when asked', () async {
      final [f] = await giver().files([shot], const GiveWish(original: true, place: true));
      final [g] = await giver().files([shot], const GiveWish(original: true, data: false));
      expect((await facts(f))['place'], isNotNull);
      expect(await facts(g), isNot(contains('place')));
      expect(File(shot.originalPath).lengthSync(), File('assets/samples/lane.jpg').lengthSync());
    });

    test('several get names of their own, and it can be stopped', () async {
      final again = [shot, shot, shot];
      final all = await giver().files(again, const GiveWish(data: false));
      expect({for (final f in all) f.path}.length, 3);
      final few = await giver().files(again, const GiveWish(), goOn: (done) => done < 1);
      expect(few, isEmpty);
    });
  });

  group('the sheet', () {
    late List<List<String>> sent;

    Future<Places> open(WidgetTester t, {Size size = const Size(390, 844), double words = 1}) async {
      sent = [];
      asPhone(t, size: size, words: words);
      final places = tempPlaces();
      fillRoll(places, 2);
      await t.pumpWidget(
        inApp(
          Consumer(
            builder: (context, ref, _) => GestureDetector(
              onTap: () => openMake(context, ref, ref.read(rollProvider), title: 'Share'),
              child: const Text('go'),
            ),
          ),
          places: places,
          overrides: [
            photoGiverProvider.overrideWith((ref) => Wishes(ref)),
            sharerProvider.overrideWithValue((paths) async => sent.add(paths)),
          ],
        ),
      );
      await t.tap(find.text('go'));
      await onDisk(t);
      return places;
    }

    testWidgets('a tap on the strong button sends the finished photos', (t) async {
      await open(t);
      await t.tap(find.text(sendTwo));
      await onDisk(t);
      expect(sent.last, ['finished', 'finished']);
      expect(find.text('Share'), findsNothing);
    });

    testWidgets('choices go along, and the shape is remembered for the next time', (t) async {
      await open(t);
      await t.ensureVisible(find.bySemanticsLabel('Shape, Story 9:16'));
      await t.tap(find.bySemanticsLabel('Shape, Story 9:16'));
      await t.pumpAndSettle();
      expect(find.text('Around it'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Around it, White'));
      await t.tap(find.bySemanticsLabel('Camera data'));
      await t.pumpAndSettle();
      await t.tap(find.text(sendTwo));
      await onDisk(t);
      expect(sent.last.first, 'story #ffffff no data');
      await t.tap(find.text('go'));
      await onDisk(t);
      expect(find.text('Around it'), findsOneWidget);
    });

    testWidgets('it fits on a small phone with large words', (t) async {
      await open(t, size: const Size(320, 568), words: 1.6);
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.bySemanticsLabel('Shape, Square'));
      await t.tap(find.bySemanticsLabel('Shape, Square'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });
}

/// Says what was asked for in place of making files.
class Wishes extends PhotoGiver {
  Wishes(super.ref);

  @override
  Future<List<File>> files(List<Shot> shots, GiveWish w, {bool Function(int done)? goOn}) async => [
    for (final _ in shots) File(w.shape == 0 ? 'finished' : 'story ${w.around}${w.data ? '' : ' no data'}'),
  ];
}
