// The show of slides: the page on all sizes, and the film that comes out with the sound of the projector.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/bridge/api/cutting.dart' as rust;
import 'package:yfcm/core/film/jobs.dart';
import 'package:yfcm/core/film/pick.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/edit/cut/slides_page.dart';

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

  Future<ProviderContainer> page(WidgetTester t, int n, {List<dynamic> overrides = const []}) async {
    final places = tempPlaces();
    fillRoll(places, n);
    for (final f in places.shots.listSync(recursive: true).whereType<File>()) {
      if (f.path.endsWith('original.jpg')) File('assets/samples/canal.jpg').copySync(f.path);
    }
    final ids = [
      for (final f in places.shots.listSync(recursive: true))
        if (f.path.endsWith('original.jpg')) f.parent.path.split('/').last,
    ];
    await t.pumpWidget(
      inApp(
        SlidesPage(ids: ids),
        places: places,
        overrides: overrides,
      ),
    );
    await wait(t, 20);
    return ProviderScope.containerOf(t.element(find.byType(SlidesPage)));
  }

  for (final (size, words) in [
    (const Size(320, 568), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('the show of slides fits at ${size.width.round()} with words of $words', (t) async {
      asPhone(t, size: size, words: words);
      await page(t, 3);
      expect(t.takeException(), isNull);
      expect(find.text('Slide 1 of 3'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Later'));
      await wait(t, 4);
      expect(find.text('Slide 2 of 3'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Take this slide out'));
      await wait(t, 4);
      expect(find.text('Slide 2 of 2'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await wait(t, 4);
    });
  }

  testWidgets('a film with sound comes into the roll', (t) async {
    asPhone(t);
    late File tune;
    final c = await page(
      t,
      2,
      overrides: [pickMusicProvider.overrideWithValue(() async => tune), slidesLongestProvider.overrideWithValue(300)],
    );
    final folder = Directory(c.read(shotsProvider).first.folder).parent.path;
    tune = (await t.runAsync(() => smallFilm('$folder/tune.mov', seconds: 1)))!;
    await t.ensureVisible(find.text('Add music'));
    await t.tap(find.text('Add music'));
    await wait(t, 10);
    expect(find.text('tune'), findsOneWidget);
    await t.ensureVisible(find.bySemanticsLabel('Time for each'));
    await t.drag(find.bySemanticsLabel('Time for each'), const Offset(-320, 0));
    await wait(t, 4);
    await t.tap(find.text('Make the film'));
    for (var i = 0; i < 3000 && !(c.read(filmJobsProvider).firstOrNull?.over ?? false); i++) {
      await wait(t, 2);
    }
    await wait(t, 4);
    final job = c.read(filmJobsProvider).single;
    expect(job.trouble, isNull);
    final said = (await t.runAsync(() => rust.filmSaid(path: job.file.path)))!;
    expect((said.wide, said.high, said.sound), (300, 200, true));
    expect(said.seconds, closeTo(3, 0.1));
    expect(c.read(shotsProvider).where((s) => s.isFilm), hasLength(1));
    expect(find.text('Slide show ready'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await wait(t, 4);
  });
}
