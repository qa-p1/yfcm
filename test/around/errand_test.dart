import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/kit.dart';
import 'package:yfcm/around/errand/after.dart';
import 'package:yfcm/around/errand/errand_pages.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/errand.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';

import '../help/app.dart';

/// Hands out the original as the finished photo.
class _Quick extends Darkroom {
  @override
  Future<File> finished(Shot shot) async => File(shot.originalPath);
  @override
  void develop(String id) {}
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final asked = <MethodCall>[];
  setUp(() {
    asked.clear();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(errandDoor, (c) async {
      asked.add(c);
      return c.method == 'unlock' ? false : null;
    });
  });

  test('says which pages an errand may open', () {
    expect(Errand.of(const ['--locked']), Errand.locked);
    expect(Errand.of(const ['--one-photo']), Errand.photo);
    expect(Errand.of(const ['photo.jpg']), Errand.none);
    for (final p in ['/roll', '/roll/x', '/edit/x', '/settings', '/steal', '/backup', '/log']) {
      expect(Errand.none.way(Uri.parse(p)), isNull);
      for (final e in [Errand.locked, Errand.photo]) {
        expect(e.way(Uri.parse(p)), p.startsWith('/roll') ? '/since' : '/closed', reason: p);
      }
    }
    expect(Errand.locked.shoots('video', page: false), isTrue);
    expect(Errand.locked.shoots('booth', page: true), isFalse);
    expect(Errand.photo.shoots('video', page: false), isFalse);
    for (final p in ['/', '/shelf', '/shelf/ruby', '/since', '/closed']) {
      expect(Errand.locked.way(Uri.parse(p)), isNull, reason: p);
    }
  });

  test('photos of before are not even read, and the list of the roll stays whole', () async {
    final places = tempPlaces();
    fillRoll(places, 5);
    final index = places.file('index.json').readAsStringSync();
    ProviderContainer open(Errand e) {
      final c = ProviderContainer(
        overrides: [
          placesProvider.overrideWithValue(places),
          settingsProvider.overrideWith(Settings.new),
          errandProvider.overrideWithValue(e),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    final locked = open(Errand.locked), shots = locked.read(shotsProvider.notifier);
    expect(locked.read(shotsProvider), isEmpty);
    await shots.ready;
    await shots.again();
    expect(locked.read(shotsProvider), isEmpty);
    final folder = shots.folder();
    File('${folder.path}/original.jpg').writeAsBytesSync(tinyJpeg);
    await shots.add(
      Shot(
        id: folder.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
        folder: folder.path,
        taken: DateTime.now(),
        original: 'original.jpg',
        camera: 'ruby',
      ),
    );
    await shots.save();
    expect(locked.read(rollProvider), hasLength(1));
    expect(places.file('index.json').readAsStringSync(), index);

    // The app itself finds it.
    final whole = open(Errand.none);
    whole.read(shotsProvider);
    await whole.read(shotsProvider.notifier).ready;
    expect(whole.read(rollProvider), hasLength(6));
  });

  test('the app finds what an errand took when the person comes back', () async {
    final places = tempPlaces();
    final app = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(Settings.new),
        darkroomProvider.overrideWith(_Quick.new),
      ],
    );
    addTearDown(app.dispose);
    app.read(shotsProvider);
    await app.read(shotsProvider.notifier).ready;
    fillRoll(places, 2);
    final look = app.read(afterErrandProvider);
    await look();
    expect(app.read(rollProvider), isEmpty, reason: 'nobody said that there is something');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(errandDoor, (c) async => c.method == 'tookPhotos');
    await look();
    expect(app.read(rollProvider), hasLength(2));
  });

  Future<(ProviderContainer, GoRouter)> page(WidgetTester t, Errand errand) async {
    final router = GoRouter(
      redirect: (_, s) => errand.way(s.uri),
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('camera')),
        ),
        GoRoute(path: '/since', builder: (_, _) => const SincePage()),
        GoRoute(path: '/closed', builder: (_, _) => const ClosedPage()),
        GoRoute(path: '/settings', builder: (_, _) => const Text('never')),
        GoRoute(path: '/roll', builder: (_, _) => const Text('never')),
      ],
    );
    final places = tempPlaces();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          placesProvider.overrideWithValue(places),
          settingsProvider.overrideWith(Settings.new),
          errandProvider.overrideWithValue(errand),
          darkroomProvider.overrideWith(_Quick.new),
        ],
        child: MaterialApp.router(
          theme: yfTheme(YfBrand.yfcm.light),
          routerConfig: router,
          builder: (_, child) => ErrandGuard(router: router, child: child!),
        ),
      ),
    );
    await t.pumpAndSettle();
    return (ProviderScope.containerOf(t.element(find.text('camera'))), router);
  }

  /// Photos are opened outside of the time of the test, and something turns until they are there.
  Future<void> rest(WidgetTester t) async {
    for (var i = 0; i < 40; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  Future<Shot> shoot(WidgetTester t, ProviderContainer c, {int seen = 1}) async {
    final shots = c.read(shotsProvider.notifier), folder = shots.folder();
    File('${folder.path}/original.jpg').writeAsBytesSync(tinyJpeg);
    File('${folder.path}/view.jpg').writeAsBytesSync(tinyJpeg);
    final s = Shot(
      id: folder.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
      folder: folder.path,
      taken: DateTime.now(),
      original: 'original.jpg',
      camera: 'ruby',
      seen: seen,
    );
    await t.runAsync(() => shots.add(s));
    await rest(t);
    return s;
  }

  testWidgets('a locked phone shows the photos since then, and the rest asks to unlock', (t) async {
    asPhone(t, size: const Size(320, 568), words: 1.6);
    final (c, router) = await page(t, Errand.locked);
    unawaited(router.push('/settings'));
    await t.pumpAndSettle();
    expect(find.text('never'), findsNothing);
    expect(asked.map((c) => c.method), contains('unlock'));
    await t.ensureVisible(find.text('Back to the camera'));
    await t.tap(find.text('Back to the camera'));
    await t.pumpAndSettle();
    expect(find.text('camera'), findsOneWidget);

    await shoot(t, c);
    await shoot(t, c);
    expect(find.text('camera'), findsOneWidget, reason: 'the camera goes on');
    unawaited(router.push('/roll/x'));
    await rest(t);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(Image), findsWidgets);
    expect(find.textContaining('2 photos'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('another app gets the photo that the person chose, and only once', (t) async {
    asPhone(t, size: const Size(320, 568), words: 1.6);
    final (c, _) = await page(t, Errand.photo);
    await shoot(t, c);
    expect(find.text('Use this photo'), findsOneWidget);
    await t.tap(find.text('Another one'));
    await t.pumpAndSettle();
    expect(find.text('camera'), findsOneWidget);

    final s = await shoot(t, c);
    await t.tap(find.text('Use this photo'));
    await t.tap(find.text('Use this photo'), warnIfMissed: false);
    // It turns until the system closes the page.
    await t.pump(const Duration(milliseconds: 400));
    final said = asked.where((c) => c.method == 'answer').toList();
    expect(said, hasLength(1));
    expect(said.single.arguments, s.originalPath);
    expect(t.takeException(), isNull);
  });
}
