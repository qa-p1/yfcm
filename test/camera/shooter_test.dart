// The camera at work, with a camera made for the test instead of the plugin, and the real engine.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/errors.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';
import 'package:yfcm/core/shots.dart';

import '../help/app.dart';

class _Camera implements Capture {
  final _states = StreamController<CaptureState>.broadcast();
  final told = <CaptureSettings>[];
  final opened = <Lens>[];
  int taken = 0;
  int quarters = 0;
  Duration slow = Duration.zero;
  Object? broken;
  CaptureStatus opens = CaptureStatus.running;

  void say(CaptureState s) => _states.add(s);
  @override
  Stream<CaptureState> get states => _states.stream;
  @override
  Stream<Press> get buttons => const Stream.empty();
  @override
  Stream<void> get moved => const Stream.empty();
  @override
  Stream<double> get tilt => const Stream.empty();
  @override
  Future<List<Lens>> lenses() async => const [
    Lens(id: 'wide', side: Side.back, factor: 1, flash: true, maxZoom: 15),
    Lens(id: 'ultra', side: Side.back, factor: 0.5),
    Lens(id: 'front', side: Side.front, factor: 1),
  ];
  @override
  Future<void> open(Lens lens, int live, CaptureSettings settings) async {
    opened.add(lens);
    told.add(settings);
    // As on a phone: the sensor lies on its side.
    say(CaptureState(status: opens, wide: 4000, high: 3000, quarters: 1));
  }

  @override
  Future<void> set(CaptureSettings settings) async => told.add(settings);
  @override
  Future<Taken> take(String folder) async {
    await Future<void>.delayed(slow);
    if (broken != null) throw broken!;
    taken++;
    File('$folder/original.jpg').writeAsBytesSync(tinyJpeg);
    return Taken('$folder/original.jpg', quarters: quarters);
  }

  @override
  Future<void> close() async => say(const CaptureState());
}

void main() {
  final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
  late _Camera camera;
  late ProviderContainer c;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('yfcm/capture'),
      (_) async => 1,
    );
    await Rust.ready();
  });

  Shooter shooter() => c.read(shooterProvider.notifier);
  Future<void> start({Map<String, Object?> settings = const {}}) async {
    final Places places = tempPlaces();
    camera = _Camera();
    c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(() => Settings(settings)),
        camerasProvider.overrideWith((_) async => cameras),
        captureProvider.overrideWithValue(camera),
        handOverProvider.overrideWithValue((_, _) async {}),
      ],
    );
    addTearDown(c.dispose);
    c.listen(shooterProvider, (_, _) {});
    await shooter().open();
    await Future<void>.delayed(Duration.zero);
  }

  test('twenty presses in a row while the camera is slow are twenty shots', () async {
    await start();
    camera.slow = const Duration(milliseconds: 60);
    final all = [for (var i = 0; i < 20; i++) shooter().shoot()];
    expect(c.read(shooterProvider).taking, 20);
    expect((await Future.wait(all)).nonNulls.length, 20);
    expect(c.read(shotsProvider).length, 20);
    expect(c.read(shooterProvider).taking, 0);
    // Each has its own dust.
    final seeds = [for (final s in c.read(shotsProvider)) (await s.recipe()).seed];
    expect(seeds.toSet().length, 20);
    await c.read(darkroomProvider.notifier).idle();
  });

  test('a photo that fails is said in words and leaves no shot behind', () async {
    await start();
    camera.broken = YfTrouble(Trouble.diskFull);
    expect(await shooter().shoot(), isNull);
    expect(c.read(shooterProvider).trouble, Trouble.diskFull);
    expect(c.read(shotsProvider), isEmpty);
    camera.broken = null;
    expect(await shooter().shoot(), isNotNull);
    expect(c.read(shooterProvider).trouble, isNull);
    await c.read(darkroomProvider.notifier).idle();
  });

  test('a phone held lying makes a lying photo', () async {
    await start(settings: {'shape': '3:4'});
    camera.quarters = 1;
    final shot = await shooter().shoot();
    expect(shot!.ratio, closeTo(4 / 3, 1e-6));
    expect((await shot.recipe()).rest['shape'], closeTo(4 / 3, 1e-6));
    await c.read(darkroomProvider.notifier).idle();
  });

  test('a tap in the picture becomes the same place in the whole feed', () async {
    await start(settings: {'shape': '1:1'});
    shooter().focus((0.5, 0));
    // The feed stands 3:4, a square in its middle begins an eighth below the top.
    final (x, y) = camera.told.last.focusAt!;
    expect(x, closeTo(0.5, 1e-6));
    expect(y, closeTo(0.125, 1e-6));
    shooter().letGo();
    expect(camera.told.last.focusAt, isNull);
  });

  test('zoom stays inside what the lenses have, and turning around starts anew', () async {
    await start();
    shooter().zoom(0.1);
    expect(c.read(shooterProvider).zoom, 0.5);
    shooter().zoom(99);
    expect(c.read(shooterProvider).zoom, 15);
    await shooter().turnAround();
    expect((c.read(shooterProvider).side, c.read(shooterProvider).zoom), (Side.front, 1));
    expect(camera.opened.last.id, 'front');
  });

  test('without permission nothing is taken, and the page can say why', () async {
    await start();
    camera.say(const CaptureState(status: CaptureStatus.refused));
    await Future<void>.delayed(Duration.zero);
    expect(await shooter().shoot(), isNull);
    expect(camera.taken, 0);
    expect(c.read(shooterProvider).capture.status, CaptureStatus.refused);
  });

  test('the strength of a camera is remembered for that camera alone', () async {
    await start(
      settings: {
        'camera': 'ruby',
        'tweaks': {
          'ruby': {'strength': 0.4},
        },
      },
    );
    final shot = await shooter().shoot();
    expect((await shot!.recipe()).strength, 0.4);
    c.read(chosenProvider.notifier).use(cameras[1]);
    final next = await shooter().shoot();
    expect((await next!.recipe()).strength, 1);
    await c.read(darkroomProvider.notifier).idle();
  });
}
