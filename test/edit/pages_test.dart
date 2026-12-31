// The pages of the editor and of own cameras: every tool on small screens with large words, names for screen readers, and
// what the buttons do.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/bridge/api/live.dart' show setHome;
import 'package:yfcm/core/files/import.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/edit/edit_page.dart';
import 'package:yfcm/roll/grid_page.dart';
import 'package:yfcm/roll/roll_page.dart';
import 'package:yfcm/steal/builder_page.dart';
import 'package:yfcm/steal/steal_page.dart';
import 'package:yfcm/steal/yours_page.dart';

import '../help/app.dart';

void main() {
  setUpAll(Rust.ready);

  /// A roll with one real photo.
  Future<(Places, String)> roll(WidgetTester t) async {
    final places = tempPlaces();
    fillRoll(places, 1, from: DateTime(2024, 5, 4));
    final folder = Directory('${places.shots.path}/2024/5').listSync().single as Directory;
    File('assets/samples/canal.jpg').copySync('${folder.path}/original.jpg');
    await t.runAsync(() => setHome(path: places.data.path));
    return (places, folder.path.split('/').last);
  }

  Future<void> wait(WidgetTester t, [int times = 12]) async {
    for (var i = 0; i < times; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  for (final (size, words) in [
    (const Size(320, 568), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('every tool fits at ${size.width.round()} with words of $words', (t) async {
      asPhone(t, size: size, words: words);
      final (places, id) = await roll(t);
      await t.pumpWidget(inApp(EditPage(id: id), places: places));
      await wait(t, 20);
      for (final tool in EditTool.values) {
        if (tool == EditTool.lamp) {
          expect(find.bySemanticsLabel('Lamp'), findsNothing, reason: 'there is no depth');
          continue;
        }
        final chip = find.bySemanticsLabel(tool.label).first;
        await t.ensureVisible(chip);
        await t.tap(chip);
        await wait(t, 4);
        expect(t.takeException(), isNull, reason: tool.label);
        expect(t.getSize(chip).height, greaterThanOrEqualTo(44));
      }
      await t.pumpWidget(const SizedBox());
      await wait(t, 4);
    });

    testWidgets('own cameras, stealing and building fit at ${size.width.round()} with words of $words', (t) async {
      asPhone(t, size: size, words: words);
      final (places, _) = await roll(t);
      Directory('${places.data.path}/cameras').createSync();
      File('${places.data.path}/cameras/own-a.json').writeAsStringSync(
        jsonEncode({
          'name': 'A camera with quite a long name',
          'note': 'Its look comes from 3 photos.',
          'p': {'grain': 20, 'mono': 1},
        }),
      );
      for (final page in [
        const Scaffold(body: YoursPage()),
        const StealPage(),
        StealPage(photos: ['assets/samples/coffee.jpg', 'assets/samples/night.jpg']),
      ]) {
        await t.pumpWidget(inApp(page, places: places));
        await wait(t, 16);
        expect(t.takeException(), isNull, reason: '$page');
        await t.pumpWidget(const SizedBox());
        await wait(t, 3);
      }
      await t.pumpWidget(inApp(const BuilderPage(own: 'own-a'), places: places));
      await wait(t);
      for (final g in const [
        'Light', 'Colour', 'Hues', 'Tones', 'Lens', 'Glow', 'Film', 'Sensor', 'Tape', 'Glass', 'Texture', 'Date', //
        'Frame', 'Flash', 'Body',
      ]) {
        final chip = find.bySemanticsLabel(g).first;
        await t.ensureVisible(chip);
        await t.tap(chip);
        await wait(t, 4);
        expect(t.takeException(), isNull, reason: g);
      }
      await t.pumpWidget(const SizedBox());
      await wait(t, 4);
    });
  }

  testWidgets('a slider changes the photo, keys take it back, and closing writes it down', (t) async {
    asPhone(t);
    final (places, id) = await roll(t);
    await t.pumpWidget(inApp(EditPage(id: id), places: places));
    await wait(t, 20);
    await t.drag(find.bySemanticsLabel('Exposure'), const Offset(60, 0));
    await wait(t);
    await t.pump(const Duration(milliseconds: 700));
    final folder = '${places.shots.path}/2024/5/$id';
    Map<String, Object?> recipe() => jsonDecode(File('$folder/recipe.json').readAsStringSync()) as Map<String, Object?>;
    await wait(t);
    expect(((recipe()['edit'] as Map)['light'] as Map)['ev'], greaterThan(0));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await wait(t);
    expect(recipe()['edit'], isNull);
    expect(jsonDecode(File('$folder/history.json').readAsStringSync()), containsPair('at', 0));
    await t.pumpWidget(const SizedBox());
    await wait(t, 4);
  });

  testWidgets('photos from outside stand in the roll, and the files stay as they were', (t) async {
    asPhone(t);
    final places = tempPlaces();
    fillRoll(places, 0);
    await t.runAsync(() => setHome(path: places.data.path));
    final from = [File('assets/samples/canal.jpg').absolute, File('assets/samples/meadow.jpg').absolute];
    final bad = File('${places.cache.path}/bad.jpg')..writeAsStringSync('no photo');
    // As the picker of a phone hands it over: a copy that is ours.
    final copy = File('${places.cache.path}/in/1/coffee.jpg')..createSync(recursive: true);
    copy.writeAsBytesSync(File('assets/samples/coffee.jpg').readAsBytesSync());
    final was = from.first.readAsBytesSync();
    await t.pumpWidget(
      inApp(
        const GridPage(),
        places: places,
        overrides: [
          pickPhotosProvider.overrideWithValue((_, {most = 0, films = false}) async => [...from, copy, bad]),
        ],
        others: {'/roll/:id': (s) => RollPage(start: s.pathParameters['id']!)},
      ),
    );
    await wait(t, 4);
    await t.tap(find.bySemanticsLabel('Bring photos in').first);
    await wait(t, 4);
    await t.tap(find.text('Files'));
    final said = find.text('3 photos are in your roll. 1 could not be opened.');
    for (var i = 0; i < 60 && said.evaluate().isEmpty; i++) {
      await wait(t, 3);
    }
    expect(said, findsOneWidget);
    // The sheet that says how far it is goes by itself.
    await wait(t, 10);
    expect(find.text('Bringing photos in'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^Photo(,| with)')), findsNWidgets(3));
    expect(copy.existsSync(), isFalse);
    expect(from.first.readAsBytesSync(), was);
    final kept = places.shots.listSync(recursive: true).whereType<File>().where((f) => f.path.contains('original'));
    expect(kept.length, 3);
    await t.pump(const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
    await wait(t, 20);
  });
}
