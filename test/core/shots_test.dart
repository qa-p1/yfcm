// Shots on the disk: nothing is lost when the index is gone, when the app dies, or when the disk is full.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/fake.dart';
import 'package:yfcm/core/bridge/api/photo.dart' as rust;
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/errors.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/recipe.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';

void main() {
  final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
  final ruby = Recipe.of(cameras.first, seed: 7).copyWith(rest: {'flash': 'hard', 'shape': 0.75});
  late Directory home;
  late File photo;

  setUpAll(() async {
    await Rust.ready();
    home = Directory.systemTemp.createTempSync('yfcm');
    photo = File('${home.path}/photo.jpg');
    // Any picture will do, so the engine makes one from a scene.
    await fakeStart(
      live: 0,
      scenes: [File('test/scenes/day.hdr').readAsBytesSync()],
      shape: const FakeShape(scene: 0, lens: 1, focus: 1, ev: 0, flash: false),
    );
    await fakePhoto(path: photo.path, taken: '2026:12:30 20:15:00');
    await fakeStop();
  });
  tearDownAll(() => home.deleteSync(recursive: true));

  var n = 0;
  ProviderContainer open(String at, {HandOver? handOver}) {
    final c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(
          Places(
            data: Directory('$at/data')..createSync(recursive: true),
            cache: Directory('$at/cache')..createSync(recursive: true),
            pictures: Directory('$at/pictures'),
          ),
        ),
        if (handOver != null) handOverProvider.overrideWithValue(handOver),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<Shot> take(ProviderContainer c, {DateTime? at}) async {
    final shots = c.read(shotsProvider.notifier);
    final t = at ?? DateTime(2026, 12, 30, 20, 15);
    final folder = shots.folder(at: t);
    await shots.noteDown(folder, ruby);
    await photo.copy('${folder.path}/original.jpg');
    final shot = Shot(
      id: folder.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
      folder: folder.path,
      taken: t,
      original: 'original.jpg',
      camera: 'ruby',
    );
    await shots.add(shot);
    return shot;
  }

  String fresh() => '${home.path}/${n++}';

  test('a shot is developed, its original stays, and the finished photo lands in the pictures', () async {
    final at = fresh();
    final c = open(at);
    final shot = await take(c);
    final before = File(shot.originalPath).readAsBytesSync();
    c.read(darkroomProvider.notifier).develop(shot.id);
    await c.read(darkroomProvider.notifier).idle();
    final now = c.read(shotsProvider).single;
    expect((now.seen, now.saved), (1, true));
    expect(File(now.viewPath).existsSync(), isTrue);
    expect(File(shot.originalPath).readAsBytesSync(), before);
    final out = Directory('$at/pictures').listSync().cast<File>();
    expect(out.single.path, endsWith('.jpg'));
    // The whole size, unlike the small one for the screen.
    final full = await rust.developSmall(
      d: rust.Develop(from: out.single.path, recipe: ruby.write(), shape: 0, mirror: false, zoom: 1, longest: 0),
    );
    expect(full.wide * full.high, greaterThan(300000));
    expect(Directory('$at/cache/out').listSync(), isEmpty);
  });

  test('twenty presses in one moment are twenty shots', () async {
    final c = open(fresh());
    await Future.wait([for (var i = 0; i < 20; i++) take(c)]);
    expect(c.read(shotsProvider).map((s) => s.folder).toSet().length, 20);
    for (final s in c.read(shotsProvider)) {
      expect(File(s.originalPath).lengthSync(), photo.lengthSync());
    }
  });

  test('without the index everything comes back from the folders', () async {
    final at = fresh();
    final a = open(at);
    final one = await take(a);
    await take(a, at: DateTime(2025, 3, 2));
    await a.read(shotsProvider.notifier).change(one.id, (s) => s.copyWith(heart: true, albums: ['trip']));
    await a.read(shotsProvider.notifier).save();
    a.dispose();
    File('$at/data/index.json').deleteSync();
    final b = open(at);
    b.read(shotsProvider);
    await b.read(shotsProvider.notifier).ready;
    final back = b.read(shotsProvider);
    expect(back.map((s) => s.taken.year), [2026, 2025]);
    expect((back.first.heart, back.first.albums.single), (true, 'trip'));
  });

  test('when the app dies right after the press the shot is found and developed', () async {
    final at = fresh();
    final a = open(at);
    final shots = a.read(shotsProvider.notifier);
    final folder = shots.folder();
    await shots.noteDown(folder, ruby);
    await photo.copy('${folder.path}/original.jpg');
    // Here it died. Another press died before its photo came.
    await shots.noteDown(shots.folder(), ruby);
    a.dispose();
    final b = open(at);
    await b.read(darkroomProvider.notifier).resume();
    await b.read(darkroomProvider.notifier).idle();
    final s = b.read(shotsProvider).single;
    expect((s.camera, s.seen, s.saved), ('ruby', 1, true));
  });

  test('a broken index is not a reason to lose anything', () async {
    final at = fresh();
    final a = open(at);
    await take(a);
    await a.read(shotsProvider.notifier).save();
    a.dispose();
    File('$at/data/index.json').writeAsStringSync('{"2026/1');
    final b = open(at);
    b.read(shotsProvider);
    await b.read(shotsProvider.notifier).ready;
    expect(b.read(shotsProvider).length, 1);
  });

  test('when the photos are refused the shot stays in the roll and is tried again after the next start', () async {
    final at = fresh();
    final a = open(at, handOver: (_, _) async => throw YfTrouble(Trouble.photosRefused));
    final shot = await take(a);
    a.read(darkroomProvider.notifier).develop(shot.id);
    await a.read(darkroomProvider.notifier).idle();
    expect(a.read(darkroomProvider).trouble, Trouble.photosRefused);
    expect(a.read(shotsProvider).single.saved, isFalse);
    a.dispose();
    final got = <String>[];
    final b = open(at, handOver: (_, name) async => got.add(name));
    await b.read(darkroomProvider.notifier).resume();
    await b.read(darkroomProvider.notifier).idle();
    expect(got.single, startsWith('yfcm-20261230-201500'));
  });

  test('developing again with another camera makes a new picture and hands it over again', () async {
    final names = <String>[];
    final c = open(fresh(), handOver: (_, name) async => names.add(name));
    final shot = await take(c);
    c.read(darkroomProvider.notifier).develop(shot.id);
    await c.read(darkroomProvider.notifier).idle();
    final frost = Recipe.of(cameras[1], seed: 7);
    await c.read(shotsProvider.notifier).cook(c.read(shotsProvider).single, frost);
    c.read(darkroomProvider.notifier).develop(shot.id);
    await c.read(darkroomProvider.notifier).idle();
    final now = c.read(shotsProvider).single;
    expect((now.camera, now.seen, names.length), ('frost', 2, 2));
  });

  test('the bin keeps a shot for 30 days and not longer', () async {
    final c = open(fresh(), handOver: (_, _) async {});
    final old = await take(c);
    final young = await take(c, at: DateTime(2025, 2, 2));
    final shots = c.read(shotsProvider.notifier);
    await shots.change(old.id, (s) => s.copyWith(gone: () => DateTime.now().subtract(const Duration(days: 31))));
    await shots.change(young.id, (s) => s.copyWith(gone: () => DateTime.now().subtract(const Duration(days: 29))));
    await c.read(darkroomProvider.notifier).resume();
    expect(c.read(shotsProvider).single.id, young.id);
    expect(Directory(old.folder).existsSync(), isFalse);
  });

  test('settings are written whole, and what this version does not know is kept', () async {
    final at = fresh();
    final c = open(at);
    final file = File('$at/data/settings.json')..writeAsStringSync('{"later":[1,2],"quality":80}');
    final first = await Settings.read(c.read(placesProvider));
    final d = ProviderContainer(
      parent: null,
      overrides: [
        placesProvider.overrideWithValue(c.read(placesProvider)),
        settingsProvider.overrideWith(() => Settings(first)),
      ],
    );
    addTearDown(d.dispose);
    expect(d.read(settingsProvider).pick(quality), 80);
    d.read(settingsProvider.notifier).set(saveFinished, false);
    await d.read(settingsProvider.notifier).save();
    expect(jsonDecode(file.readAsStringSync()), {
      'later': [1, 2],
      'quality': 80,
      'saveFinished': false,
    });
  });
}
