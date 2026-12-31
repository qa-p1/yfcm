// The back of the camera as the whole page: every part of it does what it says.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/body/painter.dart';
import 'package:yfcm/body/view.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart' hide Finder;
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/core/slots.dart';

import '../help/app.dart';
import '../help/camera.dart';
import '../help/shelf.dart';

class _Quiet extends Darkroom {
  @override
  void develop(String id) {}
}

BodyLayout _layout(Camera c) => BodyPainter.layoutOf(BodySketch.of(c, BodySide.back));

/// The first camera whose back has this part of this kind.
Camera _with(BodyUse use, BodyKind kind) =>
    testCameras.firstWhere((c) => _layout(c).controls.any((o) => o.use == use && o.kind == kind));

void main() {
  late ProviderContainer ref;
  late TestCamera camera;
  var controls = 0;

  setUpAll(Rust.ready);

  Future<void> open(
    WidgetTester t,
    Camera c, {
    Size size = const Size(390, 844),
    double words = 1,
    Map<String, Object?> settings = const {},
  }) async {
    asPhone(t, size: size, words: words);
    controls = 0;
    camera = TestCamera();
    await t.pumpWidget(
      inApp(
        Consumer(
          builder: (context, r, _) {
            ref = ProviderScope.containerOf(context);
            final live = r.watch(shooterProvider.select((s) => s.live));
            return Material(
              color: Colors.black,
              child: BodyViewPage(
                picture: live == null ? const SizedBox() : LiveView(live),
                onControls: () => controls++,
              ),
            );
          },
        ),
        places: tempPlaces(),
        settings: {'camera': c.id, 'bodyView': true, ...settings},
        others: {'/shelf': (_) => const Text('the shelf'), '/roll/:id': (_) => const Text('the photos')},
        overrides: [
          ...shelfOverrides(camera: camera),
          darkroomProvider.overrideWith(_Quiet.new),
          openLiveProvider.overrideWithValue((_, _) async => TestLive()),
        ],
      ),
    );
    await t.pump();
    // Some of it waits for the clock of the test and some for the real one, so both go on in turns.
    unawaited(ref.read(shooterProvider.notifier).open());
    await onDisk(t);
  }

  Future<void> rest(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 600));
  }

  Finder part(BodyUse use) => find.bySemanticsLabel(use == BodyUse.shutter ? 'Take a photo' : use.label).last;

  testWidgets('the shutter works when the finger lands', (t) async {
    await open(t, testCameras.first);
    await t.runAsync(() async {
      final g = await t.startGesture(t.getCenter(part(BodyUse.shutter)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(camera.taken, 1);
      await g.up();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(camera.taken, 1);
    expect(ref.read(shotsProvider).length, 1);
    await rest(t);
  });

  testWidgets('buttons: photos, turn around, cameras and controls', (t) async {
    await open(t, _with(BodyUse.controls, BodyKind.button));
    await t.tap(part(BodyUse.controls));
    await t.pumpAndSettle();
    expect(controls, 1);
    await t.tap(part(BodyUse.turn));
    await onDisk(t);
    expect(ref.read(shooterProvider).side, Side.front);
    await t.tap(find.bySemanticsLabel('Cameras').first);
    await t.pumpAndSettle();
    expect(find.text('the shelf'), findsOneWidget);
    await rest(t);
  });

  testWidgets('a dial for the light clicks in thirds and stays where it was turned', (t) async {
    await open(t, _with(BodyUse.light, BodyKind.dial));
    await t.drag(part(BodyUse.light), const Offset(40, 0));
    await t.pumpAndSettle();
    final ev = ref.read(shooterProvider).ev;
    expect(ev, greaterThan(0.3));
    expect((ev * 3) % 1, closeTo(0, 1e-6));
    // Turning it never pulls the camera away.
    expect(ref.read(chosenProvider)!.id, _with(BodyUse.light, BodyKind.dial).id);
    await rest(t);
  });

  testWidgets('two thumbs do not disturb each other', (t) async {
    await open(t, _with(BodyUse.light, BodyKind.dial));
    final dial = await t.startGesture(t.getCenter(part(BodyUse.light)), pointer: 7);
    await dial.moveBy(const Offset(30, 0));
    await t.pump();
    final ev = ref.read(shooterProvider).ev;
    expect(ev, greaterThan(0));
    final shutter = await t.startGesture(t.getCenter(part(BodyUse.shutter)), pointer: 8);
    await dial.moveBy(const Offset(1, 0));
    await t.pump();
    expect(ref.read(shooterProvider).ev, closeTo(ev, 0.34));
    await shutter.up();
    await dial.up();
    await onDisk(t);
    expect(camera.taken, 1);
    await rest(t);
  });

  testWidgets('the switch of the flash goes through its places, and follows the panel', (t) async {
    await open(t, _with(BodyUse.flash, BodyKind.toggle));
    String flash() => ref.read(settingsProvider).pick(flashSetting);
    await t.tap(part(BodyUse.flash));
    await t.pumpAndSettle();
    expect(flash(), 'auto');
    await t.drag(part(BodyUse.flash), const Offset(60, 0));
    await t.pumpAndSettle();
    expect(flash(), 'on');
    ref.read(settingsProvider.notifier).set(flashSetting, 'off');
    await t.pumpAndSettle();
    expect(t.getSemantics(part(BodyUse.flash)).value, 'Off');
    await rest(t);
  });

  testWidgets('a lever and a rocker for the lens', (t) async {
    final lever = testCameras.where(
      (c) => _layout(c).controls.any((o) => o.use == BodyUse.lens && o.kind == BodyKind.lever),
    );
    final rocker = testCameras.where(
      (c) => _layout(c).controls.any((o) => o.use == BodyUse.lens && o.kind == BodyKind.rocker),
    );
    for (final c in [lever.first, rocker.first]) {
      await open(t, c);
      final before = ref.read(shooterProvider).zoom;
      await t.tapAt(t.getRect(part(BodyUse.lens)).topCenter + const Offset(0, 6));
      await t.pumpAndSettle();
      expect(ref.read(shooterProvider).zoom, isNot(before), reason: c.id);
      await rest(t);
    }
  });

  testWidgets('pulled to the side, the next favourite comes', (t) async {
    final row = [for (final c in testCameras.take(3)) c.id];
    await open(t, testCameras.first, settings: {'favourites': row});
    // On the picture, as a thumb does it, with a finger and with a mouse.
    final from = Offset(200, t.getRect(find.byType(LiveView).first).center.dy);
    await t.flingFrom(from, const Offset(-200, 0), 1200);
    await t.pumpAndSettle();
    expect(ref.read(chosenProvider)!.id, row[1]);
    await t.dragFrom(from, const Offset(-240, 0), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(ref.read(chosenProvider)!.id, row[2]);
    await t.tap(find.bySemanticsLabel('The camera before'));
    await t.pumpAndSettle();
    expect(ref.read(chosenProvider)!.id, row[1]);
    // Chosen elsewhere, the row follows.
    ref.read(chosenProvider.notifier).use(testCameras.first);
    await t.pumpAndSettle();
    expect(find.text('${testCameras.first.name}  ${testCameras.first.year}', findRichText: true), findsOneWidget);
    await rest(t);
  });

  testWidgets('the way out is on the page', (t) async {
    await open(t, testCameras.first);
    await t.tap(find.bySemanticsLabel('Leave the body view'));
    await t.pumpAndSettle();
    expect(ref.read(settingsProvider).pick(bodyViewSetting), isFalse);
    await rest(t);
  });

  for (final (size, words) in [
    (const Size(320, 568), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(844, 390), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('fits ${size.width} x ${size.height}, with a lying picture too', (t) async {
      for (final shape in ['3:4', '16:9']) {
        // One of each group.
        final seen = <String>{};
        for (final c in [...testCameras, ...testSecrets].where((c) => seen.add(c.group))) {
          await open(
            t,
            c,
            size: size,
            words: words,
            settings: {
              'shape': shape,
              'found': [for (final s in testSecrets) s.id],
            },
          );
          expect(t.takeException(), isNull, reason: c.id);
          final page = Offset.zero & size;
          for (final o in _layout(c).controls) {
            final r = t.getRect(part(o.use));
            expect(page.contains(r.center), isTrue, reason: '${c.id} ${o.use}');
          }
          await rest(t);
        }
      }
    });
  }
}
