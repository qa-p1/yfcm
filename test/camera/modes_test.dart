// The list of modes, the strip, and what cameras switch on by themselves.
import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/kit.dart';
import 'package:yfcm/camera/mode_strip.dart';
import 'package:yfcm/camera/modes.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/modes.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';
import 'package:yfcm/core/widgets/glass.dart';

import '../help/app.dart';

/// A camera that nobody opens.
class _Off implements Capture {
  @override
  Stream<CaptureState> get states => const Stream.empty();
  @override
  Stream<Press> get buttons => const Stream.empty();
  @override
  Stream<void> get moved => const Stream.empty();
  @override
  Stream<double> get tilt => const Stream.empty();
  @override
  Future<List<Lens>> lenses() async => const [];
  @override
  Future<void> open(Lens lens, int live, CaptureSettings settings) async {}
  @override
  Future<void> set(CaptureSettings settings) async {}
  @override
  Future<Taken> take(String folder) => throw UnimplementedError();
  @override
  Future<void> close() async {}
}

void main() {
  final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
  String withMode(String m) => cameras.firstWhere((c) => c.mode == m || c.frame == m).id;
  final plain = cameras
      .firstWhere((c) => !cameraModes.any((m) => m.words.contains(c.mode) || m.words.contains(c.frame)))
      .id;

  List<dynamic> given({List<ShootMode>? modes}) => [
    captureProvider.overrideWithValue(_Off()),
    camerasProvider.overrideWith((_) async => cameras),
    modesProvider.overrideWithValue(modes ?? cameraModes),
  ];

  Future<ProviderContainer> start(String camera) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final Places places = tempPlaces();
    final c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(() => Settings({'camera': camera})),
        ...given().cast(),
      ],
    );
    addTearDown(c.dispose);
    c.listen(modeProvider, (_, _) {});
    await c.read(camerasProvider.future);
    await Future<void>.delayed(Duration.zero);
    return c;
  }

  void choose(ProviderContainer c, String id) => c.read(settingsProvider.notifier).set(const Setting('camera', ''), id);

  test('every word of a camera belongs to one mode at most, and the names fit on the strip', () {
    final words = [for (final m in cameraModes) ...m.words];
    expect(words.toSet().length, words.length);
    expect({for (final m in cameraModes) m.id}.length, cameraModes.length);
    for (final m in cameraModes) {
      expect(m.name.length, lessThan(10));
    }
  });

  test('a camera with a mode or a frame of its own switches it on, and off again when it goes', () async {
    for (final (word, id) in const [
      ('double', 'double'),
      ('half', 'half'),
      ('grid 4', 'four'),
      ('wiggle', 'wiggle'),
      ('sweep', 'wide'),
    ]) {
      if (!cameras.any((c) => c.mode == word || c.frame == word)) continue;
      // The one that was in use when the app was closed.
      final c = await start(withMode(word));
      expect(c.read(modeProvider).id, id, reason: word);
      choose(c, plain);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(modeProvider).id, 'photo', reason: word);
      choose(c, withMode(word));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(modeProvider).id, id, reason: word);
    }
  });

  test('a mode that a person chose stays with another camera', () async {
    final c = await start(plain);
    c.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.id == 'clone'));
    choose(c, cameras.lastWhere((x) => x.id != plain && x.mode == cameras.firstWhere((p) => p.id == plain).mode).id);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(modeProvider).id, 'clone');
  });

  test('a step goes along the strip, past pages, and ends at its ends', () async {
    final c = await start(plain);
    final modes = c.read(modeProvider.notifier);
    // Film stands to the left of photo, and nothing before it.
    expect(modes.step(-1)?.id, 'video');
    expect(modes.step(-1), isNull);
    final seen = [c.read(modeProvider).id];
    while (modes.step(1) != null) {
      seen.add(c.read(modeProvider).id);
    }
    expect(seen, [
      // There is no lens here, so nothing that asks for one.
      for (final m in c.read(modesHereProvider))
        if (m.page == null) m.id,
    ]);
  });

  test('the wide mode looks at all that the lens sees, and gives it back', () async {
    final c = await start(plain);
    c.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.whole));
    expect(c.read(finderProvider).shape, 3 / 4);
    c.read(modeProvider.notifier).use(photoMode);
    expect(c.read(finderProvider).shape, isNull);
  });

  Widget strip({List<ShootMode>? modes}) => inApp(
    const Material(
      child: Center(
        child: SizedBox(height: ModeStrip.height, child: ModeStrip()),
      ),
    ),
    places: tempPlaces(),
    settings: {'camera': plain},
    others: {'/booth': (_) => const Text('the booth')},
    overrides: given(modes: modes),
  );
  ShootMode now(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(ModeStrip))).read(modeProvider);

  testWidgets('a tap chooses, a pull shows more and chooses, a page opens only by a tap', (t) async {
    for (final (size, words) in const [(Size(320, 640), 1.6), (Size(390, 844), 1.0), (Size(1280, 800), 1.0)]) {
      asPhone(t, size: size, words: words);
      await t.pumpWidget(strip(modes: [...cameraModes.where((m) => !m.films)]));
      await t.pumpAndSettle();
      expect(t.getSize(find.byType(ModeStrip)).height, 44);
      for (final e in find.descendant(of: find.byType(ModeStrip), matching: find.byType(Tap)).evaluate()) {
        expect(e.size!.shortestSide, greaterThanOrEqualTo(44));
      }
      final middle = t.getCenter(find.byType(ModeStrip));
      final closed = t.getSize(find.byType(Glass)).width;
      // Far enough to be past the booth.
      await t.dragFrom(middle, Offset(-190 * words, 0));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 300));
      expect(t.getSize(find.byType(Glass)).width, greaterThan(closed));
      await t.pumpAndSettle(const Duration(milliseconds: 100));
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      final chosen = now(t);
      expect(chosen.page, isNull);
      expect(chosen.id, isNot('photo'));
      expect((t.getCenter(find.text(chosen.name)).dx - middle.dx).abs(), lessThan(2));
      expect(t.takeException(), isNull);
      final c = ProviderScope.containerOf(t.element(find.byType(ModeStrip)));
      c.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.id == 'double'));
      await t.pumpAndSettle();
      // A small pull opens the strip, and all of the neighbour is seen.
      await t.dragFrom(middle, const Offset(24, 0));
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('booth'));
      await t.pumpAndSettle();
      expect(find.text('the booth'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('pulled again and again, the strip goes past the booth to its end', (t) async {
    asPhone(t);
    await t.pumpWidget(strip(modes: [...cameraModes.where((m) => !m.films)]));
    await t.pumpAndSettle();
    final middle = t.getCenter(find.byType(ModeStrip));
    for (var i = 0; i < 16; i++) {
      await t.dragFrom(middle, const Offset(-110, 0));
      await t.pumpAndSettle();
    }
    final here = ProviderScope.containerOf(t.element(find.byType(ModeStrip))).read(modesHereProvider);
    expect(now(t).id, here.lastWhere((m) => m.page == null).id);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('another mode comes with one entry, and is not there when the device cannot do it', (t) async {
    asPhone(t);
    const film = ShootMode(id: 'film', name: 'film', icon: Ph.filmStrip);
    await t.pumpWidget(
      strip(
        modes: [
          photoMode,
          film,
          ShootMode(id: 'x', name: 'deep', icon: Ph.cube, here: (_) => false),
        ],
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('deep'), findsNothing);
    await t.tap(find.text('film'));
    await t.pumpAndSettle();
    expect(now(t).id, 'film');
    expect(t.getSemantics(find.bySemanticsLabel('film')).flagsCollection.isSelected.toBoolOrNull(), isTrue);
    await t.pump(const Duration(seconds: 2));
  });
}
