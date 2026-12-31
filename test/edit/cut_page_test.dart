// The page for films: every tool on small screens with large words, names for screen readers, and what buttons and fingers do.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/bridge/api/live.dart' show setHome;
import 'package:yfcm/core/film/cut.dart';
import 'package:yfcm/core/film/jobs.dart';
import 'package:yfcm/core/film/pick.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/edit/cut/cut_page.dart';
import 'package:yfcm/edit/cut/line.dart';
import 'package:yfcm/edit/cut/work.dart';

import '../help/app.dart';
import '../help/film.dart';

void main() {
  setUpAll(Rust.ready);

  Future<void> wait(WidgetTester t, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  /// The page with one film of three seconds on it.
  Future<(ProviderContainer, String)> page(WidgetTester t, {List<dynamic> overrides = const []}) async {
    // Nobody shows textures in a test.
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('yfcm/capture'),
      (c) async => c.method == 'texture' ? 1 : null,
    );
    final places = tempPlaces();
    final id = (await t.runAsync(() async {
      await setHome(path: places.data.path);
      return filmInRoll(places);
    }))!;
    await t.pumpWidget(
      inApp(
        CutPage(id: id),
        places: places,
        overrides: overrides,
      ),
    );
    for (var i = 0; i < 200 && find.byType(FilmLine).evaluate().isEmpty; i++) {
      await wait(t, 1);
    }
    await wait(t);
    return (ProviderScope.containerOf(t.element(find.byType(CutPage))), id);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await wait(t, 10);
  }

  Future<void> tool(WidgetTester t, CutTool to) async {
    final chip = find.bySemanticsLabel(to.label).first;
    await t.ensureVisible(chip);
    await t.pump();
    await t.tap(chip);
    await wait(t, 6);
  }

  for (final (size, words) in [
    (const Size(320, 568), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('every tool for a film fits at ${size.width.round()} with words of $words', (t) async {
      asPhone(t, size: size, words: words);
      final (c, id) = await page(t);
      final work = c.read(cutWorkProvider(id).notifier);
      for (var round = 0; round < 2; round++) {
        for (final to in CutTool.values) {
          await tool(t, to);
          expect(t.takeException(), isNull, reason: '$to');
          expect(t.getSize(find.bySemanticsLabel(to.label).first).height, greaterThanOrEqualTo(44));
        }
        // The second time with everything in use.
        work.step(
          'All',
          Cut.read(
            '{"ratio":1.0,"open":{"kind":"dip","long":0.4},"music":[{"id":9,"file":"original.mov","name":"A tune with a long name"}],'
            '"pieces":[{"id":1,"film":"original.mov","from":0,"to":1,"ramp":[[0,2],[0.5,0.5],[1,2]],"places":[{"at":0},{"at":1,"size":0.5}]},'
            '{"id":2,"film":"original.mov","from":1,"to":3,"back":true,"join":{"kind":"burn","long":0.5}}]}',
          ),
        );
        await wait(t, 6);
      }
      await close(t);
    });
  }

  testWidgets('split, take away, undo, and what a finger does on the line', (t) async {
    asPhone(t);
    final (c, id) = await page(t);
    Cut now() => c.read(cutWorkProvider(id))!.now;
    final line = t.getRect(find.byType(FilmLine));
    // The line is pulled under the middle.
    await t.dragFrom(line.center.translate(100, -10), const Offset(-120, 0));
    await wait(t);
    await t.tap(find.bySemanticsLabel('Split here'));
    await wait(t, 4);
    expect(now().pieces, hasLength(2));
    final cut = now().pieces.first.to;
    expect(cut, inExclusiveRange(0.4, 2.8));

    await t.tap(find.bySemanticsLabel(RegExp('Piece 1,')));
    await wait(t, 4);
    // Its end is pulled to the left.
    final end = find.bySemanticsLabel('End of the piece');
    await t.timedDrag(end, const Offset(-30, 0), const Duration(milliseconds: 200));
    await wait(t);
    expect(now().pieces.first.to, lessThan(cut - 0.1));
    expect(now().pieces.first.from, 0);
    expect(c.read(cutWorkProvider(id))!.steps.map((s) => s.what), ['As it was filmed', 'Split', 'End moved']);

    await t.tap(find.bySemanticsLabel('Later'));
    await wait(t, 4);
    expect(now().pieces.first.to, 3);
    await t.ensureVisible(find.bySemanticsLabel('Take away'));
    await t.tap(find.bySemanticsLabel('Take away'));
    await wait(t, 4);
    expect(now().pieces.single.to, 3);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await wait(t, 4);
    expect(now().pieces, hasLength(2));

    // A held piece goes somewhere else.
    final first = now().pieces.first.id;
    final g = await t.startGesture(t.getCenter(find.bySemanticsLabel(RegExp('Piece 1,'))));
    await wait(t, 14);
    await g.moveTo(Offset(line.right - 30, line.center.dy));
    await wait(t, 2);
    await g.up();
    await wait(t, 6);
    expect(now().pieces.last.id, first);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('it plays, and the keys know the way', (t) async {
    asPhone(t, size: const Size(1280, 800));
    final (c, id) = await page(t);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await wait(t, 20);
    expect(find.bySemanticsLabel('Stand still'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await wait(t, 4);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    }
    await wait(t, 4);
    await t.sendKeyEvent(LogicalKeyboardKey.keyI);
    await wait(t, 4);
    expect(c.read(cutWorkProvider(id))!.now.pieces.single.from, greaterThan(0.3));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await wait(t);
    expect(find.text('ground'), findsOneWidget);
    expect(c.read(shotsProvider).single.isCut, isTrue);
    await close(t);
  });

  testWidgets('a picture of the film becomes a photo with its look and its place', (t) async {
    asPhone(t);
    final (c, id) = await page(t);
    final work = c.read(cutWorkProvider(id).notifier);
    work.step('Shape', work.state!.now.put('ratio', 1.0));
    await wait(t, 4);
    await t.tap(find.bySemanticsLabel('Photo of this picture'));
    await wait(t, 30);
    final shots = c.read(shotsProvider);
    expect(shots, hasLength(2));
    final photo = shots.firstWhere((s) => !s.isFilm);
    expect((photo.original, photo.ratio), ('original.jpg', 1));
    final r = (await t.runAsync(photo.recipe))!;
    expect((r.rest['edit'] as Map)['crop'], isNotNull);
    expect(find.text('The photo is in your roll.'), findsOneWidget);
    await close(t);
  });

  testWidgets('a film and music are added', (t) async {
    asPhone(t);
    late File more;
    final (c, id) = await page(
      t,
      overrides: [
        pickFilmsProvider.overrideWithValue(({required library, most = 0}) async => [more]),
        pickMusicProvider.overrideWithValue(() async => more),
      ],
    );
    final cache = Directory(c.read(shotsProvider).single.folder).parent.path;
    more = (await t.runAsync(() => smallFilm('$cache/more.mov', seconds: 1)))!;
    await t.ensureVisible(find.bySemanticsLabel('Add a film'));
    await t.tap(find.bySemanticsLabel('Add a film'));
    await wait(t);
    if (find.text('Files').evaluate().isNotEmpty) {
      await t.tap(find.text('Files'));
      await wait(t, 20);
    }
    expect(c.read(cutWorkProvider(id))!.now.pieces, hasLength(2));
    await tool(t, CutTool.music);
    await t.tap(find.bySemanticsLabel('Add music'));
    await wait(t, 20);
    expect(c.read(cutWorkProvider(id))!.now.music.single.name, 'more');
    expect(find.bySemanticsLabel('Comes softly'), findsOneWidget);
    await close(t);
  });

  testWidgets('the size is said before, and the file is made while the page is closed', (t) async {
    asPhone(t);
    final (c, _) = await page(t);
    await t.tap(find.bySemanticsLabel('Export'));
    await wait(t, 20);
    expect(find.textContaining('160 × 120, 0:03.0, about'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('File, GIF'));
    await wait(t, 10);
    expect(find.textContaining('480 × 360'), findsOneWidget);
    await t.ensureVisible(find.text('Make it'));
    await t.tap(find.text('Make it'));
    for (var i = 0; i < 100 && c.read(filmJobsProvider).isEmpty; i++) {
      await wait(t, 1);
    }
    expect(c.read(filmJobsProvider), hasLength(1));
    for (var i = 0; i < 200 && !c.read(filmJobsProvider).single.over; i++) {
      await wait(t, 2);
    }
    await wait(t, 4);
    final job = c.read(filmJobsProvider).single;
    expect((job.ready, job.wide, job.high), (true, 480, 360));
    expect(find.text('GIF ready'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    await close(t);
  });

  testWidgets('a live photo is one file with its film behind it', (t) async {
    asPhone(t);
    final (c, _) = await page(t);
    await t.tap(find.bySemanticsLabel('Export'));
    await wait(t, 20);
    await t.ensureVisible(find.bySemanticsLabel('File, Live photo'));
    await t.pump();
    await t.tap(find.bySemanticsLabel('File, Live photo'));
    await wait(t, 10);
    await t.ensureVisible(find.text('Make it'));
    await t.tap(find.text('Make it'));
    for (var i = 0; i < 200 && !(c.read(filmJobsProvider).firstOrNull?.over ?? false); i++) {
      await wait(t, 2);
    }
    final job = c.read(filmJobsProvider).single;
    expect(job.ready, isTrue);
    expect(job.file.path, endsWith('.jpg'));
    expect(job.file.parent.listSync(), hasLength(1));
    await close(t);
  });
}
