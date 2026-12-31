// The page that changes the data of a photo.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/roll/data_page.dart';

import '../help/app.dart';

class _Quiet extends Darkroom {
  static final asked = <String>[];
  @override
  void develop(String id) => asked.add(id);
}

void main() {
  setUpAll(Rust.ready);

  Future<Places> open(WidgetTester t, {Size size = const Size(390, 844), double words = 1}) async {
    asPhone(t, size: size, words: words);
    final places = tempPlaces();
    fillRoll(places, 1, from: DateTime(2024, 5, 4));
    _Quiet.asked.clear();
    await t.pumpWidget(
      inApp(const DataPage('202654-12000-000'), places: places, overrides: [darkroomProvider.overrideWith(_Quiet.new)]),
    );
    await onDisk(t, until: find.text('Save'));
    return places;
  }

  Finder field(String name) =>
      find.descendant(of: find.bySemanticsLabel(RegExp('^$name')), matching: find.byType(TextField)).first;

  Map<String, Object?> recipe(Places places) =>
      jsonDecode(File('${places.shots.path}/2024/5/202654-12000-000/recipe.json').readAsStringSync())
          as Map<String, Object?>;

  testWidgets('a name goes into the recipe, the original stays, and the photo is made again', (t) async {
    final places = await open(t);
    await t.enterText(field('Name'), 'Somebody');
    await t.enterText(field('Copyright'), 'by me');
    await t.tap(find.text('Into every new photo'));
    await t.pump();
    await t.tap(find.text('Save'));
    await onDisk(t, until: find.text('ground'));
    expect(recipe(places)['data'], {'artist': 'Somebody', 'copyright': 'by me'});
    expect(File('${places.shots.path}/2024/5/202654-12000-000/original.jpg').readAsBytesSync(), tinyJpeg);
    expect(_Quiet.asked, ['202654-12000-000']);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a place that is none is said, and is not saved', (t) async {
    await open(t);
    await t.scrollUntilVisible(find.text('Place'), 120, scrollable: find.byType(Scrollable).first);
    await t.enterText(field('Place'), 'somewhere');
    await t.pump();
    expect(find.textContaining('Write it like 22.7196'), findsOneWidget);
    expect(t.widget<YfPrimaryButton>(find.byType(YfPrimaryButton)).onTap, null);
    await t.tap(find.bySemanticsLabel('Place as the camera wrote it'));
    await t.pump();
    expect(t.widget<YfPrimaryButton>(find.byType(YfPrimaryButton)).onTap, isNotNull);
  });

  testWidgets('all of it has room on a small screen with large words', (t) async {
    await open(t, size: const Size(320, 568), words: 1.6);
    await t.drag(find.byType(ListView), const Offset(0, -700));
    await t.pump();
    expect(t.takeException(), null);
  });
}
