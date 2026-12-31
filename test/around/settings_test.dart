import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfcm/around/allowed.dart';
import 'package:yfcm/around/settings_page.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/settings_list.dart';

import '../help/app.dart';

const _grid = Setting('grid', 'off'), _level = Setting('level', false), _own = Setting<List<Object?>>('versions', []);
const _tweaks = Setting<Map<String, Object?>>('tweaks', {});

final _entries = <SettingEntry>[
  const SettingEntry.choice(
    part: SettingPart.shooting,
    name: 'Grid',
    icon: Ph.gridNine,
    setting: _grid,
    choices: {'off': 'Off', 'thirds': 'Thirds'},
    words: 'lines',
  ),
  const SettingEntry.choice(
    part: SettingPart.shooting,
    name: 'Level',
    says: 'Shows how straight the phone is held.',
    icon: Ph.ruler,
    setting: _level,
    choices: {false: 'Off', true: 'On'},
  ),
  SettingEntry.choice(
    part: SettingPart.photos,
    name: 'Not on this device',
    icon: Ph.x,
    setting: _grid,
    choices: const {'off': 'Off'},
    here: (_) => false,
  ),
  SettingEntry.page(
    part: SettingPart.photos,
    name: 'Backup',
    icon: Ph.archive,
    open: (context, _) => showYfToast(context, 'opened'),
  ),
];

/// A system with a camera that may be used and photos that may not.
class _Doors extends Allowed {
  final opened = <String>[];
  @override
  Future<Map<Right, Answer>> ask() async => {Right.camera: Answer.yes, Right.photos: Answer.no};
  @override
  Future<void> open(Right r) async => opened.add(r.name);
}

void main() {
  late _Doors doors;
  Future<ProviderContainer> show(WidgetTester t, {Map<String, Object?> settings = const {}}) async {
    doors = _Doors();
    await t.pumpWidget(
      inApp(
        const SettingsPage(),
        places: tempPlaces(),
        settings: settings,
        overrides: [
          settingEntriesProvider.overrideWithValue(_entries),
          quietSettingsProvider.overrideWithValue(const [_tweaks]),
          allowedProvider.overrideWithValue(doors),
        ],
      ),
    );
    await t.pumpAndSettle();
    return ProviderScope.containerOf(t.element(find.byType(SettingsPage)));
  }

  testWidgets('shows what there is, by parts, and leaves out what this device lacks', (t) async {
    asPhone(t, size: const Size(390, 3000));
    await show(t);
    expect(find.text('Shooting'), findsOneWidget);
    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('Backup'), findsOneWidget);
    expect(find.text('Not on this device'), findsNothing);
    // A part without a row has no title.
    expect(find.text('Film'), findsNothing);
    // There are files for more than English.
    expect(find.text('Language'), findsOneWidget);
  });

  testWidgets('a switch and a choice are remembered', (t) async {
    asPhone(t, size: const Size(390, 3000));
    final c = await show(t);
    await t.tap(find.text('Level'));
    await t.pumpAndSettle();
    expect(c.read(settingsProvider).pick(_level), isTrue);
    await t.tap(find.text('Grid'));
    await t.pumpAndSettle();
    await t.tap(find.text('Thirds'));
    await t.pumpAndSettle();
    expect(c.read(settingsProvider).pick(_grid), 'thirds');
    expect(find.text('Thirds'), findsOneWidget);
  });

  testWidgets('search finds by name, by what it does and by other words', (t) async {
    asPhone(t, size: const Size(390, 3000));
    await show(t);
    Future<void> look(String s) async {
      await t.enterText(find.byType(TextField), s);
      await t.pumpAndSettle();
    }

    await look('lines');
    expect(find.text('Grid'), findsOneWidget);
    expect(find.text('Level'), findsNothing);
    await look('straight');
    expect(find.text('Level'), findsOneWidget);
    await look('zebra');
    expect(find.textContaining('Nothing'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Clear'));
    await t.pumpAndSettle();
    expect(find.text('Grid'), findsOneWidget);
  });

  testWidgets('says what the app may use, with the way to the system', (t) async {
    asPhone(t, size: const Size(390, 3000));
    await show(t);
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Allowed'), findsOneWidget);
    expect(find.text('Microphone'), findsNothing);
    await t.tap(find.text('Photos').last);
    await t.pumpAndSettle();
    expect(doors.opened, ['photos']);
  });

  testWidgets('everything back to normal asks first and keeps what the person made', (t) async {
    asPhone(t, size: const Size(390, 3000));
    final made = {
      'grid': 'thirds',
      'level': true,
      'tweaks': {'ruby': <String, Object?>{}},
      'versions': ['mine'],
      'newer': 1,
    };
    final c = await show(t, settings: made);
    await t.tap(find.text('Everything back to normal'));
    await t.pumpAndSettle();
    await t.tap(find.text('Leave it'));
    await t.pumpAndSettle();
    expect(c.read(settingsProvider), made);
    await t.tap(find.text('Everything back to normal'));
    await t.pumpAndSettle();
    await t.tap(find.text('Back to normal'));
    await t.pumpAndSettle();
    expect(c.read(settingsProvider).pick(_own), ['mine']);
    expect(c.read(settingsProvider), {
      'versions': ['mine'],
      'newer': 1,
    });
  });

  for (final (size, words) in const [(Size(320, 640), 1.6), (Size(390, 844), 1.0), (Size(1280, 800), 1.0)]) {
    testWidgets('fits ${size.width.round()} at $words', (t) async {
      asPhone(t, size: size, words: words);
      final names = t.ensureSemantics();
      await show(t);
      expect(t.takeException(), isNull);
      await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      names.dispose();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('ground'), findsOneWidget);
    });
  }
}
