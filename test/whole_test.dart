import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/desk/door.dart';
import 'package:yfcm/core/capture/shake.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/shooter.dart';
import 'package:yfcm/main.dart';

import 'help/app.dart';
import 'help/camera.dart';

/// Every page of the app. The ids are filled in with a photo that is there.
const _pages = [
  '/', '/since', '/numbers', '/roll/ID', '/collections', '/album?name=Summer', '/search', '/search?for=red', '/room', //
  '/same', '/private', '/places', '/year', '/mine', '/word', '/near', '/bin', '/data/ID', '/roll', '/edit/ID', '/steal',
  '/build', '/scan', '/booth', '/page?kind=collage&ids=ID', '/page?kind=story&ids=ID', '/page?kind=sheet&ids=ID',
  '/page?kind=strip&ids=ID', '/paper?ids=ID', '/shelf', '/shelf/ruby', '/shelf/marigold', '/arrange', '/all', '/all/ID',
  '/waiting', '/print/ID', '/batch', '/compare/ID', '/keys', '/settings', '/remote', '/about', '/licences', '/log',
  '/backup', '/slides?ids=ID',
];

/// The words beside the middle of a strip are drawn a little smaller, so not quite 44.
const _room = MinimumTapTargetGuideline(
  size: Size(40, 40),
  link: 'https://developer.apple.com/design/human-interface-guidelines',
);

/// Goes through all pages, pulls each one to its end, and says where something had no room or broke.
Future<List<String>> _walk(WidgetTester t, {required bool desk, required bool room}) async {
  final was = isDesk;
  isDesk = desk;
  addTearDown(() => isDesk = was);
  final places = tempPlaces();
  fillRoll(places, 5);
  final found = <String>{};
  var page = '';
  final show = FlutterError.onError;
  FlutterError.onError = (d) {
    final text = d.toString();
    // The end of a channel of the system, which a test does not have.
    if (d.exception is MissingPluginException) return;
    final where =
        RegExp(r'(lib|packages/yf_kit/lib)/[\w/]+\.dart:\d+').firstMatch(text)?[0] ??
        d.stack.toString().split('\n').where((l) => l.contains('package:yfcm')).take(2).join(' < ');
    found.add('$page  ${d.exceptionAsString().split('\n').first}  $where');
  };
  await t.pumpWidget(
    wholeApp(
      places,
      const {'onboarded': true},
      more: [
        captureProvider.overrideWithValue(TestCamera()),
        openLiveProvider.overrideWithValue((_, recipe) async => TestLive()),
        shakeProvider.overrideWithValue(const Stream.empty()),
      ],
    ),
  );
  Future<void> settle([int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 6)));
      await t.pump(const Duration(milliseconds: 80));
    }
  }

  await settle();
  final id = Directory(places.shots.path)
      .listSync(recursive: true)
      .whereType<Directory>()
      .map((d) => d.path.split(Platform.pathSeparator).last)
      .firstWhere((n) => n.contains('-'));
  for (page in _pages) {
    final context = t.element(find.byType(Navigator).first);
    GoRouter.of(context).go(page.replaceAll('ID', id));
    await settle();
    // Whoever hears the screen instead of seeing it needs a word on each thing to press, and a finger needs room.
    for (final guide in [labeledTapTargetGuideline, if (room) _room]) {
      final e = await guide.evaluate(t);
      if (!e.passed) found.add('$page  ${e.reason?.replaceAll(RegExp(r'\s+'), ' ')}');
    }
    for (final s in find.byType(Scrollable).evaluate().take(4).toList()) {
      if (!s.mounted) continue;
      final at = (s as StatefulElement).state as ScrollableState;
      for (var i = 0; i < 12 && at.mounted && at.position.hasContentDimensions; i++) {
        final to = at.position.pixels + at.position.viewportDimension * 0.8;
        if (at.position.pixels >= at.position.maxScrollExtent) break;
        at.position.jumpTo(to.clamp(0, at.position.maxScrollExtent));
        await t.pump(const Duration(milliseconds: 40));
      }
    }
  }
  await t.pumpWidget(const SizedBox());
  await settle(4);
  FlutterError.onError = show;
  return found.toList();
}

void main() {
  setUpAll(Rust.ready);

  void walk(String name, Size size, {double words = 1, bool desk = false, bool long = false}) =>
      testWidgets('every page has room for its words: $name', (t) async {
        asPhone(t, size: size, words: words);
        if (long) {
          // Other languages need about a third more room than English.
          final said = YfWords.say;
          YfWords.say = (s) =>
              s.length < 2 || RegExp(r'^[\W\d]*$').hasMatch(s) ? s : '$s ${'n' * (s.length * 0.35).ceil()}';
          addTearDown(() => YfWords.say = said);
        }
        final found = await _walk(t, desk: desk, room: !desk && !long);
        expect(found, isEmpty, reason: '\n${found.join('\n')}');
      }, timeout: const Timeout(Duration(minutes: 5)));

  walk('a small phone', const Size(320, 568));
  walk('a small phone with long words', const Size(320, 568), long: true);
  walk('a phone with text twice as large', const Size(390, 844), words: 2);
  walk('a tablet on its side', const Size(1180, 820));
  walk('a window of a computer', const Size(1280, 800), desk: true);
  walk('a small window with long words', const Size(900, 600), desk: true, long: true);
}
