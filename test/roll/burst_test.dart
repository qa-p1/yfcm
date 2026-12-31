// The photos of one moment: the best is seen first, some are chosen, and the others go into the bin.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/burst_page.dart';
import 'package:yfcm/roll/roll_page.dart';

import '../help/app.dart';

class _Quiet extends Darkroom {
  @override
  void develop(String id) {}
}

void _fill(Places places, int n) {
  fillRoll(places, 1, from: DateTime(2024, 5, 4));
  final index = places.file('index.json');
  final all = jsonDecode(index.readAsStringSync()) as Map<String, Object?>;
  final folder = '${places.shots.path}/${all.keys.single}';
  Directory('$folder/burst').createSync();
  final names = [for (var i = 1; i <= n; i++) 'burst/${'$i'.padLeft(3, '0')}.jpg'];
  for (final b in names) {
    File('$folder/$b').writeAsBytesSync(tinyJpeg);
  }
  (all.values.single! as Map<String, Object?>)
    ..['original'] = names[3]
    ..['burst'] = names
    ..['best'] = [names[3], names[7]];
  index.writeAsStringSync(jsonEncode(all));
  File('$folder/shot.json').writeAsStringSync(jsonEncode(all.values.single));
}

void main() {
  testWidgets('some of a burst are kept, by finger and by key, on a small screen with large words', (t) async {
    asPhone(t, size: const Size(320, 568), words: 1.6);
    final places = tempPlaces();
    _fill(places, 12);
    await t.pumpWidget(
      inApp(
        const RollPage(start: '202454-12000-000'),
        places: places,
        others: {
          '/burst/:id': (s) => BurstPage(id: s.pathParameters['id']!),
          '/roll/:id': (s) => RollPage(start: s.pathParameters['id']!),
        },
        overrides: [darkroomProvider.overrideWith(_Quiet.new), burstViewProvider.overrideWith((_, _) async => null)],
      ),
    );
    await onDisk(t);
    await t.tap(find.bySemanticsLabel('Choose out of 12 photos'));
    await t.pumpAndSettle();
    expect(find.text('4 of 12'), findsOneWidget);
    expect(find.text('Suggested'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Keep this one'));
    await t.pumpAndSettle();
    expect(find.text('Keep one photo'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pumpAndSettle();
    expect(find.text('Keep 2 photos'), findsOneWidget);
    final ref = ProviderScope.containerOf(t.element(find.byType(BurstPage)));
    await t.tap(find.text('Keep 2 photos'));
    await t.pumpAndSettle();
    await t.tap(find.text('Keep only these 2'));
    await onDisk(t, until: find.byType(RollPage));
    await onDisk(t);
    final all = ref.read(shotsProvider);
    expect(all.where((s) => s.gone == null), hasLength(2));
    expect(all.where((s) => s.gone != null), hasLength(1));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
