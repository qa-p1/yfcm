import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/capture/capture.dart';
import '../../core/pro/by_hand.dart';
import '../../core/pro/presets.dart';
import '../../core/pro/scope.dart';
import '../../core/pro/steady.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/widgets/glass.dart';
import '../more_tools.dart';
import '../tools.dart';
import 'scopes.dart';

const byHandGroup = 'By hand';

/// The controls for people who know what they want. A phone that cannot do one does not show it.
final proTools = <Tool>[
  Tool(
    id: 'wheels',
    name: 'By hand',
    group: byHandGroup,
    setting: wheelsSetting,
    icon: (_) => Ph.faders,
    choices: const {false: 'Off', true: 'By hand'},
    here: (s) => s.can.wheels,
  ),
  Tool(
    id: 'kind',
    name: 'Capture',
    group: byHandGroup,
    setting: kindSetting,
    icon: (v) => switch (v) {
      'natural' => Ph.leaf,
      'night' => Ph.moonStars,
      'max' => Ph.arrowsOut,
      _ => Ph.cameraPlus,
    },
    choices: const {'auto': 'By itself', 'natural': 'Natural', 'night': 'Night', 'max': 'Largest'},
    only: _hasKind,
    here: (s) => s.canNatural || s.can.kinds.length > 1,
  ),
  Tool(
    id: 'format',
    name: 'File',
    group: byHandGroup,
    setting: formatSetting,
    icon: (_) => Ph.fileImage,
    choices: const {'usual': 'Usual', 'jpeg': 'JPEG', 'heif10': 'HEIF, 10 bit', 'both': 'RAW and photo', 'raw': 'RAW'},
    only: (s, v) => v == 'usual' || s.can.formats.any((f) => f.name == v),
    here: (s) => s.can.formats.any((f) => f != PhotoFormat.usual),
  ),
  SizeTool(),
  Tool(
    id: 'meter',
    name: 'Measure',
    group: byHandGroup,
    setting: meterSetting,
    icon: (v) => switch (v) {
      'spot' => Ph.crosshair,
      'centre' => Ph.target,
      'highlights' => Ph.shieldCheck,
      _ => Ph.gauge,
    },
    choices: const {'whole': 'All of it', 'centre': 'Centre', 'spot': 'Spot', 'highlights': 'Keep white'},
    // White is kept by yfcm itself, wherever the light can be changed.
    only: (s, v) => v == 'whole' || v == 'highlights' || s.can.meters.any((m) => m.name == v),
    here: (s) => s.canLight,
  ),
  PanelTool(
    id: 'scopes',
    name: 'Scopes',
    group: byHandGroup,
    icon: (_) => Ph.waveform,
    setting: chartSetting,
    on: (s) =>
        s.pick(chartSetting) != 'off' ||
        s.pick(blownSetting) ||
        s.pick(drownedSetting) ||
        s.pick(bandsSetting) ||
        s.pick(edgesAlways),
    panel: ScopesPanel.new,
  ),
  Tool(
    id: 'points',
    name: 'Focus, light',
    group: byHandGroup,
    setting: apartSetting,
    icon: (_) => Ph.selectionPlus,
    choices: const {false: 'Together', true: 'Apart'},
    here: (s) => s.here.any((l) => l.focus),
  ),
  Tool(
    id: 'closeUp',
    name: 'Close up',
    group: byHandGroup,
    setting: closeUpSetting,
    icon: (_) => Ph.flowerTulip,
    choices: const {'auto': 'By itself', 'on': 'On', 'off': 'Off'},
    here: (s) => s.can.closeUp,
  ),
  Tool(
    id: 'oneLens',
    name: 'Lens',
    group: byHandGroup,
    setting: oneLensSetting,
    icon: (_) => Ph.circlesThree,
    choices: const {false: 'Changes', true: 'Fixed'},
    here: (s) => s.side != Side.outside && s.here.length > 1,
  ),
  Tool(
    id: 'steady',
    name: 'Steady',
    group: byHandGroup,
    setting: steadySetting,
    icon: (_) => Ph.handPalm,
    choices: const {false: 'Off', true: 'On'},
    here: (s) => s.canTilt,
  ),
  PanelTool(
    id: 'sets',
    name: 'Sets',
    group: byHandGroup,
    icon: (_) => Ph.bookmarksSimple,
    setting: setsSetting,
    on: (_) => false,
    panel: SetsPanel.new,
  ),
];

/// Focus and light at two places of the picture.
const apartSetting = Setting('pointsApart', false);

bool _hasKind(Shooting s, Object v) =>
    v == 'auto' || (v == 'natural' ? s.canNatural : s.can.kinds.any((k) => k.name == v));

/// What a choice means, in one sentence.
String? proWords(Tool t, Map<String, Object?> settings) => switch (t.id) {
  'wheels' when settings.pick(wheelsSetting) =>
    'The numbers stand over the lens buttons. A tap on one opens its wheel.',
  'kind' => switch (settings.pick(kindSetting)) {
    'natural' => 'One moment, without the processing of the phone.',
    'night' => 'Several pictures joined to one with less noise.',
    'max' => 'All pixels that the sensor has. It takes a little longer.',
    _ => null,
  },
  'meter' when settings.pick(meterSetting) == 'highlights' => 'The picture gets darker when white would be lost.',
  'meter' when settings.pick(meterSetting) == 'spot' => 'Tap where the light is measured.',
  'oneLens' when settings.pick(oneLensSetting) => 'The lens stays the same, also close by and in the dark.',
  'points' when settings.pick(apartSetting) => 'The square is the focus, the circle the light. Pull each to its place.',
  'steady' when settings.pick(steadySetting) =>
    'After the press it waits for the calmest moment, a second and a half at most.',
  'closeUp' when settings.pick(closeUpSetting) == 'auto' =>
    'The lens for near things comes when something is very close.',
  _ => null,
};

/// The sizes that this lens has, in megapixels.
class SizeTool extends Tool {
  SizeTool()
    : super(
        id: 'size',
        name: 'Size',
        group: byHandGroup,
        setting: sizeSetting,
        icon: (_) => Ph.resize,
        choices: const {0: 'Usual'},
        here: (s) => s.can.sizes.length > 1,
      );

  @override
  Object at(Map<String, Object?> settings) => settings.pick(sizeSetting).toInt();

  @override
  String says(Map<String, Object?> settings) => at(settings) == 0 ? 'Usual' : '${at(settings)} MP';

  @override
  Map<Object, String> offered(Shooting now) => {0: 'Usual', for (final s in now.can.sizes) s: '$s MP'};
}

/// Width and height of a shape of one's own.
class OwnShape extends ConsumerWidget {
  const OwnShape({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.setting(shapeSetting) != 'own') return const SizedBox();
    final p = context.yf;
    final [w, h] = [for (final n in ref.setting(ownShape)) n is num ? n.toInt() : 1];
    void put(int a, int b) => ref.remember(ownShape, [a.clamp(1, 99), b.clamp(1, 99)]);
    Widget number(String name, int v, ValueChanged<int> on) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tap(
          label: 'Less $name',
          onTap: v > 1 ? () => on(v - 1) : null,
          child: Icon(Ph.minus, size: 18, color: p.ink),
        ),
        Semantics(
          label: YfWords.of('$name $v'),
          excludeSemantics: true,
          child: SizedBox(
            width: 32,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: YfText(
                '$v',
                style: YfType.title.copyWith(color: p.ink, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
          ),
        ),
        Tap(
          label: 'More $name',
          onTap: v < 99 ? () => on(v + 1) : null,
          child: Icon(Ph.plus, size: 18, color: p.ink),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          number('width', w, (v) => put(v, h)),
          Tap(
            label: 'Turn it',
            onTap: () => put(h, w),
            child: Icon(Ph.arrowsClockwise, size: 20, color: p.ink),
          ),
          number('height', h, (v) => put(w, v)),
        ],
      ),
    );
  }
}

/// The settings that belong to a set of controls: those of all tools but the games and the sets themselves.
Set<String> setNames() => {
  for (final t in tools)
    if (!const {'sets', 'film', 'wait', 'fade', 'beside', 'lines', 'luck'}.contains(t.id)) t.setting.name,
  blownSetting.name,
  drownedSetting.name,
  bandsSetting.name,
  edgesAlways.name,
  edgesSetting.name,
  ownShape.name,
};

/// Sets of controls with a name.
class SetsPanel extends ConsumerWidget {
  const SetsPanel({super.key});

  Future<void> _name(BuildContext context, WidgetRef ref, {ControlSet? old}) async {
    final name = await askName(
      context,
      title: old == null ? 'Save these controls' : 'Another name',
      now: old?.name ?? '',
    );
    if (name == null || !context.mounted) return;
    final sets = ref.read(controlSetsProvider.notifier);
    old == null ? sets.save(name, setNames()) : sets.rename(old, name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final all = ref.watch(controlSetsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText(
          all.isEmpty
              ? 'Save all controls as they are now under a name, for example "concert". One tap brings them back.'
              : 'A tap brings all controls back.',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
        const SizedBox(height: 8),
        for (final s in all)
          Row(
            children: [
              Expanded(
                child: Tap(
                  label: 'Use ${s.name}',
                  round: 14,
                  tip: false,
                  onTap: () {
                    ref.read(controlSetsProvider.notifier).use(s);
                    showYfToast(context, '${s.name} is on.');
                  },
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    decoration: BoxDecoration(
                      color: p.ink.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.name, style: YfType.strong.copyWith(color: p.ink)),
                        YfText(setWords(s), style: YfType.caption.copyWith(color: p.inkSoft)),
                      ],
                    ),
                  ),
                ),
              ),
              Tap(
                label: 'Another name for ${s.name}',
                onTap: () => _name(context, ref, old: s),
                child: Icon(Ph.pencilSimple, size: 18, color: p.inkSoft),
              ),
              Tap(
                label: 'Remove ${s.name}',
                onTap: () {
                  final before = ref.read(settingsProvider).pick(setsSetting);
                  final keep = ref.read(settingsProvider.notifier);
                  ref.read(controlSetsProvider.notifier).remove(s);
                  showYfToast(
                    context,
                    '${s.name} was removed.',
                    action: 'Undo',
                    onAction: () => keep.set(setsSetting, before),
                  );
                },
                child: Icon(Ph.trash, size: 18, color: p.inkSoft),
              ),
            ],
          ),
        const SizedBox(height: 6),
        YfPrimaryButton(label: 'Save these controls', onTap: () => _name(context, ref)),
      ],
    );
  }
}

/// What a set changes, in a few words.
String setWords(ControlSet s) {
  final a = s.ask;
  final said = [
    if (s.mode != 'photo') s.mode,
    if (a.iso != null) 'ISO ${a.iso!.round()}',
    if (a.shutter != null) shutterWords(a.shutter!),
    if (a.kelvin != null) '${a.kelvin!.round()} K',
    if (a.focus != null) 'focus held',
    if (s.zoom != 1) '${s.zoom.toStringAsFixed(1)}×',
    for (final t in tools)
      if (t is! PanelTool && t is! PartTool && s.settings[t.setting.name] != null && t.differs(s.settings))
        '${t.name.toLowerCase()} ${t.says(s.settings).toLowerCase()}',
  ];
  return said.isEmpty ? 'Everything as at first' : said.take(5).join(', ');
}

/// Asks for a name in a small sheet. Null when nothing was typed.
Future<String?> askName(BuildContext context, {required String title, String now = '', String button = 'Save'}) {
  final field = TextEditingController(text: now);
  return showYfSheet<String>(
    context,
    builder: (context) {
      void done() {
        final name = field.text.trim();
        if (name.isNotEmpty) Navigator.pop(context, name);
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          YfText(title, style: YfType.heading.copyWith(color: context.yf.ink)),
          const SizedBox(height: 12),
          YfField(controller: field, hint: 'Name', autofocus: true, onSubmitted: (_) => done()),
          const SizedBox(height: 12),
          YfPrimaryButton(label: button, onTap: done),
        ],
      );
    },
  );
}
