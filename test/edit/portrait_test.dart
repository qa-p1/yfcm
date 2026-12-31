import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/live.dart' show setHome;
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/edit/edit_page.dart';
import 'package:yfcm/edit/tools/portrait_tool.dart';

import '../help/app.dart';

/// Portraits of photos from a camera that knew nothing of depth.
void main() {
  setUpAll(Rust.ready);

  late Places places;
  late Directory folder;
  setUp(() async {
    places = tempPlaces();
    setHome(path: places.data.path);
    folder = Directory('${places.shots.path}/2026/12/one')..createSync(recursive: true);
    File('assets/samples/coffee.jpg').copySync('${folder.path}/original.jpg');
    File('${folder.path}/view.jpg').writeAsBytesSync(tinyJpeg);
    File('${folder.path}/recipe.json').writeAsStringSync('{"version":1,"camera":"none","p":{},"strength":0,"seed":1}');
    final said = {
      'taken': '2026-12-30T12:00:00.000',
      'original': 'original.jpg',
      'camera': 'none',
      'ratio': 1.33,
      'seen': 1,
      'saved': true,
    };
    File('${folder.path}/shot.json').writeAsStringSync(jsonEncode(said));
    places.file('index.json').writeAsStringSync(jsonEncode({'2026/12/one': said}));
  });

  Map<String, Object?>? depth() =>
      (jsonDecode(File('${folder.path}/recipe.json').readAsStringSync()) as Map<String, Object?>)['depth']
          as Map<String, Object?>?;

  Future<void> see(WidgetTester t, [Finder? until]) async {
    for (var i = 0; i < 300; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 20));
      if (until == null ? i > 40 : until.evaluate().isNotEmpty) break;
    }
  }

  testWidgets('a tap makes somebody sharp, paint corrects it, and it can be taken away', (t) async {
    asPhone(t);
    await t.pumpWidget(inApp(const EditPage(id: 'one'), places: places));
    await see(t, find.text('Portrait'));
    await t.ensureVisible(find.text('Portrait'));
    await t.tap(find.text('Portrait'));
    await see(t, find.text('Tap who should be sharp.'));
    await see(t);
    await t.tapAt(t.getCenter(find.byType(PortraitLayer)));
    await see(t, find.text('Size of the oval'));
    expect(find.text('Size of the oval'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await see(t);
    for (var i = 0; i < 6 && depth() == null; i++) {
      await see(t);
    }
    expect(depth()?['f'], 2.0, reason: File('${folder.path}/recipe.json').readAsStringSync());
    expect(File('${folder.path}/depth.png').existsSync(), isTrue);
    await t.tap(find.bySemanticsLabel('Near'));
    await see(t, find.text('Width of the brush'));
    await t.dragFrom(t.getCenter(find.byType(PortraitLayer)), const Offset(60, 20));
    await see(t, find.text('Take the paint away'));
    await t.pump(const Duration(seconds: 1));
    await see(t);
    expect(((depth()!['marks']! as Map)['lines']! as List).single, containsPair('away', false));
    expect(depth()!['file'], isNot(endsWith('/depth.png')));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await see(t);
    expect(t.takeException(), isNull);
  });
}
