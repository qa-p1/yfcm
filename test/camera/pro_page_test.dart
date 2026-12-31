// Everything by hand on the camera page: wheels, scopes, two points, rows, photos by the clock, sets, buttons, the top bar.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/camera/camera_page.dart';
import 'package:yfcm/camera/modes.dart';
import 'package:yfcm/camera/pro/pro_tools.dart';
import 'package:yfcm/camera/pro/scopes.dart';
import 'package:yfcm/camera/pro/wheel.dart';
import 'package:yfcm/camera/pro/wheels.dart';
import 'package:yfcm/camera/tools.dart';
import 'package:yfcm/core/bridge/api/scope.dart' show MarksShape;
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/capture/shake.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/many.dart';
import 'package:yfcm/core/modes.dart';
import 'package:yfcm/core/pro/by_hand.dart';
import 'package:yfcm/core/pro/interval.dart';
import 'package:yfcm/core/pro/presets.dart';
import 'package:yfcm/core/pro/scope.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart' hide Finder;
import 'package:yfcm/core/shots.dart';

import '../help/app.dart';
import '../help/camera.dart';
import '../help/pro.dart';
import '../help/shelf.dart';

class _Quiet extends Darkroom {
  @override
  void develop(String id) {}
}

void main() {
  late ProviderContainer ref;
  late Places places;
  late ProCamera camera;
  final marks = <MarksShape?>[];

  setUpAll(Rust.ready);
  setUp(marks.clear);

  Future<void> open(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double words = 1,
    Map<String, Object?> settings = const {},
    ProCamera? with_,
    double blown = 0,
  }) async {
    asPhone(t, size: size, words: words);
    places = tempPlaces();
    camera = with_ ?? ProCamera();
    await t.pumpWidget(
      inApp(
        Builder(
          builder: (context) {
            ref = ProviderScope.containerOf(context);
            return const CameraPage();
          },
        ),
        places: places,
        settings: settings,
        others: {'/other': (_) => const Scaffold(body: Text('another page'))},
        overrides: [
          ...shelfOverrides(camera: camera),
          darkroomProvider.overrideWith(_Quiet.new),
          shakeProvider.overrideWithValue(const Stream.empty()),
          openLiveProvider.overrideWithValue((_, recipe) async => TestLive()),
          scopeReaderProvider.overrideWithValue((_) => counted(blown: blown)),
          markProvider.overrideWithValue((_, m) => marks.add(m)),
          modesProvider.overrideWithValue(cameraModes),
        ],
      ),
    );
    for (var i = 0; i < 60 && !ref.read(shooterProvider).capture.runs; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
      await t.pump(const Duration(milliseconds: 20));
    }
    await t.pump(const Duration(milliseconds: 400));
  }

  /// The clocks of the scopes and the settings run on. They are let go before the test ends.
  Future<void> rest(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 12));
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
    await t.pump(const Duration(milliseconds: 50));
  }

  testWidgets('a wheel holds what it is turned to, and lets go again', (t) async {
    await open(t, settings: const {'wheels': true});
    expect(find.byType(Wheel), findsNothing);
    await tap(t, find.bySemanticsLabel('ISO'));
    expect(find.byType(Wheel), findsOneWidget);
    await t.drag(find.byType(Wheel), const Offset(-90, 0));
    await t
        .pumpAndSettle(const Duration(milliseconds: 50), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 4))
        .onError((_, _) => 0);
    final iso = ref.read(byHandProvider).iso!;
    expect(iso, greaterThan(300));
    expect(camera.told.last.pro.iso, iso);
    // It rests on a step of a third.
    expect(WheelKind.iso.steps(ProCamera.can).any((s) => (s - iso).abs() < 1e-6), true);
    await tap(t, find.bySemanticsLabel('ISO automatic'));
    expect(ref.read(byHandProvider).iso, null);
    // Once more: it holds what the camera uses now.
    await tap(t, find.bySemanticsLabel('ISO automatic'));
    expect(ref.read(byHandProvider).iso, isNotNull);
    await tap(t, find.bySemanticsLabel('All automatic'));
    expect(ref.read(byHandProvider), const ProAsk());
    await rest(t);
  });

  testWidgets('a number that the device does not say is not made up', (t) async {
    await open(t, settings: const {'wheels': true});
    camera.says(const CaptureState(status: CaptureStatus.running, iso: 200));
    await t.pump();
    await t.pump();
    expect(find.text('200'), findsOneWidget);
    // Time, focus, white and opening.
    expect(find.text('Auto'), findsNWidgets(4));
    await rest(t);
  });

  testWidgets('keys open and turn the wheels', (t) async {
    await open(t);
    await t.sendKeyEvent(LogicalKeyboardKey.keyI);
    await t.sendKeyEvent(LogicalKeyboardKey.keyN);
    await t.pump(const Duration(milliseconds: 400));
    expect(ref.read(openWheelProvider), WheelKind.iso);
    await t.sendKeyEvent(LogicalKeyboardKey.period);
    final up = ref.read(byHandProvider).iso!;
    await t.sendKeyEvent(LogicalKeyboardKey.comma);
    await t.sendKeyEvent(LogicalKeyboardKey.comma);
    expect(ref.read(byHandProvider).iso, lessThan(up));
    await t.pump(const Duration(milliseconds: 400));
    await rest(t);
  });

  testWidgets('the grey card sets the white, and the focus wheel brings the loupe', (t) async {
    await open(t, settings: const {'wheels': true});
    await tap(t, find.bySemanticsLabel('White'));
    await tap(t, find.bySemanticsLabel('Measure on a grey card'));
    expect((ref.read(byHandProvider).kelvin, ref.read(byHandProvider).tint), (4200, 10));
    await t.pump(const Duration(seconds: 5));
    await tap(t, find.bySemanticsLabel('Focus'));
    expect(marks.last?.loupe, isNotNull);
    expect(marks.last?.edges, 1);
    await tap(t, find.bySemanticsLabel('Loupe'));
    expect(marks.last?.loupe, null);
    await tap(t, find.bySemanticsLabel('Focus'));
    expect(marks.last, null, reason: 'nothing stays on the picture when the wheel is closed');
    await rest(t);
  });

  testWidgets('two places are pulled apart, and a tap joins them when they belong together', (t) async {
    await open(t, settings: const {'pointsApart': true});
    final box = t.getRect(find.byType(LiveView));
    Offset at((double, double) p) => box.topLeft + Offset(p.$1 * box.width, p.$2 * box.height);
    await t.tapAt(at((0.3, 0.4)));
    await t.pump(const Duration(milliseconds: 500));
    final light = ref.read(shooterProvider).lightAt!;
    expect(ref.read(shooterProvider).at!.$1, closeTo(0.3, 0.01));
    await t.dragFrom(at(light), const Offset(0, -90));
    await t.pump(const Duration(milliseconds: 500));
    expect(ref.read(shooterProvider).lightAt!.$2, lessThan(light.$2 - 0.1));
    expect(ref.read(shooterProvider).at!.$1, closeTo(0.3, 0.01));
    await t.dragFrom(at((0.3, 0.4)), const Offset(0, 90));
    await t.pump(const Duration(milliseconds: 500));
    expect(ref.read(shooterProvider).at!.$2, greaterThan(0.5));
    ref.read(settingsProvider.notifier).set(apartSetting, false);
    await t.pump();
    await t.tapAt(at((0.6, 0.3)));
    await t.pump(const Duration(milliseconds: 500));
    expect(ref.read(shooterProvider).lightAt, null);
    await rest(t);
  });

  testWidgets('the keys of the phone belong to the shutter only while this page is in front', (t) async {
    await open(
      t,
      settings: const {
        'favourites': ['ruby', 'frost'],
        'camera': 'frost',
      },
    );
    expect(camera.keysOn, [true]);
    unawaited(t.element(find.byType(CameraPage)).push<void>('/other'));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 600));
    expect(camera.keysOn.last, false);
    GoRouter.of(t.element(find.text('another page'))).pop();
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 600));
    expect(camera.keysOn.last, true);
    // The list on the camera button has the favourites, and its sliders do what they say.
    expect(camera.offered.last.$1, ['ruby', 'frost']);
    expect(camera.offered.last.$2, 1);
    camera.turned.add(const ButtonTurn('camera', 0));
    camera.turned.add(const ButtonTurn('zoom', 3));
    camera.turned.add(const ButtonTurn('light', -1));
    await t.pump(const Duration(milliseconds: 400));
    expect(camera.offered.last.$2, 0);
    expect((ref.read(shooterProvider).zoom, ref.read(shooterProvider).ev), (3, -1));
    await rest(t);
  });

  testWidgets('a set of controls brings all of them back', (t) async {
    await open(t);
    ref.read(settingsProvider.notifier)
      ..set(gridSettingName, 'golden')
      ..set(meterSetting, 'spot');
    ref.read(byHandProvider.notifier).change((a) => a.copyWith(shutter: () => 1 / 1000));
    ref.read(shooterProvider.notifier).zoom(2);
    ref.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.id == 'interval'));
    ref.read(controlSetsProvider.notifier).save('concert', setNames());
    // Everything is turned off again.
    ref.read(settingsProvider.notifier)
      ..set(gridSettingName, 'off')
      ..set(meterSetting, 'whole')
      ..set(blownSetting, true);
    ref.read(byHandProvider.notifier).clear();
    ref.read(shooterProvider.notifier).zoom(1);
    ref.read(modeProvider.notifier).use(photoMode);
    await t.pump();
    final set = ref.read(controlSetsProvider).single;
    expect(setWords(set), contains('1/1000'));
    ref.read(controlSetsProvider.notifier).use(set);
    final s = ref.read(settingsProvider);
    expect((s.pick(gridSettingName), s.pick(meterSetting), s.pick(blownSetting)), ('golden', 'spot', false));
    expect(ref.read(byHandProvider).shutter, 1 / 1000);
    expect((ref.read(shooterProvider).zoom, ref.read(modeProvider).id), (2, 'interval'));
    await rest(t);
  });

  testWidgets('a row of light becomes one shot that knows its steps', (t) async {
    await open(t, settings: const {'rowCount': 5, 'rowStep': 2});
    ref.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.id == 'bracket'));
    ref.read(shooterProvider.notifier).press();
    await onDiskFor(t, () => ref.read(shotsProvider).isNotEmpty && !ref.read(runProvider).on);
    expect(camera.steps.map((s) => s.ev), [0, -4, -2, 2, 4]);
    final shot = ref.read(shotsProvider).single;
    final r = (await t.runAsync(shot.recipe))!;
    expect(r.joins, 'bracket');
    expect(r.held.map((h) => (h['file'], h['ev'])), [('2.jpg', -4), ('3.jpg', -2), ('4.jpg', 2), ('5.jpg', 4)]);
    await rest(t);
  });

  testWidgets('night joins several pictures where the phone does not', (t) async {
    await open(t, settings: const {'photoKind': 'night'}, with_: ProCamera(joinsNight: true));
    await t.tap(find.bySemanticsLabel('Take a photo'));
    await onDisk(t);
    expect(camera.steps.length, 6);
    expect(camera.steps.every((s) => s.ev == 0 && s.focus == null), true);
    final shot = ref.read(shotsProvider).single;
    final recipe = await t.runAsync(shot.recipe);
    final layers = recipe!.rest['layers'] as Map<String, Object?>;
    expect((layers['kind'], (layers['pictures']! as List).length), ('bracket', 5));
    await rest(t);
  });

  testWidgets('a row that is on its way shows no button to stop it, because it cannot', (t) async {
    await open(t);
    ref.read(runProvider.notifier).put(const ModeRun(busy: true, want: 3, ends: false));
    await t.pump();
    expect(find.bySemanticsLabel('Hold still'), findsOneWidget);
    ref.read(runProvider.notifier).end();
    await t.pump();
    expect(find.bySemanticsLabel('Take a photo'), findsOneWidget);
    await rest(t);
  });

  testWidgets('where the phone joins by itself, night is one photo of it', (t) async {
    await open(t, settings: const {'photoKind': 'night'});
    await t.tap(find.bySemanticsLabel('Take a photo'));
    await onDisk(t);
    expect((camera.steps.length, camera.taken), (0, 1));
    await rest(t);
  });

  testWidgets('a row of distances kept apart is one shot for each, also with a camera that takes them singly', (
    t,
  ) async {
    await open(
      t,
      settings: const {'rowWhat': 'focus', 'focusCount': 3, 'rowJoins': false},
      with_: ProCamera(rows: false),
    );
    ref.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.id == 'bracket'));
    ref.read(shooterProvider.notifier).press();
    await onDiskFor(t, () => ref.read(shotsProvider).length == 3 && !ref.read(runProvider).on);
    final asked = [
      for (final s in camera.told)
        if (s.pro.focus != null) s.pro.focus!,
    ];
    expect(asked, [closeTo(0.9, 1e-6), closeTo(0.5, 1e-6), closeTo(0.1, 1e-6)]);
    expect(camera.told.last.pro.focus, null, reason: 'the lens is free again');
    for (final s in ref.read(shotsProvider)) {
      expect((await t.runAsync(s.recipe))!.joins, null);
    }
    await rest(t);
  });

  group('photos by the clock', () {
    test('the beat goes by the clock, and what was missed is left out', () {
      final first = DateTime(2026, 12, 31, 12);
      const every = Duration(seconds: 10);
      expect(nextBeat(first, every, first.subtract(const Duration(seconds: 3))), first);
      expect(nextBeat(first, every, first), first.add(every));
      expect(nextBeat(first, every, first.add(const Duration(milliseconds: 10200))), first.add(every * 2));
      // Four minutes away in another app.
      expect(nextBeat(first, every, first.add(const Duration(seconds: 244))), first.add(every * 25));
    });
    test('a time that has gone by today is tomorrow', () {
      final now = DateTime(2026, 12, 31, 14, 30);
      expect(nextClock(15 * 60, now), DateTime(2026, 12, 31, 15));
      expect(nextClock(6 * 60 + 5, now), DateTime(2027, 1, 1, 6, 5));
    });

    testWidgets('it takes its photos, goes dark, and ends by itself', (t) async {
      await open(t, settings: const {'intervalEvery': 1, 'intervalCount': 3});
      ref.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.id == 'interval'));
      final run = ref.read(intervalProvider.notifier);
      final from = DateTime.now();
      run.begin(at: from, ticks: false);
      await onDiskFor(t, () => ref.read(intervalProvider).have == 1);
      expect(camera.taken, 1);
      run.beat(from.add(const Duration(milliseconds: 500)));
      expect(camera.taken, 1);
      expect(ref.read(intervalProvider).dark, false);
      run.beat(from.add(const Duration(seconds: 9)));
      await onDiskFor(t, () => ref.read(intervalProvider).have == 2);
      expect(ref.read(intervalProvider).dark, true);
      run.wake();
      expect(ref.read(intervalProvider).dark, false);
      run.beat(from.add(const Duration(seconds: 20)));
      await onDiskFor(t, () => !ref.read(intervalProvider).on);
      expect(camera.taken, 3);
      expect(ref.read(shotsProvider).every((s) => s.albums.single.startsWith('Row ')), true);
      expect(ref.read(runProvider).on, false);
      await rest(t);
    });
  });

  testWidgets('the bar has its own controls for photo and film, up to five', (t) async {
    await open(
      t,
      settings: const {
        'topBar': ['flash', 'timer', 'grid', 'shape'],
      },
    );
    await t.longPress(find.bySemanticsLabel('Timer').first);
    await t.pump(const Duration(milliseconds: 700));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Top bar'), findsOneWidget);
    await t.ensureVisible(find.text('Level'));
    await tap(t, find.text('Level'));
    expect(ref.read(settingsProvider).pick(topBarSetting), ['flash', 'timer', 'grid', 'shape', 'level']);
    // The sixth is not taken.
    await t.ensureVisible(find.text('Steady'));
    await tap(t, find.text('Steady'));
    expect(ref.read(settingsProvider).pick(topBarSetting), hasLength(5));
    await t.ensureVisible(find.bySemanticsLabel('Grid further to the left'));
    await tap(t, find.bySemanticsLabel('Grid further to the left'));
    expect(ref.read(settingsProvider).pick(topBarSetting), ['flash', 'grid', 'timer', 'shape', 'level']);
    await rest(t);
  });

  const all = {
    'wheels': true,
    'chart': 'colours',
    'bands': true,
    'shape': 'own',
    'controlSets': [
      {
        'name': 'a concert with a rather long name',
        'settings': {'grid': 'golden'},
        'hand': {'iso': 800, 'shutter': 0.004},
      },
    ],
  };
  for (final (size, words) in const [
    (Size(320, 568), 1.0),
    (Size(320, 568), 1.6),
    (Size(390, 844), 1.6),
    (Size(844, 390), 1.0),
    (Size(1280, 800), 1.6),
  ]) {
    testWidgets('all of it has room at ${size.width.round()} with words of $words', (t) async {
      await open(t, size: size, words: words, settings: all, blown: 0.12);
      for (final k in WheelKind.values) {
        ref.read(openWheelProvider.notifier).open(k);
        if (k == WheelKind.white) ref.read(byHandProvider.notifier).change((a) => a.copyWith(kelvin: () => 5000));
        await t.pump(const Duration(milliseconds: 500));
        expect(t.takeException(), null, reason: '$k');
      }
      ref.read(openWheelProvider.notifier).open(null);
      for (final id in ['bracket', 'interval']) {
        ref.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.id == id));
        await t.pump(const Duration(milliseconds: 500));
        expect(t.takeException(), null, reason: id);
      }
      await t.sendKeyEvent(LogicalKeyboardKey.keyS);
      for (final tool in proTools.followedBy([toolOf('shape')!])) {
        ref.read(openToolProvider.notifier).open(tool.id);
        await t.pump(const Duration(milliseconds: 500));
        expect(t.takeException(), null, reason: tool.id);
      }
      await rest(t);
    });
  }
}

const gridSettingName = Setting('grid', 'off');

/// Lets real files be written until something is so.
Future<void> onDiskFor(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 300 && !done(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
    await t.pump(const Duration(milliseconds: 20));
  }
  expect(
    done(),
    true,
    reason: '${ProviderScope.containerOf(t.element(find.byType(CameraPage))).read(shooterProvider).trouble}',
  );
}
