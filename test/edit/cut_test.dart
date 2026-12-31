// Cutting without a page: the document, its history, the film in the roll, and the export.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/cutting.dart' as rust;
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/errors.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/film/cut.dart';
import 'package:yfcm/core/film/jobs.dart';
import 'package:yfcm/core/film/room.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/edit/cut/work.dart';

import '../help/app.dart';
import '../help/film.dart';

void main() {
  setUpAll(Rust.ready);

  Future<(ProviderContainer, String)> home({double seconds = 3, String recipe = ''}) async {
    final places = tempPlaces();
    final id = await filmInRoll(places, seconds: seconds, recipe: recipe);
    final c = ProviderContainer(
      overrides: [placesProvider.overrideWithValue(places), settingsProvider.overrideWith(() => Settings(const {}))],
    );
    addTearDown(c.dispose);
    return (c, id);
  }

  Future<CutWork> open(ProviderContainer c, String id) async {
    c.listen(cutWorkProvider(id), (_, _) {});
    final w = c.read(cutWorkProvider(id).notifier);
    for (var i = 0; i < 300 && w.state == null && w.failed == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return w;
  }

  test('pieces move, go and get shorter, and one always stays', () {
    var c = Cut.whole('a.mov', 10);
    expect(c.isAll, isTrue);
    c = Cut.read(rust.cutSplit(doc: c.write(), t: 4)!);
    expect([for (final e in c.pieces) (e.from, e.to)], [(0, 4), (4, 10)]);
    expect(c.isAll, isFalse);
    c = c.moved(1, 0);
    expect(c.pieces.first.from, 4);
    c = c.twice(0);
    expect(c.pieces.map((e) => e.id).toSet(), hasLength(3));
    c = c.trimmed(0, start: true, by: 2, most: 10);
    expect(c.pieces.first.from, 6);
    c = c.trimmed(0, start: false, by: 100, most: 10);
    expect(c.pieces.first.to, 10);
    c = c.trimmed(0, start: true, by: 100, most: 10);
    expect(c.pieces.first.to - c.pieces.first.from, closeTo(0.12, 1e-9));
    // Backwards the end of the film comes first.
    var back = Cut.whole('a.mov', 10).withPiece(0, (e) => e.put('back', true));
    back = back.trimmed(0, start: true, by: -3, most: 10);
    expect((back.pieces.first.from, back.pieces.first.to), (0, 7));
    expect(c.without(0).without(0).without(0).pieces, hasLength(1));
  });

  test('every step is kept beside the film, and the film stays as it is', () async {
    final (c, id) = await home();
    final w = await open(c, id);
    final shot = w.state!.shot;
    final before = File(shot.originalPath).readAsBytesSync();
    w
      ..touch('Speed', w.state!.now.withPiece(0, (e) => e.put('speed', 1.5)))
      ..touch('Speed', w.state!.now.withPiece(0, (e) => e.put('speed', 2.0)))
      ..step('Split', Cut.read(rust.cutSplit(doc: w.state!.now.write(), t: 1)!));
    expect(w.state!.steps.map((s) => s.what), ['As it was filmed', 'Speed', 'Split']);
    w.undo();
    expect(w.state!.now.pieces.single.speed, 2);
    await w.finish();
    expect(Cut.read(shot.cutFile.readAsStringSync()).pieces.single.speed, 2);
    expect(File(shot.originalPath).readAsBytesSync(), before);
    final now = c.read(shotsProvider).single;
    expect((now.isCut, now.seen, now.rest['seconds']), (true, 1, 1.5));
    expect(File(now.viewPath).existsSync(), isTrue);

    c.invalidate(cutWorkProvider(id));
    final again = await open(c, id);
    expect(again.state!.steps, hasLength(3));
    expect((again.state!.at, again.state!.canRedo), (1, true));
    again.goTo(0);
    await again.finish();
    expect(c.read(shotsProvider).single.isCut, isFalse);
  });

  test('a cut film is made once for sharing, and one that was not touched is handed over as it is', () async {
    final (c, id) = await home();
    final room = c.read(darkroomProvider.notifier);
    Shot shot() => c.read(shotsProvider).single;
    expect((await room.finished(shot())).path, shot().originalPath);
    final w = await open(c, id);
    w.step('Begin', w.state!.now.trimmed(0, start: true, by: 2, most: 3));
    await w.finish();
    final f = await room.finished(shot());
    expect(f.path, isNot(shot().originalPath));
    expect((await rust.filmSaid(path: f.path)).seconds, closeTo(1, 0.05));
    expect((await room.finished(shot())).path, f.path);
    expect(c.read(filmJobsProvider), isEmpty);
  });

  test('a look on a film that was filmed with it is made into the file', () async {
    final (c, id) = await home(recipe: '{"version":4,"camera":"x","p":{"mono":1},"seed":1,"shape":1.0,"mirror":true}');
    final shot = c.read(shotsProvider).single;
    final cut = await firstCut(shot);
    expect((cut.ratio, cut.pieces.single.mirror), (1, true));
    final f = await c.read(filmRoomProvider).finished(shot);
    final said = await rust.filmSaid(path: f.path);
    expect((said.wide, said.high), (120, 120));
    final p = await rust.filmLook(path: f.path, time: 1, longest: 40, exact: true);
    var grey = true;
    for (var i = 0; i < p.rgba.length; i += 4) {
      grey = grey && (p.rgba[i] - p.rgba[i + 2]).abs() < 12;
    }
    expect(grey, isTrue);
    expect(id, shot.id);
  });

  test('films and music are copied beside it, and nonsense is said in words', () async {
    final (c, id) = await home();
    final w = await open(c, id);
    final cache = c.read(placesProvider).cache.path;
    final more = await smallFilm('$cache/more.mov', seconds: 1);
    await w.add(more, what: 'Film added');
    await w.addMusic(more, at: 0.5);
    expect(w.state!.now.pieces.map((e) => e.film), ['original.mov', 'film-2.mov']);
    expect((w.state!.now.music.single.name, w.state!.now.music.single.at), ('more', 0.5));
    await more.delete();
    expect(rust.cutLine(doc: w.state!.now.write()).long, closeTo(4, 0.05));
    final letter = await File('$cache/letter.mp3').writeAsString('dear');
    await w.addMusic(letter, at: 0);
    expect(w.state!.trouble, Trouble.musicStrange);
    await w.add(File('$cache/letter.mp3'), what: 'Film added');
    expect(w.state!.now.pieces, hasLength(2));
  });

  test('a film from elsewhere comes into the roll with a picture', () async {
    final (c, _) = await home();
    final cache = c.read(placesProvider).cache.path;
    final f = await smallFilm('$cache/Holiday.MOV', seconds: 2);
    final shot = await c.read(filmRoomProvider).bring(f);
    expect((shot.isFilm, shot.seen, shot.rest['from']), (true, 1, 'Holiday.MOV'));
    expect(shot.ratio, closeTo(4 / 3, 0.01));
    expect(f.existsSync(), isTrue);
    await File('$cache/no.mp4').writeAsString('nothing');
    await expectLater(
      c.read(filmRoomProvider).bring(File('$cache/no.mp4')),
      throwsA(isA<YfTrouble>().having((e) => e.trouble, 'trouble', Trouble.filmStrange)),
    );
    expect(c.read(shotsProvider), hasLength(2));
  });

  test('an export can be stopped', () async {
    final (c, _) = await home(seconds: 6);
    final jobs = c.read(filmJobsProvider.notifier);
    final shot = c.read(shotsProvider).single;
    final room = c.read(filmRoomProvider);
    final to = File('${c.read(placesProvider).cache.path}/a/film.mov');
    final job = await jobs.start('Film', to, (to) => room.export(shot, to, cutPack(longest: 1920)));
    final wait = jobs.wait(job.id);
    jobs.stop(job.id);
    expect(await wait, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(to.existsSync(), isFalse);
    final gif = File('${to.parent.path}/a.gif');
    final two = await jobs.start('GIF', gif, (to) => room.export(shot, to, cutPack(kind: 'gif', longest: 80)));
    final done = await jobs.wait(two.id);
    expect((done!.ready, done.bytes), (true, gif.lengthSync()));
    expect(jobs.of(two.id), isNotNull);
    jobs.forget(two.id);
    expect(c.read(filmJobsProvider), isEmpty);
  });
}
