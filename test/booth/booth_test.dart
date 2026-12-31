// The booth at work, with a camera made for the test and the real engine. Build the library first.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yfcm/booth/arrange.dart';
import 'package:yfcm/booth/booth_run.dart';
import 'package:yfcm/booth/keypad.dart';
import 'package:yfcm/booth/pages.dart';
import 'package:yfcm/booth/stand.dart';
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
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../help/app.dart';

class _Camera implements Capture {
  final _states = StreamController<CaptureState>.broadcast();
  int taken = 0;

  /// The press that goes wrong.
  int breaks = -1;
  @override
  Stream<CaptureState> get states => _states.stream;
  @override
  Stream<Press> get buttons => const Stream.empty();
  @override
  Stream<void> get moved => const Stream.empty();
  @override
  Stream<double> get tilt => const Stream.empty();
  @override
  Future<List<Lens>> lenses() async => const [Lens(id: 'front', side: Side.front, factor: 1)];
  @override
  Future<void> open(Lens lens, int live, CaptureSettings settings) async =>
      _states.add(const CaptureState(status: CaptureStatus.running, wide: 4000, high: 3000, quarters: 1));
  @override
  Future<void> set(CaptureSettings settings) async {}
  @override
  Future<Taken> take(String folder) async {
    if (++taken == breaks) throw YfTrouble(Trouble.photoFailed);
    File('$folder/original.jpg').writeAsBytesSync(tinyJpeg);
    return Taken('$folder/original.jpg');
  }

  @override
  Future<void> close() async => _states.add(const CaptureState());
}

void main() {
  late _Camera camera;
  late Places places;
  late ProviderContainer app;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('yfcm/capture'),
      (_) async => 1,
    );
    await Rust.ready();
  });

  setUp(() async {
    camera = _Camera();
    places = tempPlaces();
    app = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        captureProvider.overrideWithValue(camera),
        camerasProvider.overrideWith((ref) => readCameras(File('assets/cameras.jsonl').readAsStringSync())),
        settingsProvider.overrideWith(
          () => Settings(const {'boothSeconds': 0, 'boothSize': 'card', 'boothPaper': '#17161a', 'camera': 'ruby'}),
        ),
      ],
    );
    addTearDown(() => app.dispose());
    app.listen(chosenProvider, (_, _) {});
    await app.read(camerasProvider.future);
    await app.read(shooterProvider.notifier).open();
    app.read(finderProvider.notifier).ask(shape: StripSize.card.shape, plain: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  test('four presses become one strip in the roll, each with its own look and dust', () async {
    expect(app.read(shooterProvider).ratio, closeTo(StripSize.card.shape, 0.001));
    await app.read(boothProvider.notifier).start();
    final now = app.read(boothProvider);
    expect((now.phase, now.taken, camera.taken), (BoothPhase.done, 4, 4));
    await app.read(darkroomProvider.notifier).idle();
    final shot = app.read(shotsProvider).single;
    expect((shot.camera, shot.id), ('strip', now.shot!.id));
    final doc = await Pages.open(shot);
    expect(doc.cells.map((c) => (c['files']! as List).single), [for (var i = 1; i < 5; i++) 'photo-$i.jpg']);
    final recipes = [for (final c in doc.cells) c['recipe']! as Map<String, dynamic>];
    expect({for (final r in recipes) r['seed']}, hasLength(4));
    // Ruby prints a date, a strip has its own.
    expect(recipes.first.containsKey('stamp'), isFalse);
    expect(recipes.first['camera'], 'ruby');
    // Light words on black paper.
    expect(doc.words.single['ink'], '#f7f4ec');
    expect(File(p.join(shot.folder, 'view.jpg')).existsSync(), isTrue);
  });

  test('when the camera fails in the middle, the photos before stay', () async {
    camera.breaks = 3;
    await app.read(boothProvider.notifier).start();
    expect(app.read(boothProvider).phase, BoothPhase.ready);
    expect(app.read(shooterProvider).trouble, Trouble.photoFailed);
    final doc = await Pages.open(app.read(shotsProvider).single);
    expect(doc.filled, 2);
  });

  test('stopping before the first photo leaves nothing behind', () async {
    app.read(settingsProvider.notifier).set(boothSeconds, 3);
    final done = app.read(boothProvider.notifier).start();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    app.read(boothProvider.notifier).stop();
    await done;
    expect(app.read(shotsProvider), isEmpty);
    expect(places.shots.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('the number of a party opens it, others do not, and it ends by itself', () {
    final now = DateTime(2026, 12, 31, 20);
    final settings = {'partyLock': Party.begin('4711', now: now)};
    expect(settings.toString().contains('4711'), isFalse);
    final party = Party.of(settings, now: now)!;
    expect((party.opens('4711'), party.opens('1147')), (true, false));
    expect(Party.of(settings, now: now.add(const Duration(hours: 13))), isNull);
    expect(Party.of(const {}), isNull);
  });

  testWidgets('the keypad takes fingers and keys, and asks again after a wrong number', (t) async {
    final said = <String>[];
    await t.pumpWidget(
      MaterialApp(
        theme: yfTheme(YfBrand.yfcm.dark),
        home: Scaffold(
          body: Keypad(
            title: 'End the party?',
            onDone: (d) {
              said.add(d);
              return d == '1234';
            },
          ),
        ),
      ),
    );
    for (final d in ['1', '2', '3']) {
      await t.tap(find.text(d));
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.bySemanticsLabel('3 of 4 digits'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.digit9, character: '9');
    await t.pumpAndSettle();
    expect(said, ['1239']);
    expect(find.bySemanticsLabel('0 of 4 digits'), findsOneWidget);
  });
}
