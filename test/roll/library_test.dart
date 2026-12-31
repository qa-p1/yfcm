import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/library.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/grid_page.dart';

import '../help/app.dart';
import 'collections_test.dart' show ways;

/// A phone with as many photos as one likes.
class TestLibrary extends PhotoLibrary {
  TestLibrary(this.n, {this.may = LibraryAccess.all});
  final int n;
  LibraryAccess may;
  int asked = 0, chosen = 0, opened = 0;
  final told = StreamController<void>.broadcast();

  @override
  Future<LibraryAccess> access({bool ask = false}) async =>
      ask && may == LibraryAccess.ask ? may = LibraryAccess.some : may;
  @override
  Stream<void> get changes => told.stream;
  @override
  Future<List<LibraryItem>> list() async => [
    for (var i = 0; i < n; i++)
      LibraryItem('p$i', DateTime(2026, 5, 4, 12).subtract(Duration(hours: i * 3)), film: i % 9 == 8),
  ];
  @override
  Future<ui.Codec?> small(LibraryItem item, int px, ImageDecoderCallback decode) async {
    asked++;
    return decode(await ui.ImmutableBuffer.fromUint8List(tinyJpeg));
  }

  @override
  Future<File?> file(LibraryItem item) async {
    opened++;
    return File('assets/samples/coffee.jpg');
  }

  @override
  Future<void> more() async => chosen++;
}

void main() {
  test('the time of a photo is read from its name and its head', () {
    expect(timeInName('IMG_20260504_120301.jpg'), DateTime(2026, 5, 4, 12, 3, 1));
    expect(timeInName('PXL_20260504_120301123.MP.jpg'), DateTime(2026, 5, 4, 12, 3, 1));
    expect(timeInName('2026-05-04 12.03.01.png'), DateTime(2026, 5, 4, 12, 3, 1));
    expect(timeInName('DSC_9120260504999.jpg'), isNull);
    expect(timeInName('holiday.jpg'), isNull);
    expect(timeInHead(Uint8List.fromList('..Exif..2024:02:29 08:15:00.x'.codeUnits)), DateTime(2024, 2, 29, 8, 15));
    expect(timeInHead(Uint8List(100)), isNull);
  });

  test('a folder is read with all folders in it, and new files are seen', () async {
    final home = tempPlaces().data;
    File file(String name) => File('${home.path}/$name')..createSync(recursive: true);
    file('a/IMG_20260504_120000.jpg').writeAsBytesSync(tinyJpeg);
    file('b/c/old.jpg').writeAsBytesSync([0xFF, 0xD8, ...'2019:01:02 03:04:05'.codeUnits]);
    file('b/film_20250101.mp4').writeAsBytesSync([1]);
    file('.hidden/x.jpg').writeAsBytesSync(tinyJpeg);
    file('notes.txt').writeAsStringSync('no');
    final l = FolderLibrary(home.path);
    addTearDown(l.close);
    expect(await l.access(), LibraryAccess.all);
    final told = expectLater(l.changes, emits(null));
    final first = await l.list();
    expect(first.length, 3);
    // The head of the old one is read a moment later.
    await told;
    final all = await l.list();
    expect([for (final x in all) x.id.split('/').last], ['IMG_20260504_120000.jpg', 'film_20250101.mp4', 'old.jpg']);
    expect((all.last.taken, all[1].film), (DateTime(2019, 1, 2, 3, 4, 5), true));
    expect(await FolderLibrary('/nowhere/at/all').access(), LibraryAccess.refused);
    expect(await FolderLibrary('').access(), LibraryAccess.ask);
  });

  test('only an edit copies a photo, and the second edit opens the same one', () async {
    final places = tempPlaces();
    final l = TestLibrary(3);
    final c = ProviderContainer(
      overrides: [placesProvider.overrideWithValue(places), photoLibraryProvider.overrideWithValue(l)],
    );
    addTearDown(c.dispose);
    await c.read(shotsProvider.notifier).ready;
    c.listen(libraryProvider, (_, _) {});
    while (!c.read(libraryProvider).ready) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final items = c.read(libraryProvider).items;
    expect((items.length, l.opened, c.read(shotsProvider).length), (3, 0, 0));
    final keeper = c.read(libraryProvider.notifier);
    final s = await keeper.bring(items.first);
    expect(File(s.originalPath).readAsBytesSync(), File('assets/samples/coffee.jpg').readAsBytesSync());
    expect(File('assets/samples/coffee.jpg').existsSync(), isTrue);
    expect((await keeper.bring(items.first)).id, s.id);
    expect((l.opened, c.read(shotsProvider).length), (1, 1));
  });

  for (final (size, words) in [
    (const Size(320, 568), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('thirty thousand photos of the phone at $size', (t) async {
      asPhone(t, size: size, words: words);
      final places = tempPlaces();
      final l = TestLibrary(30000, may: LibraryAccess.ask);
      await t.pumpWidget(
        inApp(
          const GridPage(),
          places: places,
          others: {...ways, '/edit/:id': (s) => Text('edit ${s.pathParameters['id']!.isNotEmpty}')},
          overrides: [photoLibraryProvider.overrideWithValue(l)],
        ),
      );
      await onDisk(t);
      await t.tap(find.text('Folder'));
      await t.pumpAndSettle();
      // On a computer the page asks for a folder, and this one is there already.
      unawaited(ProviderScope.containerOf(t.element(find.byType(GridPage))).read(libraryProvider.notifier).ask());
      await onDisk(t);
      expect(find.text('4 May'), findsOneWidget);
      expect(l.asked, lessThan(400), reason: 'only what is seen is asked for');
      await t.tap(find.text('Choose more'));
      await t.pumpAndSettle();
      expect(l.chosen, 1);
      // To the very end and back.
      final view = t.state<ScrollableState>(find.byType(Scrollable).last).position;
      view.jumpTo(view.maxScrollExtent);
      await t.pumpAndSettle();
      expect(find.textContaining('2016'), findsWidgets);
      expect(l.asked, lessThan(900));
      view.jumpTo(0);
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel(RegExp('^Photo, 4 May')).first);
      await onDisk(t);
      await t.tap(find.bySemanticsLabel('Edit'));
      await onDisk(t, until: find.text('edit true'));
      expect(l.opened, 1);
      expect(t.takeException(), isNull);
    });
  }
}
