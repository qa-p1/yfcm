// What was done to a photo: steps, taking back, closing and opening again, and settings that go onto others.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/albums.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/edits.dart';
import 'package:yfcm/core/errors.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/recipe.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/edit/sheets.dart';
import 'package:yfcm/edit/work.dart';

import '../help/app.dart';

/// Only notes what should be developed.
class _Room extends Darkroom {
  final asked = <String>[];
  @override
  void develop(String id) => asked.add(id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
  Camera camera(String id) => cameras.firstWhere((c) => c.id == id);
  late Places places;
  late _Room room;

  ProviderContainer open({Map<String, Object?> settings = const {}}) {
    room = _Room();
    final c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(() => Settings(settings)),
        darkroomProvider.overrideWith(() => room),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    places = tempPlaces();
    fillRoll(places, 3);
  });

  Future<Work> work(ProviderContainer c, String id) async {
    c.listen(workProvider(id), (_, _) {});
    final w = c.read(workProvider(id).notifier);
    for (var i = 0; i < 200 && c.read(workProvider(id)) == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return w;
  }

  Recipe lit(Recipe r, double ev) => r.withEdit('light', {'ev': ev});

  test('a drag is one step, and undo and redo go through them', () async {
    final c = open(), id = c.read(shotsProvider).first.id, w = await work(c, id);
    WorkState now() => c.read(workProvider(id))!;
    final first = now().now;
    for (var i = 1; i <= 9; i++) {
      w.touch('Exposure', lit(first, i / 10));
    }
    w.settle();
    w.step('Tint', now().now.withEdit('colour', {'tint': 0.2}));
    expect(now().steps.map((s) => s.what), ['As it was taken', 'Exposure', 'Tint']);
    w.undo();
    expect(now().now.edit, {
      'light': {'ev': 0.9},
    });
    w.undo();
    expect(now().now.edit, isEmpty);
    expect(now().canUndo, isFalse);
    w.redo();
    expect(now().now.edit.keys, ['light']);
    // Another way from here forgets what was taken back.
    w.step('Contrast', now().now.withEdit('light', {'contrast': 0.5}));
    expect(now().steps.last.what, 'Contrast');
    expect(now().canRedo, isFalse);
  });

  test('the history survives closing, and the photo is developed once, at the end', () async {
    final c = open(), shot = c.read(shotsProvider).first, w = await work(c, shot.id);
    w.step('Exposure', lit(c.read(workProvider(shot.id))!.now, 1));
    w.step('Exposure', lit(c.read(workProvider(shot.id))!.now, 2));
    w.undo();
    await w.finish();
    expect(room.asked, [shot.id]);
    await w.finish();
    expect(room.asked.length, 1, reason: 'nothing changed since');

    final again = open();
    final w2 = await work(again, shot.id);
    final s = again.read(workProvider(shot.id))!;
    expect((s.steps.length, s.at, s.canRedo), (3, 1, true));
    w2.redo();
    expect(again.read(workProvider(shot.id))!.now.edit, {
      'light': {'ev': 2},
    });
  });

  test('settings go onto many, and one tap brings all of them back', () async {
    final c = open(), all = c.read(shotsProvider);
    final from = Recipe.of(camera('neon'), seed: 9)
        .withEdit('light', {'ev': 1.0})
        .withEdit('crop', {'wide': 0.5})
        .withRest('stamp', {'style': 'orange', 'date': '2020-01-01T10:00'});
    final copy = c.read(editCopyProvider.notifier);
    copy.take(from, {
      for (final p in from.filled)
        if (!p.own) p,
    });
    final was = await copy.paste(all);
    expect(was.length, 3);
    for (final s in all) {
      final r = await s.recipe();
      expect((r.camera, r.seed), ('neon', 1), reason: 'its own grain stays');
      expect(r.edit, {
        'light': {'ev': 1.0},
      });
      expect((r.rest['stamp'] as Map)['date'], startsWith(s.taken.toIso8601String().substring(0, 10)));
    }
    expect(room.asked.toSet().length, 3);
    await copy.putBack(was);
    expect((await all.first.recipe()).write(), was[all.first]!.write());
  });

  test('a step that finds no room says so, and the next one is kept again', () async {
    final c = open(), id = c.read(shotsProvider).first.id;
    final w = await work(c, id);
    // Something stands where the file should go.
    final wall = Directory('${c.read(shotsProvider).first.folder}/history.json')..createSync();
    File('${wall.path}/x').createSync();
    w.step('Exposure', c.read(workProvider(id))!.now.withEdit('light', {'ev': 1.0}));
    await w.kept;
    expect(c.read(workProvider(id))!.trouble?.trouble, Trouble.saveFailed);
    wall.deleteSync(recursive: true);
    w.step('Exposure', c.read(workProvider(id))!.now.withEdit('light', {'ev': 2.0}));
    await w.kept;
    expect(c.read(workProvider(id))!.trouble, isNull);
    expect(File(wall.path).existsSync(), isTrue);
  });

  test('a sky that was found in one photo is not pasted onto another', () {
    final from = Recipe.of(camera('ruby')).withEdit('local', [
      {'kind': 'sky', 'file': 'shots/a/place-sky.png'},
      {'kind': 'circle', 'x': 0.5},
    ]);
    final to = Recipe.of(camera('neon')).pasted(from, {EditPart.local});
    expect(to.edit['local'], [
      {'kind': 'circle', 'x': 0.5},
    ]);
  });

  test('another camera takes its own paper along and leaves what was chosen', () {
    final taken = DateTime(2026, 5, 4, 12);
    final square = camera('snap'), ruby = camera('ruby');
    var r = Recipe.of(ruby).withRest('glass', {'sparkle': 0.5}).withEdit('light', {'ev': 1.0});
    r = r.withCamera(square, from: ruby, taken: taken);
    expect((r.rest['frame'] as Map)['kind'], isNotNull);
    r = r.withCamera(ruby, from: square, taken: taken);
    expect(r.rest['frame'], isNull);
    expect(r.rest['glass'], {'sparkle': 0.5});
    expect(r.edit['light'], {'ev': 1.0});
  });

  test('a photo becomes a camera without what belongs to one picture', () {
    final r = Recipe.of(camera('ruby'))
        .withEdit('light', {'ev': 1.0})
        .withEdit('crop', {'wide': 0.5})
        .withEdit('heal', [
          {'x': 0.5},
        ])
        .withRest('frame', {
          'kind': 'none',
          'words': [
            {'text': 'a'},
          ],
        });
    final j = cameraOf(r, name: 'mine', from: camera('ruby'));
    expect(j['edit'], {
      'light': {'ev': 1.0},
    });
    expect(j['frame'], isNull);
    expect(jsonDecode(jsonEncode(j)), isNotNull);
  });

  test('an album that was asked to brings its camera back', () async {
    final c = open(settings: {'camera': 'ruby'});
    await c.read(camerasProvider.future);
    c.listen(albumProvider, (_, _) {});
    final a = c.read(albumProvider.notifier);
    a.open('Goa');
    c.read(chosenProvider.notifier).useId('neon');
    a.open('Home');
    expect(c.read(chosenProvider)!.id, 'neon', reason: 'nobody asked for anything');
    a.open('Goa');
    a.remember(true);
    c.read(chosenProvider.notifier).useId('oak');
    a.open(null);
    c.read(chosenProvider.notifier).useId('ruby');
    a.open('Goa');
    expect(c.read(chosenProvider)!.id, 'oak', reason: 'the last one that was used there');
    a.remember(false);
    c.read(chosenProvider.notifier).useId('ruby');
    a.open(null);
    a.open('Goa');
    expect(c.read(chosenProvider)!.id, 'ruby');
  });
}
