import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/friends.dart';
import 'package:yfcm/core/place.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/core/slots.dart';
import 'package:yfcm/roll/tools.dart';

import '../help/app.dart';
import 'sorting_test.dart' show shot;

void main() {
  test('a yf app is found by its own entry, wherever it lies', () async {
    final home = tempPlaces().data;
    File('${home.path}/b/io.github.qap1.yfgo.desktop').createSync(recursive: true);
    File('${home.path}/a/io.github.qap1.other.desktop').createSync(recursive: true);
    final f = Friends(applications: ['${home.path}/a', '${home.path}/b']);
    expect(await f.there(), {Friend.yfgo});
    expect(await f.give(Friend.yfvp, path: '/x.mp4'), isFalse);
    expect(Friends.geo(const Spot(-22.5, 75.123456789)), 'geo:-22.500000,75.123457');
  }, skip: !Platform.isLinux);

  test('only what is here and fits the photo is offered', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('yfcm/capture'),
      (_) async => null,
    );
    final day = DateTime(2026, 5, 9);
    final plain = shot(0, at: day),
        placed = shot(1, at: day).copyWith(
          rest: {
            'place': const [22.7, 75.9],
          },
        );
    final film = Shot(id: 'f', folder: '/f', taken: day, original: 'original.mp4', camera: 'ruby');
    Future<List<String>> offered(Set<Friend> there, Shot s) async {
      final c = ProviderContainer(
        overrides: [
          placesProvider.overrideWithValue(tempPlaces()),
          friendsThereProvider.overrideWith((ref) => there),
          shotToolsProvider.overrideWith(rollTools),
        ],
      );
      addTearDown(c.dispose);
      await c.read(friendsThereProvider.future);
      return [
        for (final t in c.read(shotToolsProvider))
          if (t.can([s])) t.name,
      ];
    }

    expect(await offered(const {}, placed), ['To another device']);
    expect(await offered(Friend.values.toSet(), plain), ['To another device', 'A note in yfme']);
    expect(await offered(Friend.values.toSet(), placed), ['To another device', 'Show in yfgo', 'A note in yfme']);
    expect(await offered(Friend.values.toSet(), film), ['To another device', 'Open in yfvp']);
  });
}
