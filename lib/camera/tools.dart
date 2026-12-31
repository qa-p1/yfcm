import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/long.dart';
import '../core/look/extras.dart';
import '../core/look/pieces.dart';
import '../core/looks.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import 'film/tools.dart';
import 'grid.dart';
import 'more_tools.dart';
import 'pro/pro_tools.dart';

/// The names of the tools in the top bar, for photos and for films.
const topBarSetting = Setting<List<Object?>>('topBar', ['flash', 'live']);
const filmBarSetting = Setting<List<Object?>>('filmBar', ['flash', 'grid']);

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
    this.only,
    this.more,
    this.group = 'Picture',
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

  /// Which of the choices this lens has. Null is all of them.
  final bool Function(Shooting now, Object choice)? only;

  /// What stands under the choices, for one that needs numbers of its own.
  final Widget Function()? more;

  /// The heading that it stands under in the controls.
  final String group;

  static bool _always(Shooting _) => true;

  /// The choices that work now.
  Map<Object, String> offered(Shooting now) => only == null
      ? choices
      : {
          for (final e in choices.entries)
            if (only!(now, e.key)) e.key: e.value,
        };

  Object at(Map<String, Object?> settings) {
    final v = settings.pick(setting);
    return choices.keys.firstWhere((k) => k == v, orElse: () => choices.keys.elementAt(usual));
  }

  bool differs(Map<String, Object?> settings) => at(settings) != choices.keys.elementAt(usual);
  String says(Map<String, Object?> settings) => choices[at(settings)]!;

  void put(WidgetRef ref, Object value) => ref.remember(setting, value);

  /// The next choice, for one tap in the top bar.
  void next(WidgetRef ref) {
    final keys = offered(ref.read(shooterProvider)).keys.toList();
    put(ref, keys[(keys.indexOf(at(ref.read(settingsProvider))) + 1) % keys.length]);
  }
}

/// A part of the recipe that has an editor of its own: glass, texture, a flash, the date, a frame.
class PartTool extends Tool {
  const PartTool({
    required super.id,
    required super.name,
    required super.icon,
    required this.extra,
    required this.first,
  }) : super(setting: extrasSetting, choices: const {'camera': 'Camera', 'none': 'Off', 'own': 'On'});
  final Extra extra;

  /// What one tap turns on when nothing was chosen before.
  final Part first;

  /// What was on before it was turned off.
  static const _before = Setting<Part>('extrasBefore', {});

  @override
  Object at(Map<String, Object?> settings) => switch (Extras.of(settings).own[extra.name]) {
    null => 'camera',
    Part() => 'own',
    _ => 'none',
  };

  @override
  void put(WidgetRef ref, Object value) {
    final e = Extras.of(ref.read(settingsProvider));
    ref.remember(extrasSetting, e.put(extra, value == 'camera' ? null : value).own);
  }

  /// On and off with one tap. What was on comes back as it was.
  @override
  void next(WidgetRef ref) {
    final settings = ref.read(settingsProvider);
    final c = ref.read(chosenProvider);
    if (c == null) return;
    final own = Extras.of(settings);
    final before = settings.pick(_before);
    if (own.on(c, extra) case final now?) {
      if (own.says(extra)) ref.remember(_before, {...before, extra.name: now});
      put(ref, Usual.of(c, extra) == null ? 'camera' : Extra.without);
    } else {
      put(ref, before[extra.name] ?? (Usual.of(c, extra) == null ? first : 'camera'));
    }
  }
}

/// The tool whose choices are open in the controls.
class OpenTool extends Notifier<String> {
  @override
  String build() => 'flash';
  void open(String id) {
    if (id == state) return;
    ref.read(targetProvider.notifier).aim(null);
    state = id;
  }
}

final openToolProvider = NotifierProvider<OpenTool, String>(OpenTool.new);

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
    choices: {'camera': 'Camera', for (final k in shapes.keys) k: k, 'own': 'Own'},
    more: OwnShape.new,
  ),
  PartTool(
    id: 'frame',
    name: 'Frame',
    extra: Extra.frame,
    icon: (_) => Ph.imageSquare,
    first: const {'kind': 'square'},
  ),
  PartTool(
    id: 'stamp',
    name: 'Date',
    extra: Extra.stamp,
    icon: (_) => Ph.calendarBlank,
    first: const {'style': 'orange'},
  ),
  PartTool(id: 'glass', name: 'Glass', extra: Extra.glass, icon: (_) => Ph.aperture, first: const {'sparkle': 0.6}),
  PartTool(
    id: 'texture',
    name: 'Texture',
    extra: Extra.texture,
    icon: (_) => Ph.dotsNine,
    first: const {
      'grain': {'much': 0.4, 'size': 0.3, 'colour': 0.25},
    },
  ),
  PartTool(
    id: 'light',
    name: 'Flash look',
    extra: Extra.flash,
    icon: (_) => Ph.sun,
    first: const {'kind': 'hard', 'much': 1.0},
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
    id: 'night',
    name: 'Night',
    setting: nightSetting,
    icon: (v) => v == true ? Ph.moon : Ph.moonStars,
    choices: const {true: 'Auto', false: 'Off'},
  ),
  ...proTools,
  ...filmTools,
  ...moreTools,
];

Tool? toolOf(Object? id) => tools.where((t) => t.id == id).firstOrNull;
