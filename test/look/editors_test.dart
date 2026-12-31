import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/kit.dart';
import 'package:yfcm/camera/tools.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/files/pick.dart';
import 'package:yfcm/core/look/editors.dart';
import 'package:yfcm/core/look/extras.dart';
import 'package:yfcm/core/look/frame_editor.dart';
import 'package:yfcm/core/look/pieces.dart';
import 'package:yfcm/core/look/place.dart';
import 'package:yfcm/core/look/stamp_editor.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/widgets/rail.dart';
import 'package:yfcm/shelf/frames_page.dart';

import '../help/app.dart';

/// Holds a part as a page would, and shows its editor.
class _Holds extends StatefulWidget {
  const _Holds(this.build_, {this.first});
  final Widget Function(Part?, ValueChanged<Part?>) build_;
  final Part? first;
  static Part? now;

  @override
  State<_Holds> createState() => _HoldsState();
}

class _HoldsState extends State<_Holds> {
  late Part? _part = _Holds.now = widget.first;
  @override
  Widget build(BuildContext context) => Material(
    child: SingleChildScrollView(child: widget.build_(_part, (p) => setState(() => _part = _Holds.now = p))),
  );
}

Finder named(String label) => find.bySemanticsLabel(label);

/// Pulls its row until it is seen, then taps it.
extension on WidgetTester {
  Future<void> tapOn(String label) async {
    await ensureVisible(named(label));
    await pump(const Duration(milliseconds: 400));
    await tap(named(label));
  }
}

void main() {
  Widget page(
    WidgetTester t,
    Widget w, {
    Map<String, Object?> settings = const {},
    List<dynamic> overrides = const [],
  }) => inApp(w, places: tempPlaces(), settings: settings, overrides: overrides);
  WidgetRef refOf(WidgetTester t) => t.element(find.byType(Consumer).first) as WidgetRef;

  testWidgets('one tap turns glass on, the next one off, and others stay', (t) async {
    asPhone(t);
    await t.pumpWidget(page(t, _Holds((v, f) => GlassEditor(value: v, onChanged: f))));
    await t.tapOn('Glass, Star');
    await t.pumpAndSettle();
    expect(_Holds.now!['star'], isA<Part>());
    await t.tapOn('Rays, 6');
    await t.pumpAndSettle();
    expect((_Holds.now!['star']! as Part)['rays'], 6);
    await t.tapOn('Glass, Sparkle');
    await t.pumpAndSettle();
    expect(_Holds.now!.keys, ['star', 'sparkle']);
    // The star is on but not open: a tap opens it, and only the next one turns it off.
    await t.tapOn('Glass, Star');
    await t.pumpAndSettle();
    expect(_Holds.now!.keys, contains('star'));
    await t.tapOn('Glass, Star');
    await t.pumpAndSettle();
    expect(_Holds.now!.keys, ['sparkle']);
    await t.tapOn('Glass, Sparkle');
    await t.pumpAndSettle();
    await t.tapOn('Glass, Sparkle');
    await t.pumpAndSettle();
    expect(_Holds.now, isNull, reason: 'nothing is on any more');
  });

  testWidgets('a slider writes its number, and mirrors come in whole ones', (t) async {
    asPhone(t);
    await t.pumpWidget(
      page(
        t,
        _Holds(
          (v, f) => GlassEditor(value: v, onChanged: f),
          first: const {
            'mirrors': {'count': 6, 'x': 0.5, 'y': 0.5, 'angle': 0.0},
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.drag(find.widgetWithText(Rail, 'Mirrors'), const Offset(120, 0));
    await t.pumpAndSettle();
    final n = (_Holds.now!['mirrors']! as Part)['count'];
    expect(n, isA<int>());
    expect(n, inInclusiveRange(7, 12));
  });

  testWidgets('words at the edge stay when the date goes', (t) async {
    asPhone(t);
    await t.pumpWidget(page(t, _Holds((v, f) => StampEditor(value: v, onChanged: f))));
    await t.tapOn('Date, Green');
    await t.pumpAndSettle();
    expect(_Holds.now, {'style': 'green'});
    await t.enterText(find.byType(EditableText), 'Sarafa');
    await t.pumpAndSettle();
    await t.tapOn('Date, No date');
    await t.pumpAndSettle();
    expect(_Holds.now!['off'], isTrue);
    expect((_Holds.now!['line']! as Part)['words'], 'Sarafa');
    await t.enterText(find.byType(EditableText), '');
    await t.pumpAndSettle();
    expect(_Holds.now, isNull);
  });

  testWidgets('what was written stays when the paper changes', (t) async {
    const stroke = {
      'ink': '#1c2236',
      'wide': 0.01,
      'points': [0.1, 0.1, 0.2, 0.2],
    };
    final mini = framed(
      const {
        'kind': 'square',
        'paper': '#ffd9e2',
        'strokes': [stroke],
      },
      const {'kind': 'mini'},
    );
    expect(mini, {
      'kind': 'mini',
      'strokes': [stroke],
    });
    expect(framed(mini, null)['kind'], 'none');
    expect(framed(const {'kind': 'mini'}, null), isEmpty);
    expect(sameFrame(mini, const {'kind': 'mini'}), isTrue);
    expect(sameFrame(mini, const {'kind': 'square'}), isFalse);
  });

  testWidgets('a finger moves the prism, and writes on the paper', (t) async {
    asPhone(t);
    Part glass = {
      'prism': {'kind': 'double', 'x': 0.5, 'y': 0.5, 'angle': 0.0, 'much': 0.6},
    };
    Part? frame;
    await t.pumpWidget(
      page(
        t,
        StatefulBuilder(
          builder: (context, set) => Center(
            child: SizedBox(
              width: 300,
              height: 400,
              child: PlaceLayer(
                glass: glass,
                stamp: null,
                frame: frame,
                onChanged: (e, p) => set(() => e == Extra.glass ? glass = p : frame = p),
              ),
            ),
          ),
        ),
      ),
    );
    final layer = find.byType(PlaceLayer);
    final scope = ProviderScope.containerOf(t.element(layer));
    scope.read(targetProvider.notifier).aim('prism');
    await t.pump();
    await t.drag(layer, const Offset(60, -80));
    await t.pumpAndSettle();
    final p = glass['prism']! as Part;
    expect(p.number('x'), closeTo(0.7, 0.02));
    expect(p.number('y'), closeTo(0.3, 0.02));

    scope.read(targetProvider.notifier).aim('ink');
    await t.pump();
    final g = await t.startGesture(t.getCenter(layer));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(10, 4));
    }
    await g.up();
    await t.pumpAndSettle();
    final points = ((frame!['strokes']! as List).single as Part)['points']! as List;
    expect(points.length, greaterThan(6));
    expect(frame!['kind'], 'none');
  });

  testWidgets('a tool in the top bar turns its part off and on again as it was', (t) async {
    final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
    await t.pumpWidget(
      page(
        t,
        Consumer(builder: (_, _, _) => const SizedBox()),
        settings: {'camera': 'ruby'},
        overrides: [camerasProvider.overrideWith((ref) => cameras)],
      ),
    );
    final ref = refOf(t);
    Extras now() => Extras.of(ref.read(settingsProvider));
    final ruby = cameras.firstWhere((c) => c.id == 'ruby');
    ref.listenManual(settingsProvider, (_, _) {});
    await ref.read(camerasProvider.future);
    final stamp = toolOf('stamp')!, frame = toolOf('frame')!;
    // Ruby has a date of its own.
    stamp.next(ref);
    expect(now().on(ruby, Extra.stamp), isNull);
    stamp.next(ref);
    expect(now().says(Extra.stamp), isFalse);
    stamp.put(ref, {'style': 'pink'});
    stamp.next(ref);
    stamp.next(ref);
    expect(now().on(ruby, Extra.stamp), {'style': 'pink'});
    // It has no frame, so the first one is put on.
    frame.next(ref);
    expect(now().on(ruby, Extra.frame), {'kind': 'square'});
    frame.next(ref);
    expect(now().on(ruby, Extra.frame), isNull);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('the frames page puts a frame on and shows what is on', (t) async {
    asPhone(t);
    final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
    await t.pumpWidget(
      page(
        t,
        const Material(child: FramesPage()),
        settings: {'camera': 'snap'},
        overrides: [camerasProvider.overrideWith((ref) => cameras)],
      ),
    );
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
    await t.pump();
    expect(find.text('Like snap square'), findsOneWidget);
    await t.tapOn('Mini');
    await t.pump();
    final scope = ProviderScope.containerOf(t.element(find.byType(FramesPage)));
    final snap = cameras.firstWhere((c) => c.id == 'snap');
    expect(Extras.of(scope.read(settingsProvider)).on(snap, Extra.frame), {'kind': 'mini'});
    await t.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await t.pump(const Duration(milliseconds: 400));
    await t.tapOn('No frame');
    await t.pump();
    expect(Extras.of(scope.read(settingsProvider)).on(snap, Extra.frame), isNull);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('every editor fits a narrow phone with large words', (t) async {
    asPhone(t, size: const Size(320, 568), words: 1.6);
    final all = <Widget>[
      _Holds(
        (v, f) => StampEditor(value: v, onChanged: f),
        first: const {
          'style': 'orange',
          'line': {'words': 'a', 'facts': true},
        },
      ),
      _Holds(
        (v, f) => FlashEditor(value: v, onChanged: f),
        first: const {'kind': 'hard'},
      ),
      for (final e in [...glassEffects.map((e) => (e, true)), ...textureEffects.map((e) => (e, false))])
        _Holds(
          (v, f) => e.$2 ? GlassEditor(value: v, onChanged: f) : TextureEditor(value: v, onChanged: f),
          first: e.$1.on,
        ),
      for (final f in frameChoices)
        _Holds(
          (v, put) => FrameEditor(value: v, onChanged: put, ratio: 1, picture: (_) => const SizedBox()),
          first: f.part,
        ),
    ];
    for (final (i, w) in all.indexed) {
      await t.pumpWidget(KeyedSubtree(key: ValueKey(i), child: page(t, w)));
      await t.pump();
      expect(t.takeException(), isNull, reason: '$i');
      if (find.text('Paper').evaluate().isNotEmpty && w is _Holds && _Holds.now?['kind'] != null) {
        await t.tap(find.text('Paper').first);
        await t.pump(const Duration(milliseconds: 400));
        expect(t.takeException(), isNull, reason: '$i paper');
      }
    }
    await t.pump(const Duration(seconds: 1));
  });

  test('a file is kept once, whatever it was called', () async {
    final places = tempPlaces();
    final a = File('${places.cache.path}/a.PNG')..writeAsBytesSync([1, 2, 3]);
    final b = File('${places.cache.path}/b.png')..writeAsBytesSync([1, 2, 3]);
    final one = await keepFile(places, a, 'frames');
    expect(await keepFile(places, b, 'frames'), one);
    expect(one, startsWith('frames/'));
    expect(File('${places.data.path}/$one').readAsBytesSync(), [1, 2, 3]);
  });

  test('nothing that is offered is a dead word', () {
    for (final e in [...glassEffects, ...textureEffects]) {
      expect(e.specs, isNotEmpty, reason: e.name);
      expect(e.isOn(e.on), isTrue, reason: e.name);
      expect(e.without(e.on), isEmpty, reason: e.name);
    }
    expect(YfBrand.yfcm, isNotNull);
  });
}
