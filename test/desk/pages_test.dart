import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/desk/backup_page.dart';
import 'package:yfcm/desk/batch_page.dart';
import 'package:yfcm/desk/compare_page.dart';
import 'package:yfcm/desk/keys_page.dart';
import 'package:yfcm/desk/start_page.dart';

import '../help/app.dart';

/// Small windows with large words, and a large one.
const _sizes = [(Size(320, 640), 1.6), (Size(900, 600), 1.0), (Size(1920, 1080), 1.0)];

void main() {
  final pages = <String, Widget Function(String id)>{
    'keys': (_) => const KeysPage(),
    'batch': (_) => const BatchPage(),
    'backup': (_) => const BackupPage(),
    'compare': ComparePage.new,
    'start': (_) => const StartPage(CaptureStatus.missing),
  };
  for (final page in pages.entries) {
    for (final (size, words) in _sizes) {
      testWidgets('${page.key} fits ${size.width.round()} at $words, and all buttons are large and have names', (
        t,
      ) async {
        asPhone(t, size: size, words: words);
        final places = tempPlaces();
        fillRoll(places, 1);
        final shots = places.shots.listSync(recursive: true).map((f) => f.parent.path.split('/').last);
        final id = shots.firstWhere((n) => n.startsWith('2026') && n.contains('-'));
        final names = t.ensureSemantics();
        await t.pumpWidget(inApp(Scaffold(body: page.value(id)), places: places));
        for (var i = 0; i < 6; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(t.takeException(), null);
        await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        names.dispose();
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      });
    }
  }
}
