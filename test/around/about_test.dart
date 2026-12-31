import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/around/about_page.dart';
import 'package:yfcm/core/log.dart';

import '../help/app.dart';

void main() {
  test('the version is the one of the package', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('\nversion: $version+'));
  });

  testWidgets('the log is shown and copied', (t) async {
    asPhone(t);
    Log.say('something odd', 'because');
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied = (c.arguments as Map<Object?, Object?>)['text'] as String?;
      return null;
    });
    await t.pumpWidget(inApp(const LogPage(), places: tempPlaces()));
    await t.pumpAndSettle();
    expect(find.textContaining('something odd: because'), findsOneWidget);
    await t.tap(find.text('Copy'));
    await t.pumpAndSettle();
    expect(copied, allOf(contains('yfcm $version'), contains('something odd: because')));
  });

  testWidgets('licences name fonts and crates, and open', (t) async {
    asPhone(t, size: const Size(390, 6000));
    await t.pumpWidget(inApp(const LicencesPage(), places: tempPlaces()));
    await onDisk(t, until: find.textContaining('spake2'));
    expect(find.textContaining('Bricolage Grotesque'), findsWidgets);
    await t.tap(find.textContaining('Caveat').first);
    await t.pumpAndSettle();
    expect(find.textContaining('SIL OPEN FONT LICENSE'), findsOneWidget);
  });

  for (final (size, words) in const [(Size(320, 640), 1.6), (Size(1280, 800), 1.0)]) {
    for (final page in const {'about': AboutPage(), 'log': LogPage()}.entries) {
      testWidgets('${page.key} fits ${size.width.round()} at $words', (t) async {
        asPhone(t, size: size, words: words);
        final names = t.ensureSemantics();
        await t.pumpWidget(inApp(page.value, places: tempPlaces()));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        names.dispose();
      });
    }
  }
}
