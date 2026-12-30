// What the editors write is what the engine reads: every effect and frame, all the way to the pixels.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/fake.dart';
import 'package:yfcm/core/bridge/api/frame.dart';
import 'package:yfcm/core/bridge/api/live.dart';
import 'package:yfcm/core/bridge/api/photo.dart';
import 'package:yfcm/core/look/editors.dart';
import 'package:yfcm/core/look/extras.dart';
import 'package:yfcm/core/look/frame_editor.dart';
import 'package:yfcm/core/look/pieces.dart';
import 'package:yfcm/core/rust.dart';

void main() {
  late Directory home;
  late String original;
  final now = DateTime(2026, 12, 30, 20, 14);

  String recipe(Part more) =>
      jsonEncode({'version': 2, 'camera': 'plain', 'seed': 7, 'p': <String, Object?>{}, ...more});
  Future<Small> make(Part more, {int longest = 260}) => developSmall(
    d: Develop(from: original, recipe: recipe(more), shape: 1, mirror: false, zoom: 1, longest: longest),
  );
  bool same(Uint8List a, Uint8List b) {
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 6) return false;
    }
    return a.length == b.length;
  }

  setUpAll(() async {
    home = Directory.systemTemp.createTempSync('yfcm');
    Rust.home = home.path;
    await Rust.ready();
    final live = await liveOpen(
      shape: const LiveShape(wide: 60, high: 80, quarters: 0, mirror: false, zoom: 1, seed: 1, fps: 0, film: false),
      recipe: recipe(const {}),
    );
    await fakeStart(
      live: live,
      // Lamps in the dark: something for each kind of glass.
      scenes: [File('test/scenes/night.hdr').readAsBytesSync()],
      shape: const FakeShape(scene: 0, lens: 0.5, focus: 1, ev: 0, flash: false),
    );
    original = '${home.path}/original.jpg';
    await fakePhoto(path: original, taken: '2026:12:30 20:14:00');
    await fakeStop();
    await liveClose(id: live);
  });
  tearDownAll(() => home.deleteSync(recursive: true));

  test('every effect of the editors changes the picture', () async {
    final plain = (await make(const {})).rgba;
    for (final (part, effects) in [('glass', glassEffects), ('texture', textureEffects)]) {
      for (final e in effects) {
        final on = await make({part: e.on});
        expect(same(on.rgba, plain), isFalse, reason: '${e.name} does nothing');
        // Each choice is a word that the engine knows. One that it does not know would switch off the whole part.
        for (final s in e.specs.whereType<Pick>()) {
          for (final v in s.values.keys) {
            final small = await make({part: s.write(e.on, v)});
            expect(same(small.rgba, plain), isFalse, reason: '${e.name}, ${s.label}: ${s.values[v]}');
          }
        }
      }
    }
    for (final kind in ['hard', 'soft', 'screen', 'lamp']) {
      final p = await make({
        'flash': {'kind': kind, 'colour': 'red', 'second': 'violet', 'much': 1.0},
      });
      expect(same(p.rgba, plain), isFalse, reason: kind);
    }
  });

  test('every frame that is offered is drawn', () async {
    for (final f in frameChoices) {
      final part = Extras.framed(f.part, taken: now, camera: 'marigold');
      final shape = await frameShape(recipe: recipe({'frame': part}), ratio: 1);
      expect(shape, isNotNull, reason: f.name);
      final paper = await framePaper(recipe: recipe({'frame': part}), ratio: 1, wide: 200);
      expect(paper!.wide, 200);
      final photo = await make({'frame': part}, longest: 300);
      expect((photo.wide / photo.high - shape!.ratio).abs(), lessThan(0.03), reason: f.name);
    }
  });

  test('the date is written in each of its ways, and words come with the data of the photo', () async {
    final plain = (await make(const {}, longest: 300)).rgba;
    for (final written in ['year', 'day', 'month', 'long', 'word', 'time']) {
      final s = Extras.dated({'style': 'orange', 'written': written}, taken: now, camera: 'ruby');
      expect(same((await make({'stamp': s}, longest: 300)).rgba, plain), isFalse, reason: written);
    }
    final facts = Extras.dated(
      {
        'off': true,
        'line': {'camera': true, 'facts': true, 'side': 'left'},
      },
      taken: now,
      camera: 'ruby',
    );
    expect(facts.containsKey('date'), isFalse);
    expect(same((await make({'stamp': facts}, longest: 300)).rgba, plain), isFalse);
  });

  test('a file of the person is found inside of the home', () async {
    // White, with a clear square in the middle.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAB4AAAAeCAYAAAA7MK6iAAAAP0lEQVR42u3WsQkAMAwDQX/I/isrK5g0xvCqBVcIjEmSGsipoQgLC++Hb7cI0Ol1L6EbCwsLfwd/LmFh4XXwA5NzDDV0Vl5fAAAAAElFTkSuQmCC',
    );
    Directory('${home.path}/frames').createSync();
    File('${home.path}/frames/a.png').writeAsBytesSync(png);
    final part = {'kind': 'own', 'file': 'frames/a.png'};
    final shape = await frameShape(recipe: recipe({'frame': part}), ratio: 1);
    expect(shape!.ratio, closeTo(1, 1e-6));
    expect(shape.holes.single.wide, lessThan(0.5));
    // One that is gone does not keep the photo from being made.
    final gone = await make({
      'frame': {'kind': 'own', 'file': 'frames/gone.png'},
    });
    expect(gone.wide, 260);
  });

  test('all stickers have a name and a picture', () async {
    final names = stickerNames();
    expect(names.length, greaterThanOrEqualTo(24));
    for (final n in names) {
      expect((await sticker(name: n, side: 40))!.rgba.any((v) => v > 0), isTrue, reason: n);
    }
    expect(await sticker(name: 'nothing', side: 40), isNull);
  });
}
