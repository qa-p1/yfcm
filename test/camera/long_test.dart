// The mode for long light: its words, its times, and what stands on a small page.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/camera/modes/long.dart';
import 'package:yfcm/core/bridge/api/long.dart' as rust;
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/long.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';

import '../help/app.dart';
import '../help/camera.dart';

class _Runs extends LongLight {
  _Runs(this._now);
  final Long _now;
  @override
  Long build() => _now;
}

rust.LongTold told({double time = 3, bool lost = false, bool quick = false, int caught = 0}) => rust.LongTold(
  frames: 9,
  time: time,
  done: 0.3,
  over: false,
  lost: lost,
  quick: quick,
  caught: caught,
  stars: 0,
  turned: 0,
  more: 0,
  turn: 0,
  full: false,
);

Map<String, Object?> settings(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(LongPanel))).read(settingsProvider);

void main() {
  final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());

  test('times are said shortly', () {
    expect([0.25, 0.1].map(howLong), ['1/4 s', '1/10 s']);
    expect([1.0, 2.5, 15.0, 60.0, 90.0, 1800.0].map(howLong), ['1 s', '2.5 s', '15 s', '1 min', '1.5 min', '30 min']);
    expect([7.0, 750.0].map(clock), ['0:07', '12:30']);
  });

  test('each step of a grey glass doubles the time, and only for smooth water', () {
    double at(int steps, [LongWay w = LongWay.smooth]) => longSeconds({'greyGlass': steps}, w, 1 / 64);
    expect(at(6), 1);
    expect(at(10), 16);
    expect(at(0), 4);
    expect(at(6, LongWay.lights), 15);
    expect(longSeconds({'greyGlass': 10}, LongWay.smooth, 30), 1800, reason: 'half an hour is the longest');
  });

  test('a way that nobody knows any more is the first one', () {
    expect(longWayOf({'longWay': 'night'}), LongWay.smooth);
    expect(longWayOf({'longWay': 'storm'}), LongWay.storm);
  });

  Widget page(Widget child, {Map<String, Object?> settings = const {}, Long now = const Long()}) => inApp(
    Material(child: Center(child: child)),
    places: tempPlaces(),
    settings: settings,
    overrides: [
      captureProvider.overrideWithValue(TestCamera()),
      camerasProvider.overrideWith((_) async => cameras),
      longProvider.overrideWith(() => _Runs(now)),
    ],
  );

  testWidgets('the way and the time are chosen, also on a small page with large words', (t) async {
    asPhone(t, size: const Size(320, 568), words: 1.6);
    await t.pumpWidget(page(const LongPanel()));
    await t.pumpAndSettle();
    await t.tap(find.text('Lights'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('15 seconds'), findsOneWidget);
    await t.tap(find.text('8 s'));
    await t.pumpAndSettle();
    final said = settings(t);
    expect(said.pick(longWaySetting), 'lights');
    expect(said.pick(longTimes)['lights'], 8);
  });

  testWidgets('a grey glass says which time comes out of it, and goes off again', (t) async {
    asPhone(t);
    await t.pumpWidget(page(const LongPanel()));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel(RegExp('^Grey glass')));
    await t.pumpAndSettle();
    expect(settings(t).pick(greyGlass), 6);
    expect(find.bySemanticsLabel(RegExp('^That is')), findsOneWidget);
    await t.tap(find.bySemanticsLabel(RegExp('^Without grey glass')));
    await t.pumpAndSettle();
    expect(settings(t).pick(greyGlass), 0);
  });

  testWidgets('what was caught is counted, and the night asks for a still hand', (t) async {
    asPhone(t);
    await t.pumpWidget(
      page(
        const LongPanel(),
        now: Long(way: LongWay.storm, seconds: 60, now: told(caught: 2)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('0:03 of 1:00'), findsOneWidget);
    expect(find.text('2 caught'), findsOneWidget);
    for (final (now, word) in [
      (told(), 'Hold still'),
      (told(quick: true), 'A little calmer'),
      (told(lost: true), 'Hold it as you did at the start'),
    ]) {
      await t.pumpWidget(
        KeyedSubtree(
          key: ValueKey(word),
          child: page(
            const SizedBox(width: 300, height: 400, child: NightOver()),
            now: Long(way: LongWay.night, seconds: 5, now: now),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(word), findsOneWidget);
    }
  });
}
