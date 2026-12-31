// What the shelf adds to the camera at work: other looks while it runs, chance, two cameras, comparing, and games.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/beside.dart';
import 'package:yfcm/core/bridge/api/live.dart' show Comes;
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/closet.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/look/extras.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/core/waiting.dart';

import '../help/app.dart';
import '../help/camera.dart';
import '../help/shelf.dart';

/// Nothing is developed here, only written down.
class _Quiet extends Darkroom {
  final asked = <String>[];
  @override
  void develop(String id) => asked.add(id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestCamera camera;
  late TestLive live;
  late ProviderContainer c;

  Shooter shooter() => c.read(shooterProvider.notifier);
  Settings settings() => c.read(settingsProvider.notifier);
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));

  Future<void> start({Map<String, Object?> set = const {}, Future<void>? opens}) async {
    final Places places = tempPlaces();
    camera = TestCamera();
    live = TestLive();
    c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(() => Settings(set)),
        camerasProvider.overrideWith((_) async => testCameras),
        secretCamerasProvider.overrideWith((_) async => testSecrets),
        captureProvider.overrideWithValue(camera),
        darkroomProvider.overrideWith(_Quiet.new),
        openLiveProvider.overrideWithValue((_, recipe) async {
          live.looks.add((recipe: recipe, comes: Comes.atOnce, ms: 0));
          await opens;
          return live;
        }),
      ],
    );
    addTearDown(c.dispose);
    c
      ..listen(shooterProvider, (_, _) {})
      ..listen(besideProvider, (_, _) {});
    final open = shooter().open();
    if (opens == null) {
      await open;
      await settle();
    }
  }

  test('another camera runs over the picture in 300 ms, its own slider does not', () async {
    await start(
      set: {
        'favourites': ['ruby', 'frost', 'peach'],
        'camera': 'ruby',
      },
    );
    c.read(chosenProvider.notifier).step(1);
    await settle();
    expect((live.looks.last.recipe.camera, live.looks.last.comes, live.looks.last.ms), ('frost', Comes.toLeft, 300));
    c.read(chosenProvider.notifier).step(-1);
    await settle();
    expect((live.looks.last.recipe.camera, live.looks.last.comes), ('ruby', Comes.toRight));
    settings().set(tweaks, {
      'ruby': {'strength': 0.5},
    });
    await settle();
    expect((live.now.strength, live.looks.last.comes, live.looks.last.ms), (0.5, Comes.atOnce, 0));
  });

  test('what is chosen while the live picture opens is not forgotten', () async {
    final opens = Completer<void>();
    await start(set: {'camera': 'ruby'}, opens: opens.future);
    await settle();
    c.read(chosenProvider.notifier).use(testCameras[3]);
    opens.complete();
    await settle();
    expect(live.now.camera, testCameras[3].id);
  });

  test('a camera that was found is there from the first picture', () async {
    await start(
      set: {
        'camera': 'cellar',
        'found': ['cellar'],
      },
    );
    expect(live.looks.first.recipe.camera, 'cellar');
  });

  test('with luck every shot has another camera, and the look on the screen is the look of the photo', () async {
    await start(set: {'camera': 'ruby', 'luck': true});
    final seen = <String>[];
    for (var i = 0; i < 6; i++) {
      final shown = live.now.camera;
      final shot = await shooter().shoot();
      await settle();
      expect((await shot!.recipe()).camera, shown);
      seen.add(shown);
    }
    expect(seen.toSet().length, 6);
  });

  test('a second camera is in the live picture and in the photo, with its share', () async {
    await start(set: {'camera': 'ruby'});
    settings().set(secondSetting, {'camera': 'plate', 'mix': 0.3});
    await settle();
    final said = live.now.rest['second']! as Map<String, Object?>;
    expect((said['camera'], said['mix']), ('plate', 0.3));
    final shot = await shooter().shoot();
    expect(((await shot!.recipe()).rest['second'] as Map)['camera'], 'plate');
    // The same camera twice is one camera.
    settings().set(secondSetting, {'camera': 'ruby', 'mix': 0.3});
    await settle();
    expect(live.now.rest['second'], isNull);
  });

  test('comparing puts another look on the right of the line, and holding takes the look away', () async {
    await start(set: {'camera': 'ruby'});
    final beside = c.read(besideProvider.notifier)..against('plate');
    await settle();
    expect((live.sides.last.recipe!.camera, live.sides.last.at), ('plate', 0.5));
    beside.to(0.8);
    await settle();
    expect(live.lines.last, 0.8);
    beside.bare(on: true);
    await settle();
    expect((live.sides.last.recipe!.strength, live.sides.last.at), (0, 0));
    beside.bare(on: false);
    await settle();
    expect((live.sides.last.recipe!.camera, live.sides.last.at), ('plate', 0.8));
    // What is set for the next photo is on both sides.
    settings().set(extrasSetting, {
      'stamp': {'style': 'orange', 'date': '1999-01-01T10:00'},
    });
    await settle();
    expect(live.sides.last.recipe!.rest['stamp'], containsPair('date', '1999-01-01T10:00'));
    settings().set(flashSetting, 'on');
    await settle();
    expect(shooter().flashes, isTrue);
    expect(live.sides.last.recipe!.rest['flash'], live.now.rest['flash'].runtimeType == Null ? isNull : isNotNull);
    beside.close();
    await settle();
    expect(live.sides.last.recipe, isNull);
    // Photos never have the other half.
    expect((await (await shooter().shoot())!.recipe()).camera, 'ruby');
  });

  test('the mirror of the front camera is what the photo will be, and focus lands where the finger was', () async {
    await start(set: {'camera': 'ruby', 'mirror': true, 'shape': '3:4'});
    await shooter().turnAround();
    expect(live.shapes.last.mirror, isTrue);
    shooter().focus((0.2, 0.5));
    final mirrored = camera.told.last.focusAt!.$1;
    settings().set(mirrorSetting, false);
    await settle();
    expect(live.shapes.last.mirror, isFalse);
    shooter().focus((0.2, 0.5));
    expect(camera.told.last.focusAt!.$1, closeTo(1 - mirrored, 1e-6));
    expect((await (await shooter().shoot())!.recipe()).rest['mirror'], isNull);
  });

  test('a roll of twelve hides its photos until it is full, and everything is on the disk before that', () async {
    await start(set: {'camera': 'ruby', 'film': 12});
    for (var i = 0; i < 11; i++) {
      await shooter().shoot();
    }
    expect(c.read(shotsProvider).length, 11);
    expect(c.read(rollProvider), isEmpty);
    expect((c.read(darkroomProvider.notifier) as _Quiet).asked.length, 11);
    await shooter().shoot();
    await settle();
    expect(c.read(rollProvider).length, 12);
    await shooter().shoot();
    expect(c.read(rollProvider).length, 12);
    await developNow(c.read(shotsProvider.notifier), c.read(shotsProvider));
    expect(c.read(rollProvider).length, 13);
  });

  test('a roll that was begun is developed when the next photo is on another one', () async {
    await start(set: {'camera': 'ruby', 'film': 12});
    await shooter().shoot();
    await shooter().shoot();
    settings().set(filmSetting, 24);
    // Only looking at the choices develops nothing.
    expect(c.read(rollProvider), isEmpty);
    expect(c.read(newestWaitsProvider), isTrue);
    await shooter().shoot();
    expect(c.read(rollProvider).length, 2);
    settings().set(filmSetting, 0);
    await shooter().shoot();
    expect(c.read(rollProvider).length, 4);
    expect(c.read(newestWaitsProvider), isFalse);
  });

  test('a full roll stays developed when one of its photos is deleted', () async {
    await start(set: {'camera': 'ruby', 'film': 12});
    for (var i = 0; i < 12; i++) {
      await shooter().shoot();
    }
    final shots = c.read(shotsProvider.notifier);
    await shots.remove([c.read(rollProvider).first]);
    expect(c.read(rollProvider).length, 11);
    // The next one is on a new roll.
    await shooter().shoot();
    expect(c.read(rollProvider).length, 11);
    expect(c.read(waitsProvider).length, 1);
  });

  test('another size of roll ends no wait for a time', () async {
    await start(set: {'camera': 'ruby', 'film': 24, 'wait': 'tomorrow'});
    await shooter().shoot();
    settings().set(filmSetting, 0);
    await shooter().shoot();
    expect(c.read(rollProvider), isEmpty);
    expect(c.read(waitsProvider).length, 2);
  });

  test('only instant cameras fade in, and shaking or one press ends it', () async {
    final instant = testCameras.firstWhere((c) => c.group == 'instant');
    await start(set: {'camera': 'ruby', 'fade': true});
    await shooter().shoot();
    expect(c.read(fadingProvider), isEmpty);
    c.read(chosenProvider.notifier).use(instant);
    final shot = await shooter().shoot();
    expect(c.read(fadingProvider).keys, [shot!.id]);
    final before = c.read(fadingProvider)[shot.id]!;
    c.read(fadingProvider.notifier).shake(1);
    expect(c.read(fadingProvider)[shot.id] ?? 1, greaterThan(before));
    c.read(fadingProvider.notifier).atOnce(shot.id);
    expect(c.read(fadingProvider), isEmpty);
  });

  test('when a photo appears', () {
    final noon = DateTime(2026, 12, 31, 12);
    expect(dueAt('off', noon), isNull);
    expect(dueAt('hour', noon), DateTime(2026, 12, 31, 13));
    expect(dueAt('tonight', noon), DateTime(2026, 12, 31, 21));
    expect(dueAt('tonight', DateTime(2026, 12, 31, 22)), DateTime(2027));
    expect(dueAt('tomorrow', noon), DateTime(2027, 1, 1, 9));
  });
}
