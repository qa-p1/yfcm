// A page in the roll, from its photos to the picture and back. Build the library first.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yfcm/booth/arrange.dart';
import 'package:yfcm/booth/page_doc.dart';
import 'package:yfcm/booth/pages.dart';
import 'package:yfcm/booth/templates.dart';
import 'package:yfcm/core/bridge/api/cutting.dart' as cut;
import 'package:yfcm/core/bridge/api/page.dart' as rust;
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/film/room.dart';
import 'package:yfcm/core/moving.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';

import '../help/app.dart';
import '../help/film.dart';

void main() {
  late Places places;
  late ProviderContainer app;
  final handed = <String>[];

  ProviderContainer start() => ProviderContainer(
    overrides: [
      placesProvider.overrideWithValue(places),
      settingsProvider.overrideWith(Settings.new),
      handOverProvider.overrideWithValue((f, name) async => handed.add(name)),
    ],
  );
  setUp(() {
    places = tempPlaces();
    fillRoll(places, 5);
    handed.clear();
    app = start();
    addTearDown(() => app.dispose());
  });

  Future<List<Shot>> roll() async {
    await app.read(shotsProvider.notifier).ready;
    return app.read(shotsProvider);
  }

  PageDoc collage(List<Shot> shots) =>
      freshPage(PageKind.collage, [for (final s in shots) photoFrom(s)], seed: 4, date: 'today').make('wide', 300);

  test('a page is made of copies, is a shot of the roll, and goes to the photos', () async {
    final shots = await roll();
    final page = await app.read(pagesProvider).keep(collage(shots.take(2).toList()));
    await app.read(darkroomProvider.notifier).idle();
    final now = app.read(shotsProvider).firstWhere((s) => s.id == page.id);
    expect((now.isPage, now.moves, now.saved, now.seen, now.camera), (true, false, true, 2, 'collage'));
    expect(now.ratio, closeTo(0.8, 0.01));
    expect(handed, ['yfcm-${page.id}.jpg']);
    final names = Directory(page.folder).listSync().map((f) => p.basename(f.path)).toSet();
    expect(names, containsAll(['page.json', 'page.jpg', 'photo-1.jpg', 'photo-1-view.jpg', 'photo-2.jpg', 'view.jpg']));
    // The photos can go away, the page stays.
    await app.read(shotsProvider.notifier).remove(shots.take(2));
    final doc = await Pages.open(now);
    expect(doc.cells.map((c) => (c['files']! as List).first), ['photo-1.jpg', 'photo-2.jpg']);
    expect((doc.cells.first['recipe']! as Map)['camera'], 'ruby');
  });

  test('a page is changed in its place, and photos that left it are not kept', () async {
    final shots = await roll();
    final page = await app.read(pagesProvider).keep(collage(shots.take(2).toList()));
    await app.read(darkroomProvider.notifier).idle();
    var doc = await Pages.open(page);
    doc = withPhotos(doc.cell(0, windowOf), [photoFrom(shots[3]), photoFrom(shots[4])]);
    expect(doc.cells, hasLength(3));
    final before = app.read(shotsProvider).length;
    await app.read(pagesProvider).keep(doc, into: app.read(shotsProvider).firstWhere((s) => s.id == page.id));
    await app.read(darkroomProvider.notifier).idle();
    expect(app.read(shotsProvider), hasLength(before));
    final now = app.read(shotsProvider).firstWhere((s) => s.id == page.id);
    expect((now.seen, now.saved), (3, true));
    expect(File(p.join(page.folder, 'photo-1.jpg')).existsSync(), isFalse);
    expect(File(p.join(page.folder, 'photo-2.jpg')).existsSync(), isTrue);
    expect(File(now.originalPath).existsSync(), isTrue);
  });

  test('a page that is changed while its picture is made does not keep the old picture', () async {
    final shots = await roll();
    final keep = app.read(pagesProvider);
    final page = await keep.keep(collage(shots.take(2).toList()));
    for (final (i, ratio) in const [2.0, 0.5, 1.5].indexed) {
      await Future<void>.delayed(Duration(milliseconds: 15 * i));
      final doc = (await Pages.open(page)).with_('ratio', ratio);
      await keep.keep(doc, into: app.read(shotsProvider).firstWhere((s) => s.id == page.id));
    }
    await app.read(darkroomProvider.notifier).idle();
    final now = app.read(shotsProvider).firstWhere((s) => s.id == page.id);
    final (wide, high) = (await rust.photoSize(path: now.originalPath))!;
    expect(wide / high, closeTo(1.5, 0.02));
    expect(now.ratio, closeTo(1.5, 0.02));
  });

  test('a page whose app died before its picture was made is found and made', () async {
    final shots = await roll();
    final page = await app.read(pagesProvider).keep(collage(shots.take(2).toList()));
    await app.read(darkroomProvider.notifier).idle();
    app.dispose();
    for (final n in ['shot.json', 'page.jpg', 'view.jpg']) {
      File(p.join(page.folder, n)).deleteSync();
    }
    // The index was not written yet either.
    final index = places.file('index.json');
    final j = jsonDecode(index.readAsStringSync()) as Map<String, Object?>..removeWhere((k, _) => k.endsWith(page.id));
    index.writeAsStringSync(jsonEncode(j));
    app = start();
    final found = (await roll()).firstWhere((s) => s.id == page.id);
    expect(found.isPage, isTrue);
    await app.read(darkroomProvider.notifier).resume();
    await app.read(darkroomProvider.notifier).idle();
    expect(File(p.join(page.folder, 'view.jpg')).existsSync(), isTrue);
  });

  test('a page with pictures one after the other becomes a GIF', () async {
    final shots = await roll();
    final keep = app.read(pagesProvider);
    final page = await keep.keep(collage(shots.take(2).toList()));
    await app.read(darkroomProvider.notifier).idle();
    final doc = (await Pages.open(page)).cell(
      0,
      (c) => {
        ...c,
        'files': [c['files'] as List, c['files'] as List].expand((x) => x).toList(),
      },
    );
    await keep.keep(doc, into: app.read(shotsProvider).firstWhere((s) => s.id == page.id));
    await app.read(darkroomProvider.notifier).idle();
    final now = app.read(shotsProvider).firstWhere((s) => s.id == page.id);
    expect(now.moves, isTrue);
    expect(handed.last, 'yfcm-${page.id}.gif');
    expect(File(now.movingPath).readAsBytesSync().take(3), 'GIF'.codeUnits);
  });

  test('a film plays on a page, and the page is shared as a film with its sound', () async {
    // The film is the only shot of its day.
    final id = await filmInRoll(places, seconds: 1);
    app.dispose();
    app = start();
    await app.read(shotsProvider.notifier).again();
    final shots = await roll();
    final film = shots.firstWhere((s) => s.id == id);
    await app.read(filmRoomProvider).view(id);
    final still = shots.firstWhere((s) => !s.isFilm);
    final page = await app.read(pagesProvider).keep(collage([film, still]));
    await app.read(darkroomProvider.notifier).idle();
    final now = app.read(shotsProvider).firstWhere((s) => s.id == page.id);
    expect((now.plays, now.moves, now.saved), (true, true, true));
    final names = Directory(page.folder).listSync().map((f) => p.basename(f.path)).toSet();
    expect(names, containsAll(['photo-1.jpg', 'photo-1-film.mov', 'view.gif']));
    expect(handed, ['yfcm-${page.id}.mov']);
    final out = await app.read(darkroomProvider.notifier).finished(now);
    final said = await cut.filmSaid(path: out.path);
    expect((said.sound, said.high), (true, 1920));
    expect(said.seconds, closeTo(1, 0.1));
    // On paper it is a picture.
    final sheet = await app
        .read(pagesProvider)
        .keep(freshPage(PageKind.contact, [photoFrom(film), photoFrom(still)], seed: 4, date: 'today'));
    expect(app.read(shotsProvider).firstWhere((s) => s.id == sheet.id).plays, isFalse);
  });
}
