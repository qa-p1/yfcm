// Pictures of all layouts, templates and strips for the eye. Does nothing unless YFCM_SHEETS names a folder, and
// YFCM_PHOTOS one with photos (JPEG): see tool/pages.sh.
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yfcm/booth/arrange.dart';
import 'package:yfcm/booth/layouts.dart';
import 'package:yfcm/booth/page_doc.dart';
import 'package:yfcm/booth/templates.dart';
import 'package:yfcm/core/bridge/api/page.dart' as rust;
import 'package:yfcm/core/rust.dart';

void main() {
  final to = Platform.environment['YFCM_SHEETS'], from = Platform.environment['YFCM_PHOTOS'];
  if (to == null || from == null) {
    test('nobody asked for sheets', () {});
    return;
  }
  late final List<Part> photos;
  setUpAll(() async {
    await Rust.ready();
    final all = [...Directory(from).listSync().whereType<File>().map((f) => f.path)]..sort();
    photos = [
      for (final f in all)
        if (await rust.photoSize(path: f) case (final w, final h)?)
          {
            'files': [p.basename(f)],
            'own': w / h,
          },
    ];
  });
  List<Part> some(int n, [int first = 0]) => [for (var i = 0; i < n; i++) photos[(i + first) % photos.length]];

  /// Pages side by side, joined by the engine itself.
  Future<void> sheet(String name, List<PageDoc> pages, {required int across, int wide = 300}) async {
    final files = <String>[];
    var tall = 0.0;
    for (final (i, d) in pages.indexed) {
      final f = '$to/$name-$i.jpg';
      await rust.pageMake(page: d.write(), folder: from, wide: wide, to: f, quality: 92, taken: '2026:12:30 20:00:00');
      files.add(p.basename(f));
      tall = max(tall, d.tall);
    }
    final rows = (pages.length / across).ceil();
    const gap = 0.06;
    final each = 1 / (across + (across + 1) * gap), high = each * tall;
    final all = rows * (high + each * gap) + each * gap;
    final one = PageDoc({
      'ratio': 1 / all,
      'ground': const {'colour': '#5b6068', 'paper': 0},
      'cells': [
        for (final (i, f) in files.indexed)
          {
            'at': [
              each * gap + (i % across) * each * (1 + gap),
              (each * gap + (i ~/ across) * (high + each * gap)) / all,
              each,
              each * pages[i].tall / all,
            ],
            'files': [f],
          },
      ],
    });
    await rust.pageMake(
      page: one.write(),
      folder: to,
      wide: (wide / each).round(),
      to: '$to/$name.jpg',
      quality: 92,
      taken: '2026:12:30 20:00:00',
    );
    for (final f in files) {
      File('$to/$f').deleteSync();
    }
  }

  test('all layouts', () async {
    final all = [
      for (final (i, l) in layouts.indexed)
        arranged(freshPage(PageKind.collage, some(l.count, i), seed: 5, date: '').make('layout', l.id)),
    ];
    for (var i = 0; i < 4; i++) {
      await sheet('layouts-${i + 1}', all.sublist(i * 30, i * 30 + 30), across: 10, wide: 190);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('all templates', () async {
    final all = [
      for (final (i, t) in templates.indexed)
        templated(freshPage(PageKind.story, some(t.cells.length, i), seed: 5, date: ''), t, date: '30 December 2026'),
    ];
    await sheet('templates', all, across: 6, wide: 300);
  });

  test('all strips, and a contact sheet of upright and of lying photos', () async {
    final strips = [
      for (final (i, s) in StripSize.values.indexed)
        arranged(freshPage(PageKind.strip, some(4, i), seed: 5, date: '30 December 2026', made: {'size': s.name})),
    ];
    await sheet('strips', strips, across: 3, wide: 420);
    final lying = photos.where((p) => p.number('own') > 1).toList(),
        upright = photos.where((p) => p.number('own') < 1).toList();
    await sheet(
      'contacts',
      [
        for (final (some, n) in [(lying, 24), (upright, 30), (photos, 7)])
          freshPage(
            PageKind.contact,
            [for (var i = 0; i < n; i++) some[i % some.length]],
            seed: 5,
            date: '30 December 2026',
          ),
      ],
      across: 3,
      wide: 640,
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
