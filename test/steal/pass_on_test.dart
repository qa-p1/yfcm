// A camera goes from one phone to another through a code before the lens, and photos go out as every kind of file.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/fake.dart';
import 'package:yfcm/core/bridge/api/live.dart';
import 'package:yfcm/core/bridge/api/own.dart';
import 'package:yfcm/core/bridge/api/photo.dart' as photo;
import 'package:yfcm/core/edits.dart';
import 'package:yfcm/core/export.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/own_cameras.dart';
import 'package:yfcm/core/recipe.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/steal/receive.dart';
import 'package:yfcm/steal/theft.dart';

import '../help/app.dart';

/// A scene with a code on a sheet of paper, as the file that the fake camera plays.
Uint8List _scene(Code code) {
  const wide = 800, high = 600, k = 5;
  final left = (wide - code.side * k) ~/ 2, top = (high - code.side * k) ~/ 2;
  final out = BytesBuilder()..add(ascii.encode('#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y $high +X $wide\n'));
  // 0.02 for ink and 0.6 for paper, each as three numbers and a power of two.
  const ink = [164, 164, 164, 123], paper = [154, 154, 154, 128];
  for (var y = 0; y < high; y++) {
    out.add(const [2, 2, wide >> 8, wide & 255]);
    for (var channel = 0; channel < 4; channel++) {
      for (var x = 0; x < wide; x++) {
        // Pieces of 100 bytes that stand there as they are.
        if (x % 100 == 0) out.addByte(100);
        final (i, j) = ((x - left) ~/ k, (y - top) ~/ k);
        final on = x >= left && y >= top && i < code.side && j < code.side && code.dark[j * code.side + i] != 0;
        out.addByte((on ? ink : paper)[channel]);
      }
    }
  }
  return out.takeBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Rust.ready);

  ProviderContainer open(Places places) {
    final c = ProviderContainer(overrides: [placesProvider.overrideWithValue(places)]);
    addTearDown(c.dispose);
    return c;
  }

  test('a stolen look goes through a code before the lens', () async {
    final c = open(tempPlaces());
    c.listen(thiefProvider, (_, _) {});
    await c.read(thiefProvider.notifier).add([File('assets/samples/meadow.jpg')]);
    final o = Own('own-1', c.read(thiefProvider).camera(name: 'Meadow'));
    final code = (await ownCode(json: o.write()))!;
    expect(code.side, lessThan(110), reason: 'finer ones are hard to read');

    final live = await liveOpen(
      shape: const LiveShape(wide: 90, high: 120, quarters: 0, mirror: false, zoom: 1, seed: 1, fps: 0, film: false),
      recipe: const Recipe(camera: 'none', p: {}, seed: 1).write(),
    );
    await fakeStart(
      live: live,
      scenes: [_scene(code)],
      shape: const FakeShape(scene: 0, lens: 0.5, focus: 1, ev: 0, flash: false),
    );
    String? text;
    for (var i = 0; i < 60 && text == null; i++) {
      liveSeekCode(id: live);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      text = liveCode(id: live);
    }
    await fakeStop();
    await liveClose(id: live);
    expect(text, startsWith('yfcm:look/'));
    final got = await c.read(receiverProvider).fromText('Look at this: $text');
    expect(got!.camera.name, 'Meadow');
    expect(got.camera.more['look'], isNotNull);
    expect(await c.read(receiverProvider).fromText('nothing here'), isNull);
    expect(await c.read(receiverProvider).fromPhoto(File('assets/samples/canal.jpg')), isNull);
  });

  test('a photo goes out in every size and kind, with and without its data', () async {
    final places = tempPlaces();
    fillRoll(places, 1);
    final c = open(places);
    final shot = c.read(shotsProvider).single;
    // An original with data in it.
    await fakeStart(
      live: 0,
      scenes: [File('test/scenes/day.hdr').readAsBytesSync()],
      shape: const FakeShape(scene: 0, lens: 1, focus: 1, ev: 0, flash: false),
    );
    await fakePhoto(path: shot.originalPath, taken: '2026:12:30 20:15:00');
    await fakeStop();
    final e = c.read(exporterProvider);
    final r = (await shot.recipe()).withEdit('light', {'ev': 0.5});

    Future<(Uint8List, Map<String, Object?>)> make(ExportWish w) async {
      final f = await e.make(shot, r, w, before: await shot.recipe());
      final said = await photo.facts(path: f.path);
      return (f.readAsBytesSync(), said == null ? const <String, Object?>{} : jsonDecode(said) as Map<String, Object?>);
    }

    final (jpeg, data) = await make(const ExportWish(longest: 400));
    expect(jpeg.take(2), [0xFF, 0xD8]);
    expect(data['taken'], '2026:12:30 20:15:00');
    final (bare, none) = await make(const ExportWish(longest: 400, data: false));
    expect(none['taken'], isNull);
    expect(bare.length, lessThan(jpeg.length));
    final (low, _) = await make(const ExportWish(longest: 400, quality: 40));
    expect(low.length, lessThan(jpeg.length * 0.6));
    final (png, _) = await make(const ExportWish(kind: ExportKind.png, longest: 300));
    expect(png.skip(1).take(3), ascii.encode('PNG'));
    int size(Uint8List b, int at) => ByteData.sublistView(b).getUint32(at);
    expect(max(size(png, 16), size(png, 20)), 300);
    final (wide, _) = await make(const ExportWish(kind: ExportKind.png, longest: 300, wideColours: true));
    expect(latin1.decode(wide.sublist(0, 200)), contains('iCCP'));
    final (tiff, _) = await make(const ExportWish(kind: ExportKind.tiff, longest: 300));
    expect(tiff.length, greaterThan(300 * 200 * 6));

    final (square, _) = await make(const ExportWish(kind: ExportKind.png, longest: 300, shape: 1, rim: 0.05));
    expect(size(square, 16), size(square, 20));
    expect(size(square, 16), greaterThan(300));
    final (pair, _) = await make(const ExportWish(kind: ExportKind.png, longest: 300, pair: Pair.beside));
    expect(size(pair, 16), greaterThan(size(png, 16) * 1.9));
  });
}
