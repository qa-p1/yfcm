// Light, focus and white by hand: what the camera is told, and what watches over it.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/scope.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/pro/by_hand.dart';
import 'package:yfcm/core/pro/scope.dart';
import 'package:yfcm/core/pro/steady.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';

import '../help/app.dart';
import '../help/camera.dart';

class _ByHand extends TestCamera {
  @override
  Future<List<Lens>> lenses() async => const [
    Lens(
      id: 'wide',
      side: Side.back,
      factor: 1,
      maxZoom: 15,
      pro: ProCan(
        iso: (50, 3200),
        shutter: (1 / 8000, 0.5),
        focus: true,
        kelvin: (2500, 9000),
        meters: {...Meter.values},
      ),
    ),
    Lens(
      id: 'ultra',
      side: Side.back,
      factor: 0.5,
      pro: ProCan(iso: (40, 1600), shutter: (1 / 8000, 0.5)),
    ),
    Lens(id: 'front', side: Side.front, factor: 1),
  ];
}

ScopeNow counted({double blown = 0}) => ScopeNow(
  red: Uint32List(256),
  green: Uint32List(256),
  blue: Uint32List(256),
  bright: Uint32List(256),
  wave: Uint32List(128 * 64),
  blown: blown,
  drowned: 0,
  middle: Float32List.fromList([0.2, 0.2, 0.2]),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _ByHand camera;
  late ProviderContainer c;
  var blown = 0.0;

  setUp(() {
    blown = 0;
    camera = _ByHand();
    c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(tempPlaces()),
        captureProvider.overrideWithValue(camera),
        openLiveProvider.overrideWithValue((_, _) async => TestLive()),
        camerasProvider.overrideWith((ref) async => readCameras(File('assets/cameras.jsonl').readAsStringSync())),
        scopeReaderProvider.overrideWithValue((_) => counted(blown: blown)),
      ],
    );
    addTearDown(c.dispose);
  });

  Future<Shooter> opened() async {
    final s = c.read(shooterProvider.notifier);
    await s.open();
    await Future<void>.delayed(Duration.zero);
    return s;
  }

  test('what is set by hand reaches the camera, as far as the lens can do it', () async {
    final s = await opened();
    c
        .read(byHandProvider.notifier)
        .change((a) => a.copyWith(iso: () => 6400, shutter: () => 1 / 250, focus: () => 0.4));
    c.read(askProvider);
    await Future<void>.delayed(Duration.zero);
    expect(camera.told.last.pro.iso, 3200);
    expect(camera.told.last.pro.shutter, 1 / 250);
    expect(camera.told.last.pro.focus, 0.4);
    // The wide lens has a smaller range and stands still.
    s.zoom(0.5);
    expect(camera.told.last.pro.iso, 1600);
    expect(camera.told.last.pro.focus, null);
    // The front can do nothing of it.
    await s.turnAround();
    expect(camera.told.last.pro, const ProAsk());
  });

  test('settings that a lens does not know fall back to the usual ones', () {
    const ask = ProAsk(kind: PhotoKind.max, format: PhotoFormat.heif10, size: 48, meter: Meter.spot);
    expect(ask.within(const ProCan()), const ProAsk());
    const can = ProCan(kinds: {PhotoKind.max}, formats: {PhotoFormat.heif10}, sizes: [12, 48], meters: {Meter.spot});
    expect(ask.within(can), ask);
  });

  test('focus and light go to two places, and come together again', () async {
    final s = await opened();
    s.focus((0.5, 0.5));
    expect(camera.told.last.lightAt, camera.told.last.focusAt);
    s.measure((0.9, 0.1));
    expect(camera.told.last.focusAt, (0.5, 0.5));
    expect(camera.told.last.lightAt!.$2, closeTo(0.1, 1e-6));
    // Another place to focus leaves the light alone.
    s.focus((0.2, 0.5));
    expect(camera.told.last.lightAt!.$2, closeTo(0.1, 1e-6));
    s.measure(null);
    expect(camera.told.last.lightAt, camera.told.last.focusAt);
    s.letGo();
    expect((c.read(shooterProvider).at, c.read(shooterProvider).lightAt), (null, null));
  });

  test('the guard takes light away while white is lost, and gives it back', () async {
    await opened();
    c.read(settingsProvider.notifier).set(meterSetting, 'highlights');
    final guard = c.read(guardProvider.notifier);
    blown = 0.2;
    guard
      ..look()
      ..look();
    expect(c.read(shooterProvider).guarded, closeTo(-1, 1e-9));
    c.read(askProvider);
    expect(camera.told.last.ev, closeTo(-1, 1e-9));
    blown = 0.004;
    guard.look();
    expect(c.read(shooterProvider).guarded, closeTo(-1, 1e-9), reason: 'a lamp may be white');
    blown = 0;
    for (var i = 0; i < 20; i++) {
      guard.look();
    }
    expect(c.read(shooterProvider).guarded, closeTo(0, 1e-9));
    c.read(settingsProvider.notifier).set(meterSetting, 'whole');
    c.read(guardProvider);
    expect(c.read(shooterProvider).guarded, closeTo(0, 1e-9));
  });

  group('the calmest moment', () {
    /// When the photo is taken, in milliseconds after the press, for a movement over time.
    int taken(double Function(int ms) speed) {
      final m = CalmMoment();
      for (var t = 0; t < 4000; t += 10) {
        if (m.now(speed(t), Duration(milliseconds: t))) return t;
      }
      return -1;
    }

    test('is now when the hand is still', () => expect(taken((_) => 0.2), 0));
    test('is the low point of a hand that sways', () {
      // The lowest speed is reached every 600 ms, first after 400.
      final at = taken((t) => 1.5 + ((t - 400).abs() % 600) / 30);
      expect(at, inInclusiveRange(380, 460));
    });
    test('comes after a second and a half in any case', () => expect(taken((t) => 60 - t / 100), 1500));
    test('one wrong number is no calm', () {
      expect(taken((t) => t == 200 ? 0 : 60 - t / 100), 1500);
    });
  });

  test('a press waits for the calm moment, and only when that was asked for', () async {
    final sway = StreamController<double>.broadcast();
    c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(tempPlaces()),
        captureProvider.overrideWithValue(camera),
        openLiveProvider.overrideWithValue((_, _) async => TestLive()),
        camerasProvider.overrideWith((ref) async => readCameras(File('assets/cameras.jsonl').readAsStringSync())),
        swayProvider.overrideWithValue(sway.stream),
        settingsProvider.overrideWith(() => Settings(const {'steady': true})),
      ],
    );
    addTearDown(c.dispose);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('yfcm/capture'),
      (_) async => 'ok',
    );
    final s = await opened();
    s.press();
    sway.add(20);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect((camera.taken, c.read(calmingProvider)), (0, true));
    sway.add(0.1);
    sway.add(0.1);
    sway.add(0.1);
    sway.add(0.1);
    sway.add(0.1);
    sway.add(0.1);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect((camera.taken, c.read(calmingProvider)), (1, false));
  });

  test('a shape of own numbers lies or stands as it says', () {
    final ruby = readCameras(File('assets/cameras.jsonl').readAsStringSync()).firstWhere((c) => c.id == 'ruby');
    expect(
      shapeOf(ruby, const {
        'shape': 'own',
        'ownShape': [21, 9],
      }),
      closeTo(21 / 9, 1e-9),
    );
    expect(
      shapeOf(ruby, const {
        'shape': 'own',
        'ownShape': [2, 5],
      }, lying: true),
      closeTo(0.4, 1e-9),
    );
    expect(shapeOf(ruby, const {'shape': '16:9'}), closeTo(16 / 9, 1e-9));
    expect(shapeOf(ruby, const {'shape': '9:16'}), closeTo(9 / 16, 1e-9));
  });

  test('numbers are said as they stand on cameras', () {
    expect([1 / 8000, 1 / 247, 1 / 60, 0.5, 1.0, 2.5, 30.0].map(shutterWords), [
      '1/8000',
      '1/250',
      '1/60',
      '0.5 s',
      '1 s',
      '2.5 s',
      '30 s',
    ]);
  });
}
