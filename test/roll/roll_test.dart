import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/kit.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/give.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/core/slots.dart';
import 'package:yfcm/roll/grid_page.dart';
import 'package:yfcm/roll/make_sheet.dart';
import 'package:yfcm/roll/roll_page.dart';

import '../help/app.dart';
import 'share_test.dart' show Wishes, sendTwo;

void main() {
  Future<Places> open(WidgetTester t, Widget page, {int shots = 3, Size? size, double words = 1}) async {
    asPhone(t, size: size ?? const Size(390, 844), words: words);
    final places = tempPlaces();
    fillRoll(places, shots, from: DateTime(2024, 5, 4));
    await t.pumpWidget(
      inApp(
        page,
        places: places,
        others: {'/roll/:id': (s) => RollPage(start: s.pathParameters['id']!)},
      ),
    );
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    return places;
  }

  testWidgets('all photos stand under their days, and a tap opens one', (t) async {
    await open(t, const GridPage());
    expect(find.text('3 May 2024'), findsOneWidget);
    await t.tap(find.bySemanticsLabel(RegExp('^Photo with ruby, 3 May')));
    await t.pumpAndSettle();
    expect(find.byType(RollPage), findsOneWidget);
    expect(find.text('3 May 2024'), findsOneWidget);
  });

  testWidgets('deleting puts a photo into the bin, and undo brings it back', (t) async {
    await open(t, const GridPage());
    await t.longPress(find.bySemanticsLabel(RegExp('^Photo with ruby, 3 May')));
    await t.pumpAndSettle();
    expect(find.text('1 chosen'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Delete'));
    await onDisk(t, until: find.text('Undo'));
    expect(find.text('3 May 2024'), findsNothing);
    await t.tap(find.text('Undo'));
    await onDisk(t, until: find.text('3 May 2024'));
    expect(find.text('3 May 2024'), findsOneWidget);
  });

  testWidgets('one photo gets a heart, and the buttons stay on a small screen with large words', (t) async {
    await open(t, const RollPage(start: '202652-12001-000'), size: const Size(320, 568), words: 1.6);
    final heart = find.bySemanticsLabel('Heart');
    expect(t.getSize(heart).height, greaterThanOrEqualTo(44));
    await t.tap(heart);
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Take the heart away'), findsOneWidget);
  });

  testWidgets('photos that still wait are not shown, and the page says how many there are', (t) async {
    final places = tempPlaces();
    fillRoll(places, 3);
    final index = places.file('index.json');
    final all = jsonDecode(index.readAsStringSync()) as Map<String, Object?>;
    (all.values.first! as Map<String, Object?>)['waits'] = {'until': '2099-01-01T09:00:00.000', 'of': 0};
    index.writeAsStringSync(jsonEncode(all));
    await t.pumpWidget(inApp(const GridPage(), places: places, others: {'/waiting': (_) => const Text('they wait')}));
    await onDisk(t);
    await t.tap(find.text('One photo waits'));
    await t.pumpAndSettle();
    expect(find.text('they wait'), findsOneWidget);
  });

  testWidgets('without photos the page says so', (t) async {
    await open(t, const GridPage(), shots: 0);
    expect(find.text('No photos yet'), findsOneWidget);
  });

  testWidgets('share offers what can be made of these photos, and nothing else', (t) async {
    asPhone(t, size: const Size(320, 568), words: 1.6);
    final places = tempPlaces();
    fillRoll(places, 2);
    var sent = 0, made = 0;
    await t.pumpWidget(
      inApp(
        Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => openMake(context, ref, ref.read(shotsProvider), title: 'Share'),
            child: const Text('go'),
          ),
        ),
        places: places,
        overrides: [
          photoGiverProvider.overrideWith((ref) => Wishes(ref)),
          sharerProvider.overrideWithValue((_) async => sent++),
          shotToolsProvider.overrideWithValue([
            ShotTool(
              name: 'Collage',
              says: 'Many in one',
              icon: Ph.layout,
              can: (s) => s.length > 1,
              run: (_, _, _) async => made++,
            ),
            ShotTool(
              name: 'Alone',
              says: 'Only one',
              icon: Ph.layout,
              can: (s) => s.length == 1,
              run: (_, _, _) async {},
            ),
          ]),
        ],
      ),
    );
    await onDisk(t);
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Alone'), findsNothing);
    await t.ensureVisible(find.text('Collage'));
    await t.tap(find.text('Collage'));
    await t.pumpAndSettle();
    expect((sent, made), (0, 1));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text(sendTwo));
    await t.tap(find.text(sendTwo));
    await onDisk(t);
    expect((sent, made), (1, 1));
  });
}
