import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/keys.dart';
import 'package:yfcm/desk/keys_page.dart';

import '../help/app.dart';

void main() {
  test('no key means two things in one place', () {
    for (final place in KeyPlace.values) {
      final seen = <String, YfKey>{};
      for (final k in YfKey.values.where((k) => k.place == place || k.place == KeyPlace.everywhere)) {
        for (final one in k.any) {
          final name = '${k.command} ${k.shift} ${one.keyId}';
          expect(seen[name], null, reason: '$k and ${seen[name]}');
          seen[name] = k;
        }
      }
    }
  });

  test('every key of the list is bound by a page', () {
    final code = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart') && !f.path.endsWith('core/keys.dart')) f.readAsStringSync(),
    ].join('\n');
    for (final k in YfKey.values) {
      expect(RegExp('YfKey\\.${k.name}\\b').hasMatch(code), true, reason: '$k is shown and does nothing');
    }
  });

  testWidgets('the page shows every key', (t) async {
    asPhone(t, size: const Size(1280, 3000));
    await t.pumpWidget(inApp(const KeysPage(), places: tempPlaces()));
    await t.pumpAndSettle();
    for (final k in YfKey.values) {
      expect(find.text(k.words), findsWidgets, reason: '$k');
    }
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('ground'), findsOneWidget);
  });

  testWidgets('letters go into a field, and commands still work', (t) async {
    final heard = <String>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KeyBinds(
            autofocus: true,
            binds: {
              YfKey.cameras: (_) => heard.add('cameras'),
              YfKey.favourite: (i) => heard.add('favourite $i'),
              YfKey.open: (_) => heard.add('open'),
              YfKey.help: (_) => heard.add('help'),
            },
            child: const TextField(),
          ),
        ),
      ),
    );
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.keyC);
    await t.sendKeyEvent(LogicalKeyboardKey.digit3);
    await t.sendKeyEvent(LogicalKeyboardKey.slash, character: '?');
    expect(heard, ['cameras', 'favourite 2', 'help']);
    heard.clear();
    await t.tap(find.byType(TextField));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.keyC);
    expect(heard, isEmpty);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyO);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(heard, ['open']);
  });
}
