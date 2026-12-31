import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/photo.dart' as rust;
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/place.dart';
import 'package:yfcm/core/seen.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/map_page.dart';
import 'package:yfcm/roll/roll_page.dart';
import 'package:yfcm/roll/world_view.dart';

import '../help/app.dart';
import 'collections_test.dart' show tell, ways;
import 'search_test.dart' show NoCable;
import 'sorting_test.dart' show shot;

class TestPlace extends Whereabouts {
  TestPlace({this.says = 'ok', this.at = const Spot(22.7196, 75.8577)});
  String says;
  Spot? at;
  final followed = <bool>[];
  @override
  Future<bool> can() async => true;
  @override
  Future<String> allow() async => says;
  @override
  Future<void> follow(bool on) async => followed.add(on);
  @override
  Future<Spot?> here() async => at;
}

void main() {
  final world = World.read(File('assets/world.map').readAsBytesSync());
  const size = Size(390, 844);

  test('the flat map and the round earth agree', () {
    for (final s in const [Spot(22.72, 75.86), Spot(-33.9, 151.2), Spot(0, 0), Spot(70, -150)]) {
      final back = Flat.back(Flat.at(s));
      expect(back.to(s), lessThan(0.001));
    }
    final eye = Eye.over([Flat.at(const Spot(22.72, 75.86)), Flat.at(const Spot(32.2, 77.2))], size);
    final a = eye.see(Flat.at(const Spot(22.72, 75.86)), size), b = eye.see(Flat.at(const Spot(32.2, 77.2)), size);
    expect(a.dy, greaterThan(b.dy), reason: 'north is up');
    expect((Offset.zero & size).deflate(40).contains(a), isTrue);
    expect((Offset.zero & size).deflate(40).contains(b), isTrue);
    // What is under the finger stays there.
    final near = eye.zoom(3, a, size);
    expect((near.see(Flat.at(const Spot(22.72, 75.86)), size) - a).distance, lessThan(0.01));
    // Nobody falls off the world.
    final far = eye.zoom(0.0001, a, size);
    expect(far.place(Offset.zero, size).dx, greaterThanOrEqualTo(-0.01));
    expect(far.move(const Offset(5000, 5000), size).place(Offset.zero, size).dx, greaterThanOrEqualTo(-0.01));
  });

  test('photos that lie on each other are one heap, and come apart when one goes closer', () {
    final all = [
      (shot(0), Flat.at(const Spot(22.72, 75.86))),
      (shot(1), Flat.at(const Spot(22.75, 75.90))),
      (shot(2), Flat.at(const Spot(15.55, 73.75))),
    ];
    expect([for (final h in heaps(all, 0.5)) h.shots.length], [3]);
    expect([for (final h in heaps(all, 20)) h.shots.length], [2, 1]);
    expect(heaps(all, 200).length, 3);
    // Neighbours in two cells of the grid are still one heap.
    final many = [for (var i = 0; i < 2000; i++) (shot(i), Offset(1000 + i / 1000, 1000))];
    expect(heaps(many, 10).length, 1);
  });

  test('a new photo gets its place after it is safe, and only while places are on', () async {
    final places = tempPlaces();
    final where = TestPlace();
    final c = ProviderContainer(
      overrides: [placesProvider.overrideWithValue(places), whereaboutsProvider.overrideWithValue(where)],
    );
    addTearDown(c.dispose);
    final shots = c.read(shotsProvider.notifier);
    await shots.ready;
    c.listen(placeKeeperProvider, (_, _) {});
    Future<Shot> take({Map<String, Object?> rest = const {}}) async {
      final now = DateTime.now(), f = shots.folder(at: now);
      File('${f.path}/original.jpg').writeAsBytesSync(File('assets/samples/coffee.jpg').readAsBytesSync());
      File('${f.path}/recipe.json').writeAsStringSync('{"version":3,"camera":"ruby","p":{},"seed":1}');
      final s = Shot.read(f.path, {
        'taken': now.toIso8601String(),
        'original': 'original.jpg',
        'camera': 'ruby',
        ...rest,
      });
      await shots.add(s);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      return shots.now(s.id)!;
    }

    expect((await take()).spot, isNull);
    c.read(settingsProvider.notifier).set(placeSetting, true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final s = await take();
    expect(s.spot, const Spot(22.7196, 75.8577));
    expect((await take(rest: {'from': 'IMG_1.jpg'})).spot, isNull, reason: 'it was not taken here');
    // The finished copy says it too.
    c.read(darkroomProvider.notifier).develop(s.id);
    await c.read(darkroomProvider.notifier).idle();
    final f = jsonDecode((await rust.facts(path: '${places.pictures!.path}/yfcm-${s.id}.jpg'))!) as Map;
    expect((f['place'] as List).cast<num>().first, closeTo(22.7196, 1e-4));
    c.read(settingsProvider.notifier).set(placeSetting, false);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(where.followed.last, isFalse);
    expect((await take()).spot, isNull);
  });

  for (final (size, words) in [(const Size(320, 568), 1.6), (size, 1.0), (const Size(1280, 800), 1.0)]) {
    testWidgets('the map asks first, shows photos, and opens them at $size', (t) async {
      asPhone(t, size: size, words: words);
      final places = tempPlaces();
      fillRoll(places, 4, from: DateTime(2024, 5, 4));
      tell(places, (i, s) {
        if (i < 3) s['place'] = i < 2 ? [22.72 + i / 100, 75.86] : [35.68, 139.69];
      });
      final where = TestPlace(says: 'refused');
      await t.pumpWidget(
        inApp(
          const MapPage(),
          places: places,
          others: ways,
          overrides: [
            worldProvider.overrideWith((_) => world),
            whereaboutsProvider.overrideWithValue(where),
            systemEyesProvider.overrideWithValue(const NoCable()),
          ],
        ),
      );
      await onDisk(t);
      await t.ensureVisible(find.text('Turn places on'));
      await t.tap(find.text('Turn places on'));
      await t.pumpAndSettle();
      expect(find.textContaining('yfcm may not know the place'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      where.says = 'ok';
      await t.tap(find.text('Turn places on'));
      await onDisk(t);
      expect(find.bySemanticsLabel('Map with 3 photos'), findsOneWidget);
      final indore = find.bySemanticsLabel('Indore, India, 2 photos');
      await t.tap(indore);
      await t.pumpAndSettle();
      expect(find.text('Indore, India'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Go there'));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('^Indore, India, 1 photo')), findsNWidgets(2));
      await t.drag(find.byType(CustomPaint).last, const Offset(60, 30), warnIfMissed: false);
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel(RegExp('^Photo from')).first);
      await t.pumpAndSettle();
      expect(t.widget<RollPage>(find.byType(RollPage)).within!.length, 2);
      expect(t.takeException(), isNull);
    });
  }
}
