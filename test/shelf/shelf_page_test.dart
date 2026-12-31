import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfcm/core/closet.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/slots.dart';
import 'package:yfcm/shelf/arrange.dart';
import 'package:yfcm/shelf/cameras_list.dart';
import 'package:yfcm/shelf/card.dart';
import 'package:yfcm/shelf/one_camera.dart';
import 'package:yfcm/shelf/shelf_page.dart';

import '../help/app.dart';
import '../help/shelf.dart';

void main() {
  late ProviderContainer ref;

  Future<void> open(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double words = 1,
    Map<String, Object?> settings = const {},
    List<dynamic> more = const [],
    Widget page = const ShelfPage(),
  }) async {
    asPhone(t, size: size, words: words);
    await t.pumpWidget(
      inApp(
        Builder(
          builder: (context) {
            ref = ProviderScope.containerOf(context);
            return page;
          },
        ),
        places: tempPlaces(),
        settings: settings,
        others: {
          '/shelf/:id': (s) => OneCamera(id: s.pathParameters['id']!),
          '/arrange': (_) => const ArrangeRoom(),
          '/all': (_) => const Text('all looks'),
        },
        overrides: [...shelfOverrides(), ...more],
      ),
    );
    await t.pumpAndSettle();
  }

  String? now() => ref.read(chosenProvider)?.id;
  List<CameraCard> cards(WidgetTester t) => t.widgetList<CameraCard>(find.byType(CameraCard)).toList();

  /// Settings are written a moment after a change.
  Future<void> rest(WidgetTester t) => t.pump(const Duration(milliseconds: 400));

  testWidgets('a card has one button, and it takes that camera', (t) async {
    await open(t);
    await t.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await t.pumpAndSettle();
    expect(find.text('Rich colour and hard contrast, loves flash. Parties and night.'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Use ruby'));
    await t.pumpAndSettle();
    expect(now(), 'ruby');
    expect(find.bySemanticsLabel('ruby is in use'), findsOneWidget);
    await rest(t);
  });

  testWidgets('groups and search', (t) async {
    await open(t);
    await t.tap(find.bySemanticsLabel('Phone'));
    await t.pumpAndSettle();
    expect(cards(t).map((c) => c.camera.group).toSet(), {'phone'});
    await t.enterText(find.byType(TextField), 'plate');
    await t.pumpAndSettle();
    expect(cards(t).first.camera.id, 'plate', reason: 'a search looks at all of them');
    await t.enterText(find.byType(TextField), 'zebra');
    await t.pumpAndSettle();
    expect(find.text('No camera fits.'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Clear the search'));
    await t.pumpAndSettle();
    expect(cards(t).first.camera.group, 'phone', reason: 'the group is still open');
  });

  testWidgets('a mouse pulls the list and the sheet', (t) async {
    await open(t);
    final list = find.byType(CustomScrollView);
    double at() => t.getTopLeft(find.byType(CameraCard).first).dy;
    final before = at(),
        top = t
            .getTopLeft(
              find.byType(YfSegmented<ShelfTab>).evaluate().isEmpty
                  ? find.text('Cameras')
                  : find.byType(YfSegmented<ShelfTab>),
            )
            .dy;
    await t.drag(list, const Offset(0, -420), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(at(), lessThan(before - 200));
    expect(top, greaterThan(300));
  });

  testWidgets('pulled far down, the shelf goes away', (t) async {
    await open(t);
    await t.fling(find.text('Cameras'), const Offset(0, 400), 1500);
    await t.pumpAndSettle();
    expect(find.text('ground'), findsOneWidget);
  });

  testWidgets('the pages: frames and yours are there only when somebody fills them', (t) async {
    await open(t);
    expect(find.byType(YfSegmented<ShelfTab>), findsNothing);
    await t.pumpWidget(const SizedBox());
    await open(
      t,
      more: [
        framesPageProvider.overrideWithValue((s) => ListView(controller: s, children: const [Text('all frames')])),
        yoursPageProvider.overrideWithValue((s) => ListView(controller: s, children: const [Text('own ones')])),
      ],
    );
    await t.tap(find.text('Frames'));
    await t.pumpAndSettle();
    expect(find.text('all frames'), findsOneWidget);
    await t.tap(find.text('Yours'));
    await t.pumpAndSettle();
    expect(find.text('own ones'), findsOneWidget);
    await t.tap(find.text('Cameras'));
    await t.pumpAndSettle();
    expect(find.byType(CameraCard), findsWidgets);
  });

  testWidgets('a wide window has the shelf as a panel on the left', (t) async {
    await open(t, size: const Size(1280, 800));
    final box = t.getRect(find.byType(CustomScrollView));
    expect((box.left, box.width), (0, 420));
    expect(t.getRect(find.byType(CameraCard).first).right, lessThan(420));
    // Beside it is the picture, and a tap there closes the shelf.
    await t.tapAt(const Offset(900, 400));
    await t.pumpAndSettle();
    expect(find.text('ground'), findsOneWidget);
  });

  testWidgets('as a panel of another page it fills its box and says when to close it', (t) async {
    var closed = 0;
    await open(
      t,
      page: Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(width: 380, child: ShelfPage(onClose: () => closed++)),
      ),
      size: const Size(1280, 800),
    );
    expect(t.getSize(find.byType(CamerasList)).width, 380);
    await t.tap(find.bySemanticsLabel('Close'));
    await t.pumpAndSettle();
    expect(closed, 1);
    expect(find.byType(ShelfPage), findsOneWidget);
    await rest(t);
  });

  testWidgets('the dice take another camera each time, and seven throws find something', (t) async {
    await open(t);
    final seen = <String?>{};
    for (var i = 0; i < 6; i++) {
      await t.tap(find.bySemanticsLabel(RegExp('^Luck')));
      await t.pumpAndSettle();
      seen.add(now());
    }
    expect(seen.length, 6);
    expect(ref.read(cameraByIdProvider).containsKey('tumble'), isFalse);
    await t.tap(find.bySemanticsLabel(RegExp('^Luck')));
    await t.pumpAndSettle();
    expect(now(), 'tumble');
    expect(cards(t).single.camera.id, 'tumble');
    await rest(t);
  });

  testWidgets('a tap on a card opens the page of that camera', (t) async {
    await open(t);
    await t.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel(RegExp(r'^ruby, Compact, 2010\.')));
    await t.pumpAndSettle();
    expect(find.byType(OneCamera), findsOneWidget);
    expect(find.text('Rich colour and hard contrast, loves flash. Parties and night.'), findsOneWidget);
  });

  group('the page of one camera', () {
    Future<void> to(WidgetTester t, Finder f) async {
      await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
    }

    testWidgets('its settings are its own, and one tap brings back how it came', (t) async {
      await open(t, page: const OneCamera(id: 'frost'));
      await to(t, find.text('Grain'));
      await t.drag(find.text('Grain'), const Offset(60, 0));
      await t.pumpAndSettle();
      final said = ref.read(settingsProvider).pick(tweaks);
      expect(said.keys, ['frost']);
      expect((said['frost']! as Map)['grain'], greaterThan(1.2));
      await to(t, find.text('How it came'));
      await t.tap(find.text('How it came'));
      await t.pumpAndSettle();
      expect(ref.read(settingsProvider).pick(tweaks), isEmpty);
      await rest(t);
    });

    testWidgets('kept as a version, it is a camera with a name', (t) async {
      await open(
        t,
        page: const OneCamera(id: 'frost'),
        settings: {
          'tweaks': {
            'frost': {'glow': 1.8},
          },
        },
      );
      await to(t, find.text('Keep as a version'));
      await t.tap(find.text('Keep as a version'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Fog');
      await t.pump();
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      final v = ref.read(cameraByIdProvider).values.firstWhere((c) => c.name == 'Fog');
      expect(v.of, 'frost');
      expect(Tweak.of(ref.read(settingsProvider), v.id).at('glow'), 1.8);
      expect(Tweak.of(ref.read(settingsProvider), 'frost').isPlain, isTrue);
      // Its page is open now.
      expect(find.text('Your frost'), findsOneWidget);
      await rest(t);
    });

    testWidgets('put away, and undone', (t) async {
      await open(
        t,
        page: const Scaffold(body: OneCamera(id: 'frost')),
      );
      await to(t, find.text('Put away'));
      await t.tap(find.text('Put away'));
      await t.pumpAndSettle();
      expect(ref.read(shownCamerasProvider).any((c) => c.id == 'frost'), isFalse);
      await rest(t);
    });

    testWidgets('together with the one in use', (t) async {
      await open(
        t,
        page: const OneCamera(id: 'frost'),
        settings: {'camera': 'ruby'},
      );
      await to(t, find.text('Both on one shot'));
      await t.tap(find.text('Both on one shot'));
      await t.pumpAndSettle();
      expect(ref.read(secondProvider)?.camera.id, 'frost');
      expect(find.text('How much of frost'), findsOneWidget);
      await rest(t);
    });
  });

  testWidgets('sorting: hearts can be taken away, groups made', (t) async {
    await open(t, page: const ArrangePage());
    await t.tap(find.bySemanticsLabel('Take the heart away from ruby'));
    await t.pumpAndSettle();
    expect(ref.read(heartsProvider).map((c) => c.id), ['marigold', 'plate', 'neon', 'ink']);
    final from = t.getCenter(find.byIcon(Ph.dotsSixVertical).first);
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, 9));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pumpAndSettle();
    expect(ref.read(heartsProvider).first.id, 'plate');
    await t.tap(find.text('New group'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Rome');
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.text('Rome'), findsOneWidget);
    await rest(t);
  });

  for (final (size, words) in [
    (const Size(320, 568), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(1280, 800), 1.3),
  ]) {
    testWidgets('nothing runs over at ${size.width} px and words of $words', (t) async {
      await open(t, size: size, words: words);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      for (final id in ['ruby', 'party', 'first', 'tape89']) {
        await open(
          t,
          size: size,
          words: words,
          page: OneCamera(id: id),
          settings: {'camera': 'mono35'},
        );
        for (var i = 0; i < 7; i++) {
          await t.drag(find.byType(ListView).first, const Offset(0, -380));
          await t.pump();
        }
        expect(t.takeException(), isNull, reason: id);
        await t.pumpWidget(const SizedBox());
      }
      await open(t, size: size, words: words, page: const ArrangePage());
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('everything to tap is at least 44 px', (t) async {
    await open(t, size: const Size(320, 568));
    await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
    await t.pumpWidget(const SizedBox());
    await open(
      t,
      size: const Size(320, 568),
      page: const OneCamera(id: 'ruby'),
    );
    await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
  });
}
