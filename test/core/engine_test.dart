// The way from Dart to the engine and back, with the real library. Build it first:
//   cargo build --manifest-path rust/Cargo.toml -p rust_lib_yfcm
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/fake.dart';
import 'package:yfcm/core/bridge/api/live.dart';
import 'package:yfcm/core/bridge/api/photo.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/recipe.dart';
import 'package:yfcm/core/rust.dart';

void main() {
  final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
  final ruby = Recipe.of(cameras.first, seed: 7);
  late Directory folder;

  setUpAll(() async {
    folder = Directory.systemTemp.createTempSync('yfcm');
    await Rust.ready();
  });
  tearDownAll(() => folder.deleteSync(recursive: true));

  test('there are 88 cameras and each has its own id', () {
    expect(cameras.length, 88);
    expect(cameras.map((c) => c.id).toSet().length, 88);
    expect(cameras.firstWhere((c) => c.id == 'half').shape, 0.75);
  });

  test('a recipe comes back the same', () {
    final r = Recipe.read(ruby.copyWith(strength: 0.5).write());
    expect((r.camera, r.seed, r.strength), ('ruby', 7, 0.5));
    expect(r.p, cameras.first.p);
    expect(r.rest['flash'], 'hard');
  });

  test('the fake camera feeds a live picture, takes a photo, and the photo is developed', () async {
    final live = await liveOpen(
      shape: const LiveShape(wide: 90, high: 120, quarters: 0, mirror: false, zoom: 1, seed: 1, fps: 0, film: false),
      recipe: ruby.write(),
    );
    final scenes = [File('test/scenes/day.hdr').readAsBytesSync()];
    await fakeStart(
      live: live,
      scenes: scenes,
      shape: const FakeShape(scene: 0, lens: 1, focus: 1, ev: 0, flash: false),
    );
    for (var i = 0; i < 100 && (liveNumbers(id: live)?.frames ?? 0) < 5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final n = liveNumbers(id: live)!;
    expect(n.frames, greaterThanOrEqualTo(5));
    expect(n.failed, 0);

    final original = '${folder.path}/original.jpg';
    await fakePhoto(path: original, taken: '2026:12:30 20:00:00');
    final whole = File(original).readAsBytesSync();
    final d = Develop(from: original, recipe: ruby.write(), shape: 1, mirror: false, zoom: 1, longest: 400);
    final made = await develop(d: d, to: '${folder.path}/view.jpg', quality: 90);
    expect((made.wide, made.high), (400, 400));
    expect(File('${folder.path}/view.jpg').lengthSync(), greaterThan(10000));
    expect(File(original).readAsBytesSync(), whole, reason: 'the original is never touched');

    final small = await developSmall(
      d: Develop(from: original, recipe: ruby.write(), shape: 0, mirror: false, zoom: 1, longest: 100),
    );
    expect((small.wide, small.high, small.rgba.length), (100, 75, 100 * 75 * 4));

    await fakeStop();
    await liveClose(id: live);
    expect(liveNumbers(id: live), isNull);
  });

  test('a missing original is a plain error', () async {
    final d = Develop(
      from: '${folder.path}/no.jpg',
      recipe: ruby.write(),
      shape: 0,
      mirror: false,
      zoom: 1,
      longest: 0,
    );
    await expectLater(develop(d: d, to: '${folder.path}/x.jpg', quality: 90), throwsA(anything));
  });
}
