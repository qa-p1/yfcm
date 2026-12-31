import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/kit.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/settings.dart';

/// A home for one test, gone afterwards.
Places tempPlaces() {
  final home = Directory.systemTemp.createTempSync('yfcm');
  addTearDown(() async {
    // Something may still be on its way to the disk when a test ends.
    for (var i = 0; ; i++) {
      try {
        return home.deleteSync(recursive: true);
      } on FileSystemException {
        if (i == 40) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    }
  });
  return Places(
    data: Directory('${home.path}/data')..createSync(),
    cache: Directory('${home.path}/cache')..createSync(),
    pictures: Directory('${home.path}/pictures'),
  );
}

/// The smallest JPEG there is.
final tinyJpeg = base64Decode(
  '/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAAA//EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AN//Z',
);

/// Puts shots onto the disk as if they had been taken, one day apart.
void fillRoll(Places places, int n, {DateTime? from}) {
  final index = <String, Object?>{};
  for (var i = 0; i < n; i++) {
    final t = (from ?? DateTime(2026, 12, 30, 12)).subtract(Duration(days: i));
    final id = '2026${t.month}${t.day}-1200$i-000';
    final f = Directory('${places.shots.path}/${t.year}/${t.month}/$id')..createSync(recursive: true);
    File('${f.path}/original.jpg').writeAsBytesSync(tinyJpeg);
    File('${f.path}/view.jpg').writeAsBytesSync(tinyJpeg);
    File('${f.path}/recipe.json').writeAsStringSync('{"version":1,"camera":"ruby","p":{},"seed":1}');
    final said = {
      'taken': t.toIso8601String(),
      'original': 'original.jpg',
      'camera': 'ruby',
      'ratio': 0.75,
      'seen': 1,
      'saved': true,
    };
    File('${f.path}/shot.json').writeAsStringSync(jsonEncode(said));
    index['${t.year}/${t.month}/$id'] = said;
  }
  places.file('index.json').writeAsStringSync(jsonEncode(index));
}

/// A page of yfcm with the look of the app around it. `/` is empty ground to go back to.
Widget inApp(
  Widget page, {
  required Places places,
  Map<String, Object?> settings = const {},
  Map<String, Widget Function(GoRouterState)> others = const {},
  // Riverpod does not name this type.
  List<dynamic> overrides = const [],
}) => ProviderScope(
  overrides: [
    placesProvider.overrideWithValue(places),
    settingsProvider.overrideWith(() => Settings(settings)),
    ...overrides.cast(),
  ],
  child: MaterialApp.router(
    theme: yfTheme(YfBrand.yfcm.light),
    darkTheme: yfTheme(YfBrand.yfcm.dark),
    routerConfig: GoRouter(
      initialLocation: '/page',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Text('ground'),
          routes: [GoRoute(path: 'page', builder: (_, _) => page)],
        ),
        for (final o in others.entries) GoRoute(path: o.key, builder: (_, s) => o.value(s)),
      ],
    ),
  ),
);

/// The size of a phone, and room for large words.
void asPhone(WidgetTester t, {Size size = const Size(390, 844), double words = 1}) {
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  t.platformDispatcher.textScaleFactorTestValue = words;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

/// Lets real files be written, several one after the other, until something stands on the page.
Future<void> onDisk(WidgetTester t, {Finder? until}) async {
  for (var i = 0; i < 400; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
    await t.pump();
    if (until == null ? i >= 12 : until.evaluate().isNotEmpty) break;
  }
  // A busy machine needs longer for the disk, and something that turns while it waits never settles by itself.
  for (var i = 0; i < 800 && (i == 0 || t.binding.hasScheduledFrame); i++) {
    if (i > 100) await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
    await t.pump(const Duration(milliseconds: 100));
  }
}
