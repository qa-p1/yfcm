// Parts of the camera page that belong to the shelf: the camera button, lines, prints, waiting, and all looks at once.
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfcm/body/view.dart';
import 'package:yfcm/camera/camera_page.dart';
import 'package:yfcm/camera/helpers.dart';
import 'package:yfcm/camera/more_tools.dart';
import 'package:yfcm/camera/prints.dart';
import 'package:yfcm/camera/shutter_row.dart';
import 'package:yfcm/core/beside.dart';
import 'package:yfcm/core/capture/shake.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/core/slots.dart';
import 'package:yfcm/core/waiting.dart';
import 'package:yfcm/shelf/try_all.dart';
import 'package:yfcm/shelf/waiting_page.dart';

import '../help/app.dart';
import '../help/camera.dart';
import '../help/shelf.dart';

class _Quiet extends Darkroom {
  @override
  void develop(String id) {}
}

void main() {
  late ProviderContainer ref;
  late Places places;
  late TestLive live;

  setUpAll(Rust.ready);

  Future<void> open(
    WidgetTester t,
    Widget page, {
    Size size = const Size(390, 844),
    double words = 1,
    Map<String, Object?> settings = const {},
    int shots = 0,
    bool runs = false,
    List<dynamic> more = const [],
  }) async {
    asPhone(t, size: size, words: words);
    places = tempPlaces();
    if (shots > 0) fillRoll(places, shots);
    live = TestLive();
    await t.pumpWidget(
      inApp(
        Builder(
          builder: (context) {
            ref = ProviderScope.containerOf(context);
            return Material(type: MaterialType.transparency, child: page);
          },
        ),
        places: places,
        settings: settings,
        others: {
          '/shelf': (_) => const Text('the shelf'),
          '/all': (_) => const Text('all looks'),
          '/print/:id': (s) => PrintPage(id: s.pathParameters['id']!),
          '/roll/:id': (s) => Text('photo ${s.pathParameters['id']}'),
        },
        overrides: [
          ...shelfOverrides(camera: runs ? TestCamera() : null),
          darkroomProvider.overrideWith(_Quiet.new),
          shakeProvider.overrideWithValue(const Stream.empty()),
          openLiveProvider.overrideWithValue((_, recipe) async => live),
          ...more,
        ],
      ),
    );
    await onDisk(t);
    if (runs) {
      ref.listen(shooterProvider, (_, _) {});
      unawaited(ref.read(shooterProvider.notifier).open());
      await onDisk(t);
    }
  }

  /// Settings and the index are written a moment after a change.
  Future<void> rest(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 600));
  }

  String? now() => ref.read(chosenProvider)?.id;
  const hearts = {
    'favourites': ['ruby', 'frost', 'peach', 'lagoon'],
    'camera': 'ruby',
  };

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('held with ${kind.name}, the camera button slides through the favourites', (t) async {
      await open(
        t,
        const Align(
          alignment: Alignment(-0.45, 0.8),
          child: CameraButton(axis: Axis.horizontal),
        ),
        settings: hearts,
      );
      final g = await t.startGesture(t.getCenter(find.byType(CameraButton)), kind: kind);
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byType(HeartsWheel), findsNothing);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(HeartsWheel), findsOneWidget);
      expect(find.text('ruby'), findsOneWidget);
      await g.moveBy(const Offset(41, 0));
      await t.pump();
      // The live picture follows while the finger is still down.
      expect(now(), 'frost');
      await g.moveBy(const Offset(41, -30));
      await t.pump();
      expect(now(), 'peach');
      await g.moveBy(const Offset(400, 0));
      expect(now(), 'lagoon');
      await g.moveBy(const Offset(-441, 0));
      expect(now(), 'frost');
      await g.up();
      await t.pumpAndSettle();
      expect(find.byType(HeartsWheel), findsNothing);
      expect(find.text('the shelf'), findsNothing);
      expect(now(), 'frost');
      await t.tap(find.byType(CameraButton));
      await t.pumpAndSettle();
      expect(find.text('the shelf'), findsOneWidget);
      await rest(t);
    });
  }

  testWidgets('at the edge of the page the favourites go on by themselves, so each can be reached', (t) async {
    await open(
      t,
      const Align(
        alignment: Alignment(-0.45, 0.8),
        child: CameraButton(axis: Axis.horizontal),
      ),
      settings: const {
        'favourites': ['ruby', 'frost', 'peach', 'lagoon', 'marigold', 'neon', 'plate'],
        'camera': 'plate',
      },
    );
    final g = await t.startGesture(t.getCenter(find.byType(CameraButton)));
    await t.pump(const Duration(milliseconds: 400));
    await g.moveTo(const Offset(6, 760));
    await t.pump();
    expect(now(), isNot('ruby'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 270));
    }
    expect(now(), 'ruby');
    await g.up();
    await t.pumpAndSettle();
    await rest(t);
  });

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('in the body view a swipe over the picture takes the next camera, with ${kind.name}', (t) async {
      await open(
        t,
        const CameraPage(),
        settings: {...hearts, 'bodyView': true},
        runs: true,
        more: [
          bodyViewProvider.overrideWithValue(
            ({required picture, required onControls, required covered}) =>
                BodyViewPage(picture: picture, onControls: onControls, covered: covered),
          ),
        ],
      );
      Future<void> swipe(double by) async {
        final g = await t.startGesture(const Offset(200, 300), kind: kind);
        for (var i = 0; i < 16; i++) {
          await g.moveBy(Offset(by / 16, 0), timeStamp: Duration(milliseconds: 16 * i));
          await t.pump(const Duration(milliseconds: 16));
        }
        await g.up(timeStamp: const Duration(milliseconds: 260));
        await t.pumpAndSettle();
      }

      await swipe(-240);
      expect(now(), 'frost');
      expect(find.byType(WorkingBack), findsOneWidget);
      expect(t.widget<WorkingBack>(find.byType(WorkingBack)).camera.id, 'frost');
      await swipe(240);
      expect(now(), 'ruby');
      expect(t.widget<WorkingBack>(find.byType(WorkingBack)).camera.id, 'ruby');
      await rest(t);
    });
  }

  testWidgets('X shows the picture without a look while it is held, and not after the page has lost it', (t) async {
    await open(t, const CameraPage(), settings: hearts, runs: true);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    expect(ref.read(besideProvider).bare, isTrue);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    expect(ref.read(besideProvider).bare, isFalse);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    await t.sendKeyEvent(LogicalKeyboardKey.keyC);
    await t.pumpAndSettle();
    expect(find.text('the shelf'), findsOneWidget);
    expect(ref.read(besideProvider).bare, isFalse);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    await rest(t);
  });

  testWidgets('beside the picture the finger moves up and down', (t) async {
    await open(
      t,
      const Align(
        alignment: Alignment.centerRight,
        child: CameraButton(axis: Axis.vertical),
      ),
      size: const Size(844, 390),
      settings: hearts,
    );
    final g = await t.startGesture(t.getCenter(find.byType(CameraButton)));
    await t.pump(const Duration(milliseconds: 400));
    await g.moveBy(const Offset(0, 82));
    await t.pump();
    expect(now(), 'peach');
    final box = t.getRect(find.byType(HeartsWheel));
    expect(box.left >= 0 && box.top >= 0, isTrue);
    await g.up();
    await t.pumpAndSettle();
    await rest(t);
  });

  testWidgets('a second camera is chosen, mixed and taken away', (t) async {
    await open(t, const SecondPanel(), settings: hearts);
    await t.tap(find.bySemanticsLabel('frost'));
    await t.pumpAndSettle();
    expect(find.text('ruby and frost'), findsOneWidget);
    expect((ref.read(secondProvider)!.camera.id, ref.read(secondProvider)!.mix), ('frost', 0.5));
    await t.tap(find.bySemanticsLabel('None'));
    await t.pumpAndSettle();
    expect(ref.read(secondProvider), isNull);
    await rest(t);
  });

  testWidgets('comparing: a line to pull, names on both sides, and a way out', (t) async {
    await open(
      t,
      const Column(
        children: [
          SizedBox(height: 420, child: BesideLayer()),
          BesidePanel(),
        ],
      ),
      settings: hearts,
      runs: true,
    );
    await t.tap(find.bySemanticsLabel('peach'));
    await t.pumpAndSettle();
    expect(live.sides.last.recipe!.camera, 'peach');
    await t.drag(find.bySemanticsLabel('Line between the two looks'), const Offset(-100, 0));
    await t.pumpAndSettle();
    expect(ref.read(besideProvider).at, lessThan(0.35));
    expect(live.lines.last, ref.read(besideProvider).at);
    // Held, there is no look at all.
    final g = await t.startGesture(t.getCenter(find.text('Hold: no look')));
    await t.pump();
    expect((live.sides.last.recipe!.strength, live.sides.last.at), (0, 0));
    await g.up();
    await t.pump();
    expect(live.sides.last.recipe!.camera, 'peach');
    await t.tap(find.bySemanticsLabel('Stop comparing'));
    await t.pumpAndSettle();
    expect(live.sides.last.recipe, isNull);
    await rest(t);
  });

  testWidgets('the last photo and lines of an older one lie over the picture and take no finger', (t) async {
    await open(t, const Stack(children: [HelpLayer()]), shots: 3, settings: {'ghost': 'small'});
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(PhotoLines), findsNothing);
    await rest(t);
    await open(t, const LinesPanel(), shots: 3);
    await t.tap(find.bySemanticsLabel('Photo 2'));
    await t.pumpAndSettle();
    expect(ref.read(settingsProvider).pick(linesSetting)['shot'], ref.read(rollProvider)[1].id);
    await t.tap(find.bySemanticsLabel('No lines'));
    await t.pumpAndSettle();
    expect(ref.read(settingsProvider).pick(linesSetting), isEmpty);
    await rest(t);
  });

  testWidgets('an instant photo hangs over the picture, and can be finished at once', (t) async {
    await open(t, const Stack(fit: StackFit.expand, children: [PrintsLayer()]), shots: 2);
    expect(find.byType(ComingPrint), findsNothing);
    final id = ref.read(rollProvider).first.id;
    ref.read(fadingProvider.notifier).begin(id);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(ComingPrint), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Instant photo, still coming'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Shake it, or wait'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Finish it at once'));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('It is there.'), findsOneWidget);
    expect(find.byType(ColorFiltered), findsNothing);
    await rest(t);
  });

  test('an instant photo starts as grey green and ends as itself', () {
    final end = coming(1);
    for (final (i, v) in end.indexed) {
      expect(v, closeTo(i % 6 == 0 && i < 19 ? 1 : 0, 1e-6), reason: '$i');
    }
    final start = coming(0);
    expect([start[0], start[1], start[2], start[6], start[12]], everyElement(0));
  });

  testWidgets('photos that wait are safe, counted, and come when the person says so', (t) async {
    await open(t, const WaitingPage(), shots: 4);
    final shots = ref.read(shotsProvider.notifier);
    final due = DateTime.now().add(const Duration(minutes: 40));
    await t.runAsync(() async {
      for (final s in ref.read(shotsProvider).take(3).toList()) {
        await shots.change(s.id, (x) => x.copyWith(rest: {'waits': Wait(until: due).write()}));
      }
    });
    await t.pumpAndSettle();
    expect(ref.read(rollProvider).length, 1);
    expect(find.textContaining('minutes'), findsOneWidget);
    expect(find.text('3 photos come'), findsOneWidget);
    await t.tap(find.text('Develop now'));
    await onDisk(t);
    await onDisk(t);
    expect(ref.read(rollProvider).length, 4);
    expect(find.textContaining('photo 2026'), findsOneWidget);
    await rest(t);
  });

  for (final (size, words) in [(const Size(320, 568), 1.6), (const Size(1280, 800), 1.0)]) {
    testWidgets('nothing runs over at ${size.width} px and words of $words', (t) async {
      for (final page in <Widget>[
        const WaitingPage(),
        const TryAllPage(),
        const SingleChildScrollView(child: Column(children: [SecondPanel(), BesidePanel(), LinesPanel()])),
      ]) {
        await open(t, page, size: size, words: words, settings: hearts, shots: 2, runs: true);
        expect(t.takeException(), isNull);
        await rest(t);
      }
    });
  }

  testWidgets('all looks on one picture: a tap takes that camera', (t) async {
    await open(t, const TryAllPage(), settings: hearts, runs: true);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 600));
    await open(t, const _Goes(), settings: hearts, runs: true);
    await t.tap(find.text('go'));
    await onDisk(t);
    expect(find.text('All looks'), findsOneWidget);
    await t.tap(find.bySemanticsLabel(RegExp('^lagoon')));
    await t.pumpAndSettle();
    expect(now(), 'lagoon');
    expect(find.text('go'), findsOneWidget);
    await rest(t);
  });

  testWidgets('all looks on an old photo: a tap develops it with that look, and the original stays', (t) async {
    await open(t, const _Goes(older: true), settings: hearts, shots: 2, runs: true);
    final s = ref.read(shotsProvider).last;
    final original = File(s.originalPath).readAsBytesSync();
    s.recipeFile.writeAsStringSync(
      '{"version":1,"camera":"ruby","p":{"con":90},"seed":7,"shape":1.0,"mirror":true,'
      '"stamp":{"date":"2020-01-01T10:00"},"second":{"camera":"frost","p":{}},"later":3}',
    );
    await t.tap(find.text('go'));
    await onDisk(t);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await onDisk(t);
    final plate = testCameras.firstWhere((c) => c.id == 'plate');
    await t.scrollUntilVisible(find.bySemanticsLabel(RegExp('^${plate.name},')), 300);
    await t.ensureVisible(find.bySemanticsLabel(RegExp('^${plate.name},')));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel(RegExp('^${plate.name},')));
    await onDisk(t);
    final r = (await t.runAsync(s.recipe))!;
    expect((r.camera, r.seed), ('plate', 7));
    expect(r.p, plate.p);
    expect((r.rest['shape'], r.rest['mirror'], r.rest['later']), (1, true, 3));
    expect((r.rest['stamp'], r.rest['second']), (null, null));
    expect(File(s.originalPath).readAsBytesSync(), original);
    expect(ref.read(shotsProvider).last.camera, 'plate');
    expect(now(), 'ruby');
    await rest(t);
  });
}

/// A page to come from, so that choosing has somewhere to go back to.
class _Goes extends ConsumerWidget {
  const _Goes({this.older = false});
  final bool older;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
    child: YfPrimaryButton(
      label: 'go',
      onTap: () => Navigator.of(context).push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => TryAllPage(shot: older ? ref.read(shotsProvider).last.id : null),
        ),
      ),
    ),
  );
}
