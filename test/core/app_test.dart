import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/app.dart';

void main() {
  testWidgets('the app opens without a welcome page', (t) async {
    await t.pumpWidget(const ProviderScope(child: YfcmApp()));
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
