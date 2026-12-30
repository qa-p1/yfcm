import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/settings.dart';
import '../core/shooter.dart';
import 'grid.dart';

/// The names of the tools in the top bar.
const topBarSetting = Setting<List<Object?>>('topBar', ['flash', 'timer']);

/// One thing that can be set on the camera page. The top bar and the controls show the same ones.
class Tool {
  const Tool({
    required this.id,
    required this.name,
    required this.icon,
    required this.choices,
    required this.setting,
    this.usual = 0,
    this.here = _always,
  });

  final String id;
  final String name;
  final IconData Function(Object value) icon;

  /// Values with their words, in the order they are shown.
  final Map<Object, String> choices;
  final Setting<Object> setting;

  /// The place in [choices] of the value that needs no mention.
  final int usual;

  /// Whether this device and lens have it. What a device cannot do is not shown.
  final bool Function(Shooting now) here;

  static bool _always(Shooting _) => true;

  Object at(Map<String, Object?> settings) {
    final v = settings.pick(setting);
    return choices.keys.firstWhere((k) => k == v, orElse: () => choices.keys.elementAt(usual));
  }

  bool differs(Map<String, Object?> settings) => at(settings) != choices.keys.elementAt(usual);
  String says(Map<String, Object?> settings) => choices[at(settings)]!;

  void put(WidgetRef ref, Object value) => ref.remember(setting, value);

  /// The next choice, for one tap in the top bar.
  void next(WidgetRef ref) {
    final keys = choices.keys.toList();
    put(ref, keys[(keys.indexOf(at(ref.read(settingsProvider))) + 1) % keys.length]);
  }
}

final tools = <Tool>[
  Tool(
    id: 'flash',
    name: 'Flash',
    setting: flashSetting,
    icon: (v) => switch (v) {
      'on' => Ph.lightning,
      'auto' => Ph.lightningA,
      'always' => Ph.flashlight,
      _ => Ph.lightningSlash,
    },
    choices: const {'off': 'Off', 'auto': 'Auto', 'on': 'On', 'always': 'Lamp'},
    here: (s) => s.hasFlash,
  ),
  Tool(
    id: 'timer',
    name: 'Timer',
    setting: timerSetting,
    icon: (_) => Ph.timer,
    choices: const {0: 'Off', 2: '2 s', 3: '3 s', 5: '5 s', 10: '10 s'},
  ),
  Tool(
    id: 'row',
    name: 'After timer',
    setting: rowSetting,
    icon: (_) => Ph.stack,
    choices: const {1: '1', 2: '2', 3: '3', 5: '5', 10: '10'},
  ),
  Tool(
    id: 'shape',
    name: 'Shape',
    setting: shapeSetting,
    icon: (_) => Ph.frameCorners,
    choices: {'camera': 'Camera', for (final k in shapes.keys) k: k},
  ),
  Tool(
    id: 'grid',
    name: 'Grid',
    setting: gridSetting,
    icon: (_) => Ph.gridNine,
    choices: const {
      'off': 'Off',
      'thirds': 'Thirds',
      'square': 'Square',
      'golden': 'Golden',
      'diagonal': 'Diagonal',
      'centre': 'Centre',
    },
  ),
  Tool(
    id: 'level',
    name: 'Level',
    setting: levelSetting,
    icon: (_) => Ph.ruler,
    choices: const {false: 'Off', true: 'On'},
    here: (s) => s.canTilt,
  ),
  Tool(
    id: 'mirror',
    name: 'Mirror',
    setting: mirrorSetting,
    icon: (_) => Ph.flipHorizontal,
    choices: const {true: 'As you see it', false: 'As others do'},
    here: (s) => s.isFront,
  ),
  Tool(
    id: 'natural',
    name: 'Natural',
    setting: naturalSetting,
    icon: (_) => Ph.leaf,
    choices: const {false: 'Off', true: 'On'},
    here: (s) => s.canNatural,
  ),
];

Tool? toolOf(Object? id) => tools.where((t) => t.id == id).firstOrNull;
