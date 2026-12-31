import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/booth/editor_tools.dart';
import 'package:yfcm/booth/page_canvas.dart';
import 'package:yfcm/booth/page_doc.dart';
import 'package:yfcm/booth/page_editor.dart';
import 'package:yfcm/booth/pages.dart';
import 'package:yfcm/booth/print_page.dart';
import 'package:yfcm/booth/printing.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/shots.dart';

import '../help/app.dart';

/// The page is kept without the engine.
class _Pages implements Pages {
  final kept = <PageDoc>[];
  @override
  Future<Shot> keep(PageDoc d, {Shot? into, Directory? folder, DateTime? at}) async {
    kept.add(d);
    return Shot(id: 'new', folder: '/', taken: DateTime(2026), original: 'page.jpg', camera: 'collage');
  }
}

void main() {
  late _Pages pages;
  late Places places;

  List<String> names() => [
    for (final d in Directory('${places.shots.path}/2024').listSync(recursive: true).whereType<Directory>())
      if (File('${d.path}/original.jpg').existsSync()) d.path.split('/').last,
  ];

  Future<void> open(
    WidgetTester t,
    PageKind kind, {
    int photos = 4,
    Size size = const Size(390, 844),
    double words = 1,
  }) async {
    asPhone(t, size: size, words: words);
    places = tempPlaces();
    pages = _Pages();
    fillRoll(places, 6, from: DateTime(2024, 5, 9));
    await t.pumpWidget(
      inApp(
        PageEditor(kind: kind, ids: names().take(photos).toList()),
        places: places,
        overrides: [pagesProvider.overrideWithValue(pages)],
        others: {'/roll/:id': (s) => Text('roll ${s.pathParameters['id']}')},
      ),
    );
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 400));
  }

  PageDoc doc(WidgetTester t) => t.widget<PageCanvas>(find.byType(PageCanvas)).doc;
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump(const Duration(milliseconds: 300));
    // Some words are wider than a small screen, so not in their middle.
    await t.tapAt(t.getTopLeft(f) + const Offset(20, 20));
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('another layout keeps the photos, one step back brings the old one, and it is kept', (t) async {
    await open(t, PageKind.collage);
    expect((doc(t).made['layout'], doc(t).filled), ('4-1', 4));
    await tap(t, find.bySemanticsLabel('Layout 3, for 4'));
    expect((doc(t).made['layout'], doc(t).filled), ('4-3', 4));
    await tap(t, find.bySemanticsLabel('Photos, 2'));
    await tap(t, find.bySemanticsLabel('Layout 1, for 2'));
    expect((doc(t).filled, doc(t).aside.length), (2, 2));
    expect(find.textContaining('2 photos wait'), findsOneWidget);
    await tap(t, find.bySemanticsLabel('One step back'));
    expect(doc(t).filled, 4);
    await tap(t, find.bySemanticsLabel('Keep the page'));
    await t.pumpAndSettle();
    expect(pages.kept.single.made['layout'], '4-3');
    expect(find.text('roll new'), findsOneWidget);
  });

  testWidgets('a photo is chosen with a tap, pulled in its window, and swapped with another', (t) async {
    await open(t, PageKind.collage);
    final before = doc(t).cells.map((c) => c['shot']).toList();
    await t.tap(find.bySemanticsLabel('Photo 1 of 4'), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Closer'), findsOneWidget);
    // Closer, so that there is room to pull.
    await t.sendKeyEvent(LogicalKeyboardKey.equal);
    await t.sendKeyEvent(LogicalKeyboardKey.equal);
    await t.pump();
    expect(doc(t).cells.first.number('zoom'), closeTo(1.1, 0.01));
    await t.drag(find.bySemanticsLabel('Photo 1 of 4'), const Offset(40, 0), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 400));
    expect(pairOf(doc(t).cells.first, 'shift').$1, lessThan(-0.2));
    await tap(t, find.bySemanticsLabel('Swap with another'));
    await t.tap(find.bySemanticsLabel('Photo 4 of 4'), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 400));
    expect(doc(t).cells.map((c) => c['shot']), [before[3], before[1], before[2], before[0]]);
  });

  testWidgets('a held photo is carried to another window', (t) async {
    await open(t, PageKind.collage);
    final before = doc(t).cells.map((c) => c['shot']).toList();
    final hand = await t.startGesture(t.getCenter(find.bySemanticsLabel('Photo 1 of 4')));
    await t.pump(const Duration(milliseconds: 700));
    await hand.moveTo(t.getCenter(find.bySemanticsLabel('Photo 2 of 4')));
    await t.pump();
    await hand.up();
    await t.pump(const Duration(milliseconds: 400));
    expect(doc(t).cells.map((c) => c['shot']).take(2), [before[1], before[0]]);
  });

  testWidgets('free photos go where a finger puts them', (t) async {
    await open(t, PageKind.collage);
    await tap(t, find.bySemanticsLabel('Free'));
    expect(doc(t).free, isTrue);
    final from = placeOf(doc(t).cells.first);
    await t.drag(find.bySemanticsLabel('Photo 1 of 4'), const Offset(60, 40), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 400));
    final to = placeOf(doc(t).cells.first);
    expect(to.left - from.left, greaterThan(0.1));
    expect(to.top - from.top, greaterThan(0.05));
  });

  testWidgets('a red pencil marks a photo of a contact sheet and takes the mark away', (t) async {
    await open(t, PageKind.contact, photos: 6);
    await tap(t, find.bySemanticsLabel('Tool, Pencil'));
    await tap(t, find.bySemanticsLabel('Pencil, Ring'));
    await t.tap(find.bySemanticsLabel('Photo 2 of 6'), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 400));
    expect((doc(t).strokes.single['mark'], doc(t).strokes.single['photo']), ('ring', 1));
    await t.tap(find.bySemanticsLabel('Photo 2 of 6'), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 400));
    expect(doc(t).strokes, isEmpty);
  });

  testWidgets('words are typed, chosen on the page and taken off', (t) async {
    await open(t, PageKind.story, photos: 1);
    await tap(t, find.bySemanticsLabel('Tool, Words'));
    final had = doc(t).words.length;
    await t.enterText(find.byType(TextField), 'Goa');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump(const Duration(milliseconds: 400));
    expect(doc(t).words.last['text'], 'Goa');
    await tap(t, find.bySemanticsLabel('Letters, Large'));
    expect(doc(t).words.last['font'], 'bold');
    await tap(t, find.bySemanticsLabel('Take them off'));
    expect(doc(t).words, hasLength(had));
  });

  testWidgets('leaving asks once when something was changed', (t) async {
    await open(t, PageKind.collage);
    await tap(t, find.bySemanticsLabel('Layout 2, for 4'));
    await tap(t, find.bySemanticsLabel('Close'));
    await t.pumpAndSettle();
    expect(find.text('Keep this page?'), findsOneWidget);
    await t.tap(find.text('Throw it away'));
    await t.pumpAndSettle();
    expect(find.text('ground'), findsOneWidget);
    expect(pages.kept, isEmpty);
  });

  for (final kind in PageKind.values) {
    testWidgets('every tool of a ${kind.name} fits a small screen with large words', (t) async {
      await open(t, kind, size: const Size(320, 568), words: 1.6);
      for (final tool in PageTool.of(kind)) {
        final name = tool == PageTool.pen && kind == PageKind.contact ? 'Pencil' : tool.word;
        await tap(t, find.bySemanticsLabel('Tool, $name'));
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull, reason: name);
      }
    });
  }

  testWidgets('paper: copies, cuts, and the size a printer is told', (t) async {
    asPhone(t, size: const Size(320, 568), words: 1.6);
    places = tempPlaces();
    fillRoll(places, 2, from: DateTime(2024, 5, 9));
    await t.pumpWidget(inApp(PrintPage(ids: names()), places: places));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('2 papers'), findsOneWidget);
    await tap(t, find.bySemanticsLabel('Size, ${PrintSize.passport.word}'));
    expect(find.textContaining('1 paper,'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tap(t, find.bySemanticsLabel('One more'));
    }
    expect(find.textContaining('2 papers'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
