import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/around/glance.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/links.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/core/slots.dart';

import '../help/app.dart';
import '../help/shelf.dart';

Shot _shot(String id, DateTime at, {bool heart = false, int seen = 1, DateTime? gone}) => Shot(
  id: id,
  folder: '/x/$id',
  taken: at,
  original: 'original.jpg',
  camera: 'ruby',
  heart: heart,
  seen: seen,
  gone: gone,
);

void main() {
  test('the small table keeps the corners of the big one', () {
    final text = StringBuffer('TITLE "x"\nLUT_3D_SIZE 17\nDOMAIN_MIN 0.0 0.0 0.0\n');
    for (var b = 0; b < 17; b++) {
      for (var g = 0; g < 17; g++) {
        for (var r = 0; r < 17; r++) {
          text.writeln('${r / 16} ${g / 16} ${b / 16}');
        }
      }
    }
    final small = nineSteps('$text');
    expect(small, hasLength(9 * 9 * 9 * 3));
    expect(small.sublist(0, 6), [0, 0, 0, 32, 0, 0]);
    expect(small.sublist(small.length - 3), [255, 255, 255]);
  });

  final now = DateTime(2026, 12, 30, 9);

  test('the last photo is one that can be seen', () {
    final g = Glance.of(testCameras, [
      _shot('new', DateTime(2026, 12, 30), seen: 0),
      _shot('bin', DateTime(2026, 12, 29), gone: now),
      _shot('old', DateTime(2026, 12, 28)),
    ], now);
    expect(g.last!.id, 'old');
    expect(g.cameras, hasLength(4));
  });

  test('the menu of a computer holds links that yfcm knows', () {
    final menu = GlanceKeeper.menu(Glance.of(testCameras, const [], now));
    expect(menu.take(4).map((e) => e.first), testCameras.take(4).map((c) => c.name));
    for (final e in menu) {
      expect(YfLink.read(e.last), isNotNull, reason: e.last);
    }
  });

  test('a memory is from the same day of another year, over the end of the year, and one with a heart wins', () {
    final g = Glance.of(const [], [
      _shot('today', DateTime(2026, 12, 30)),
      _shot('a', DateTime(2025, 12, 30, 8)),
      _shot('b', DateTime(2024, 12, 30, 8), heart: true),
      _shot('c', DateTime(2025, 1, 2)),
    ], now);
    expect(g.memories['12-30']!.id, 'b');
    expect(g.memories['01-02']!.id, 'c');
    expect(Glance.said(g.memories['12-30']!, now), '2 years ago');
    expect(Glance.said(g.memories['01-02']!, DateTime(2027, 1, 2)), '2 years ago');
    // On other days one that was loved long ago, with its day.
    expect(g.memories['12-31']!.id, 'b');
    expect(Glance.said(g.memories['12-31']!, DateTime(2026, 12, 31)), 'December 30, 2024');
  });

  test('without photos there is nothing to show, and it says so', () {
    final g = Glance.of(const [], const [], now);
    expect(g.last, isNull);
    expect(g.memories, isEmpty);
  });

  test('the folder has what its list names and nothing else', () async {
    final places = tempPlaces();
    fillRoll(places, 3);
    final c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(Settings.new),
        bodyPngProvider.overrideWithValue((_, _) async => tinyJpeg),
        ...shelfOverrides().cast(),
      ],
    );
    addTearDown(c.dispose);
    final keeper = Provider(GlanceKeeper.new);
    final shots = c.read(shotsProvider);
    final k = c.read(keeper);
    await k.write(Glance(cameras: testCameras.take(2).toList(), last: shots[0], memories: {'12-30': shots[1]}), now);
    await k.write(Glance(cameras: testCameras.take(1).toList(), last: shots[2]), now);
    final said = jsonDecode(File('${k.folder.path}/glance.json').readAsStringSync()) as Map<String, Object?>;
    final names = {
      'glance.json',
      (said['last']! as Map<String, Object?>)['picture'],
      for (final c in said['cameras']! as List<Object?>) (c! as Map<String, Object?>)['picture'],
    };
    expect({for (final f in k.folder.listSync()) f.uri.pathSegments.last}, names);
    expect(names, hasLength(3));
  });
}
