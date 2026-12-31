// What a finger moves on the screen is what the engine prints. Build the library first, as for test/core/engine_test.dart.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/booth/page_canvas.dart';
import 'package:yfcm/booth/page_doc.dart';
import 'package:yfcm/core/bridge/api/page.dart' as rust;
import 'package:yfcm/core/look/paper_view.dart' show imageOf;
import 'package:yfcm/core/rust.dart';

/// Two photos with something to see in them, lying and upright.
Future<void> photosIn(Directory folder) async {
  await Rust.ready();
  for (final (name, ratio, a, b) in const [
    ('1.jpg', 1.5, '#c8322c', '#2456c4'),
    ('2.jpg', 0.75, '#f6c445', '#17161a'),
  ]) {
    final page = PageDoc({
      'ratio': ratio,
      'ground': {'colour': a, 'to': b, 'pattern': 'hearts', 'second': '#ffffff', 'paper': 0},
      'words': [
        {
          'text': 'Up',
          'font': 'bold',
          'size': 0.4,
          'at': [0.3, 0.3],
          'ink': '#ffffff',
        },
      ],
    });
    await rust.pageMake(
      page: page.write(),
      folder: folder.path,
      wide: 900,
      to: '${folder.path}/$name',
      quality: 95,
      taken: '2026:12:30 20:00:00',
    );
  }
}

void main() {
  late Directory folder;
  setUpAll(() async {
    folder = Directory.systemTemp.createTempSync('yfcm');
    await photosIn(folder);
  });
  tearDownAll(() => folder.deleteSync(recursive: true));

  testWidgets('the screen shows what the engine prints', (t) async {
    final d = PageDoc({
      'ratio': 0.8,
      'seed': 3,
      'ground': {'colour': '#bfe3d4', 'pattern': 'stripes', 'second': '#f3ead6'},
      'cells': [
        {
          'at': [0.05, 0.04, 0.4, 0.3],
          'files': ['1.jpg'],
          'round': 0.05,
          'zoom': 1.6,
          'shift': [-0.7, 0.4],
        },
        {
          'at': [0.5, 0.04, 0.45, 0.3],
          'files': ['2.jpg'],
          'shape': 'heart',
        },
        {
          'at': [0.05, 0.38, 0.42, 0.28], 'files': ['1.jpg'], 'turn': -8.0, //
          'edge': '#ffffff', 'rim': 0.02, 'foot': 0.05, 'shadow': 0.8, 'tape': true,
        },
        {
          'at': [0.52, 0.38, 0.42, 0.28],
          'files': ['2.jpg'],
          'shape': 'points',
          'points': [0, 0, 1, 0.2, 1, 1, 0, 0.8],
          'round': 0.03,
        },
        {
          'at': [0.05, 0.7, 0.42, 0.26],
          'files': ['2.jpg'],
          'shape': 'arch',
          'turn': 5.0,
        },
        {
          'at': [0.52, 0.7, 0.42, 0.26],
          'files': ['1.jpg'],
          'shape': 'oval',
          'shift': [1, 0],
        },
      ],
      'words': [
        {
          'text': 'Sunday',
          'at': [0.5, 0.36],
          'size': 0.08,
        },
      ],
    });
    const size = Size(480, 600);
    final photos = PagePhotos(folder: folder.path);
    late List<int> screen, engine;
    await t.runAsync(() async {
      final layers = [
        for (final over in [false, true])
          await imageOf(await rust.pagePart(page: d.write(), folder: folder.path, over: over, wide: 480)),
      ];
      photos.want(d, const [], 600);
      for (var i = 0; i < 100 && d.cells.any((c) => photos.of(c) == null); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      final draw = ui.PictureRecorder();
      PagePainter(d, photos, ground: layers[0], over: layers[1]).paint(Canvas(draw), size);
      final image = await draw.endRecording().toImage(480, 600);
      screen = (await image.toByteData())!.buffer.asUint8List();
      if (Platform.environment['YFCM_LOOK'] case final look?) {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$look/canvas-screen.png').writeAsBytesSync(png!.buffer.asUint8List());
      }
      final small = await rust.pageSmall(page: d.write(), folder: folder.path, wide: 480);
      engine = small.rgba;
      if (Platform.environment['YFCM_LOOK'] case final look?) {
        final png = await (await imageOf(small)).toByteData(format: ui.ImageByteFormat.png);
        File('$look/canvas-engine.png').writeAsBytesSync(png!.buffer.asUint8List());
      }
    });
    expect(screen.length, engine.length);
    var off = 0, far = 0;
    for (var i = 0; i < screen.length; i++) {
      final d = (screen[i] - engine[i]).abs();
      off += d;
      if (d > 60) far++;
    }
    expect(off / screen.length, lessThan(3));
    // Only at the edges of the small hearts, which the two make smaller in their own ways.
    expect(far / screen.length, lessThan(0.012));
    photos.dispose();
  });
}
