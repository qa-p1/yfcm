import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/closet.dart' show secondSetting, tweaks;
import '../core/look/extras.dart';
import '../core/settings.dart';
import '../core/settings_list.dart';
import '../core/shooter.dart';
import 'helpers.dart';
import 'modes/growing.dart';
import 'modes/sweeping.dart';
import 'more_tools.dart';
import 'tools.dart';

/// What a control does, for the page of settings, where no picture shows it.
const _says = <String, String>{
  'timer': 'Seconds before the photo.',
  'row': 'How many photos follow one press with the timer.',
  'shape': 'The shape of the picture. Camera takes the one of the camera in use.',
  'grid': 'Lines over the picture that help to line up.',
  'level': 'Shows whether the phone is held straight.',
  'mirror': 'How pictures of the front camera are kept.',
  'natural': 'Keeps the light of the sensor as well, for more room when you edit.',
  'luck': 'After each photo the dice pick the next camera.',
  'ghost': 'The photo before this one stays over the picture, to line up the next.',
  'film': 'Photos appear when the roll is full.',
  'wait': 'When photos appear.',
  'fade': 'Photos of instant cameras come slowly.',
  'body': 'The page becomes the back of the camera in use.',
};

const _parts = <String, SettingPart>{
  'shape': SettingPart.look,
  'natural': SettingPart.photos,
  'luck': SettingPart.games,
  'film': SettingPart.games,
  'wait': SettingPart.games,
  'fade': SettingPart.games,
  'body': SettingPart.look,
};

/// Every control with a few choices, also those that are added later. Controls with an editor need the picture beside them.
List<SettingEntry> cameraSettings() => [
  for (final t in tools)
    if (t is! PartTool && t is! PanelTool)
      SettingEntry.choice(
        part: _parts[t.id] ?? SettingPart.shooting,
        name: t.name,
        says: _says[t.id],
        icon: t.icon(t.choices.keys.first),
        setting: t.setting,
        choices: t.choices,
        here: (ref) {
          ref.watch(shooterProvider.select((s) => (s.side, s.lenses)));
          return t.here(ref.read(shooterProvider));
        },
      ),
];

/// What was chosen in the controls and has no row of its own.
final cameraQuiet = <Setting<Object>>[
  for (final t in tools)
    if (t is PartTool || t is PanelTool) t.setting,
  extrasSetting,
  secondSetting,
  tweaks,
  topBarSetting,
  linesSetting,
  doubleCount,
  doubleWay,
  cloneCount,
  fourAcross,
  fourSeconds,
  wideUp,
  wiggleViews,
  slitKind,
  slitDown,
  slitSeconds,
];
