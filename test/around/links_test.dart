import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/kit.dart';
import 'package:yfcm/around/follow.dart';
import 'package:yfcm/core/bridge/api/live.dart' show LiveShape;
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/errors.dart';
import 'package:yfcm/core/files/bring.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/links.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/modes.dart';
import 'package:yfcm/core/recipe.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/core/slots.dart';

import '../help/app.dart';
import '../help/camera.dart';
import '../help/shelf.dart';

const _film = ShootMode(id: 'video', name: 'video', icon: Ph.filmStrip);

class _Bring extends Bring {
  _Bring(super.ref);
  static final List<(String, String?)> all = [];

  @override
  Future<Shot> photo(String path, {Camera? as, Map<String, Object?>? settings}) async {
    if (path.contains('bad')) throw YfTrouble(Trouble.openFailed);
    all.add((path, as?.id));
    return Shot(id: 'n${all.length}', folder: '/x', taken: DateTime(2026), original: 'o.jpg', camera: as?.id ?? '');
  }
}

void main() {
  test('reads links with one, two or three strokes, and no others', () {
    for (final l in ['yfcm://camera/ruby', 'yfcm:camera/ruby', 'yfcm:///camera/ruby', 'YFCM://Camera/ruby']) {
      final r = YfLink.read(l)!;
      expect((r.to, r.id), (LinkTo.camera, 'ruby'), reason: l);
    }
    expect(YfLink.read('yfcm://camera')!.id, isEmpty);
    expect(YfLink.read('yfcm://shoot?camera=ruby&timer=3')!.words, {'camera': 'ruby', 'timer': '3'});
    for (final l in ['yfcm://cameras', 'yfcm:look/abc', 'https://camera/ruby', 'yfcm:', 'camera/ruby', 'yfcm://%%%']) {
      expect(YfLink.read(l), isNull, reason: l);
    }
  });

  late GoRouter router;
  late TestCamera camera;
  Future<ProviderContainer> app(WidgetTester t, {Map<String, Object?> settings = const {}, bool party = false}) async {
    camera = TestCamera();
    final places = tempPlaces();
    GoRoute page(String path) => GoRoute(
      path: path,
      builder: (_, s) => Scaffold(body: Text('page ${s.uri}')),
    );
    router = GoRouter(
      routes: [
        for (final p in ['/', '/roll', '/roll/:id', '/steal', '/booth', '/settings', '/remote', '/near']) page(p),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          placesProvider.overrideWithValue(places),
          settingsProvider.overrideWith(() => Settings(settings)),
          openLiveProvider.overrideWithValue((LiveShape _, Recipe _) async => TestLive()),
          modesProvider.overrideWithValue(const [photoMode, _film]),
          partyProvider.overrideWithValue(party),
          nearPagesProvider.overrideWithValue(const {'photos': '/near'}),
          followLinkProvider.overrideWith(followLink),
          ...shelfOverrides(camera: camera).cast(),
          bringProvider.overrideWith(_Bring.new),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    return ProviderScope.containerOf(t.element(find.textContaining('page')));
  }

  Future<bool?> go(WidgetTester t, ProviderContainer c, String link, {List<String> files = const []}) async {
    bool? said;
    unawaited(c.read(followLinkProvider)(router, link, files: files).then((v) => said = v));
    for (var i = 0; i < 20 && said == null; i++) {
      await onDisk(t);
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpAndSettle();
    return said;
  }

  testWidgets('a camera is in use, and the page of the camera is in front', (t) async {
    final c = await app(t);
    unawaited(router.push('/roll'));
    await t.pumpAndSettle();
    expect(await go(t, c, 'yfcm://camera/neon'), isTrue);
    expect(c.read(chosenProvider)!.id, 'neon');
    expect(find.text('page /'), findsOneWidget);
    // One that nobody knows changes nothing.
    expect(await go(t, c, 'yfcm://camera/nobody'), isTrue);
    expect(c.read(chosenProvider)!.id, 'neon');
  });

  testWidgets('pages open once', (t) async {
    final c = await app(t);
    for (final p in ['roll', 'steal', 'booth', 'settings', 'remote']) {
      expect(await go(t, c, 'yfcm://$p'), isTrue);
      expect(find.text('page /$p'), findsOneWidget);
    }
    await go(t, c, 'yfcm://roll/abc');
    expect(find.text('page /roll/abc'), findsOneWidget);
    router.pop();
    await t.pumpAndSettle();
    expect(find.text('page /'), findsOneWidget);
  });

  testWidgets('shoot takes one photo as soon as there is a picture', (t) async {
    final c = await app(t);
    final sub = c.listen(shooterProvider, (_, _) {});
    addTearDown(sub.close);
    unawaited(c.read(shooterProvider.notifier).open());
    expect(await go(t, c, 'yfcm://shoot?camera=ruby'), isTrue);
    await onDisk(t);
    expect(camera.taken, 1);
    expect(c.read(chosenProvider)!.id, 'ruby');
  });

  testWidgets('film turns the mode on', (t) async {
    final c = await app(t);
    await go(t, c, 'yfcm://film');
    expect(c.read(modeProvider).id, 'video');
  });

  testWidgets('photos behind a link are developed with its camera, and one from the Lock Screen moves no page', (
    t,
  ) async {
    final c = await app(t);
    _Bring.all.clear();
    expect(await go(t, c, 'yfcm://kept?camera=ruby', files: ['/a.jpg', '/bad.jpg', '/b.jpg']), isTrue);
    expect(_Bring.all, [('/a.jpg', 'ruby'), ('/b.jpg', 'ruby')]);
    expect(find.text('page /'), findsOneWidget);
    expect(find.text(Trouble.openFailed.what), findsOneWidget);
    expect(await go(t, c, 'yfcm://develop?camera=nobody', files: ['/c.jpg']), isTrue);
    expect(_Bring.all.last, ('/c.jpg', null));
    expect(find.text('page /roll/n3'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('a link names no files by itself', (t) async {
    final c = await app(t);
    _Bring.all.clear();
    await go(t, c, 'yfcm://develop?camera=ruby&files=/etc/passwd');
    expect(_Bring.all, isEmpty);
    expect(await go(t, c, 'yfcm://steal', files: ['/a b.jpg']), isTrue);
    expect(find.text('page /steal?from=%2Fa+b.jpg'), findsOneWidget);
  });

  testWidgets('a code of another device goes to its page', (t) async {
    final c = await app(t);
    const code = 'yfcm:near/photos/482913/47130/192.168.1.7';
    expect(await go(t, c, code), isTrue);
    expect(find.text('page ${Uri(path: '/near', queryParameters: {'code': code})}'), findsOneWidget);
    expect(await go(t, c, 'yfcm:near/other/482913/47130/192.168.1.7'), isFalse);
  });

  testWidgets('at a party the booth stays', (t) async {
    final c = await app(t, party: true);
    expect(await go(t, c, 'yfcm://roll'), isTrue);
    expect(find.text('page /'), findsOneWidget);
    expect(await go(t, c, 'yfcm:look/abc'), isTrue);
  });
}
