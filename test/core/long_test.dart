// Long light from the press to the roll, with the real engine and the camera made of scenes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/live.dart' as rust;
import 'package:yfcm/core/bridge/api/photo.dart' as rust;
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/capture/fake.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/long.dart';
import 'package:yfcm/core/modes.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';
import 'package:yfcm/core/shots.dart';

import '../help/app.dart';
import '../help/camera.dart';

/// A live picture of the engine without a screen of Flutter.
class _Live extends TestLive {
  _Live(this.id);
  @override
  final int id;
}

/// Tells what it was asked to hold.
class _Fake extends FakeCapture {
  _Fake({super.scene}) : super(scenes: 'test/scenes');
  final held = <double?>[];
  @override
  Future<void> set(CaptureSettings settings) {
    held.add(settings.hold);
    return super.set(settings);
  }
}

void main() {
  final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
  late ProviderContainer c;
  late Places places;
  late _Fake camera;

  setUpAll(Rust.ready);

  Future<void> start({int scene = 0, Map<String, Object?> settings = const {}}) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    places = tempPlaces();
    camera = _Fake(scene: scene);
    var live = 0;
    c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(() => Settings({'camera': 'clear', 'saveFinished': false, ...settings})),
        captureProvider.overrideWithValue(camera),
        camerasProvider.overrideWith((_) async => cameras),
        openLiveProvider.overrideWithValue(
          (shape, recipe) async => _Live(live = await rust.liveOpen(shape: shape, recipe: recipe.write())),
        ),
      ],
    );
    addTearDown(() async {
      await camera.close();
      await rust.liveClose(id: live);
      c.dispose();
    });
    c
      ..listen(shooterProvider, (_, _) {})
      ..listen(longProvider, (_, _) {})
      ..listen(darkroomProvider, (_, _) {});
    await c.read(shooterProvider.notifier).open();
    await until(() => c.read(shooterProvider).capture.runs);
  }

  test('a press begins it, time ends it, and a shot with its light is in the roll', () async {
    await start();
    final long = c.read(longProvider.notifier);
    unawaited(long.press(LongWay.smooth, (_) => 1.2));
    await until(() => c.read(longProvider).runs);
    expect(c.read(runProvider).busy, isTrue);
    expect(camera.held.last, LongWay.smooth.frame);
    await until(() => c.read(shotsProvider).isNotEmpty);
    await until(() => !c.read(longProvider).runs);
    final shot = c.read(shotsProvider).single;
    expect((shot.original, shot.rest['long']), ('original.dng', 'smooth'));
    expect(c.read(runProvider).busy, isFalse);
    expect(camera.held.last, isNull);
    await c.read(darkroomProvider.notifier).idle();
    expect(File(shot.viewPath).lengthSync(), greaterThan(10000));
    final facts = jsonDecode((await rust.facts(path: shot.originalPath))!) as Map<String, Object?>;
    expect(facts['shutter'], greaterThan(1.0));
    expect((facts['taken']! as String).length, 19);
  });

  test('a second press ends it early and keeps what is there', () async {
    await start();
    final long = c.read(longProvider.notifier);
    unawaited(long.press(LongWay.lights, (_) => 600));
    await until(() => (c.read(longProvider).now?.frames ?? 0) > 1);
    // It is on the disk long before the end.
    final folder = places.shots.listSync(recursive: true).whereType<Directory>().last;
    await until(() => File('${folder.path}/original.dng').existsSync());
    expect(File('${folder.path}/recipe.json').existsSync(), isTrue);
    await long.press(LongWay.lights, (_) => 600);
    expect(c.read(shotsProvider).single.original, 'original.dng');
  });

  test('a camera that goes away ends it with a photo', () async {
    await start();
    unawaited(c.read(longProvider.notifier).press(LongWay.empty, (_) => 600));
    await until(() => (c.read(longProvider).now?.frames ?? 0) > 1);
    await c.read(shooterProvider.notifier).close();
    await until(() => !c.read(longProvider).runs);
    expect(c.read(shotsProvider), hasLength(1));
  });

  test('in the dark the shutter joins some seconds by itself, and only when it is wanted', () async {
    await start(scene: 1);
    expect(c.read(nightProvider), 5);
    c.read(settingsProvider.notifier).set(nightSetting, false);
    expect(c.read(nightProvider), 0);
    c.read(settingsProvider.notifier).set(nightSetting, true);
    c.read(shooterProvider.notifier).press();
    await until(() => (c.read(longProvider).now?.frames ?? 0) > 1);
    expect(c.read(longProvider).way, LongWay.night);
    c.read(shooterProvider.notifier).press();
    await until(() => c.read(shotsProvider).isNotEmpty);
    expect(c.read(shotsProvider).single.rest['long'], 'night');
  });

  test('how long a night is', () {
    CaptureState dark(double iso, double shutter, {bool dark = true}) =>
        CaptureState(status: CaptureStatus.running, dark: dark, iso: iso, shutter: shutter);
    double on(CaptureState s, {FlashMode flash = FlashMode.off, bool natural = false}) =>
        nightFor(s, on: true, flash: flash, natural: natural);
    expect(on(dark(100, 1 / 60, dark: false)), 0);
    expect(on(dark(1200, 1 / 50)), 0, reason: 'when it is only dim, the merged photo of the system is better');
    expect(on(dark(1600, 1 / 24)), 2);
    expect(on(dark(6400, 1 / 15)), 8);
    expect(on(dark(6400, 1 / 15), flash: FlashMode.on), 0);
    expect(on(dark(6400, 1 / 15), natural: true), 0);
  });
}

Future<void> until(bool Function() what) async {
  for (var i = 0; i < 1500 && !what(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(what(), isTrue, reason: 'it never came');
}
