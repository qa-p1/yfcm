import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/beside.dart';
import '../core/closet.dart';
import '../core/looks.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/waiting.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';
import 'helpers.dart';
import 'tools.dart';

/// A tool with a panel of its own in the controls.
class PanelTool extends Tool {
  const PanelTool({
    required super.id,
    required super.name,
    required super.icon,
    required super.setting,
    required this.on,
    required this.panel,
    super.here,
    super.group,
  }) : super(choices: const {'off': 'Off', 'on': 'On'});

  /// Whether it does something now.
  final bool Function(Map<String, Object?> settings) on;
  final Widget Function() panel;

  @override
  Object at(Map<String, Object?> settings) => on(settings) ? 'on' : 'off';

  /// Its name with a colour says more than "On".
  @override
  String says(Map<String, Object?> settings) => name;
}

/// The tools of the shelf on the camera page: more than one camera, chance, help to line up, and games.
final moreTools = <Tool>[
  PanelTool(
    id: 'second',
    name: 'Two cameras',
    group: 'Play and compare',
    icon: (_) => Ph.intersect,
    setting: secondSetting,
    on: (s) => s.pick(secondSetting)['camera'] != null,
    panel: SecondPanel.new,
  ),
  PanelTool(
    id: 'beside',
    name: 'Compare',
    group: 'Play and compare',
    icon: (_) => Ph.squareSplitHorizontal,
    setting: const Setting('beside', ''),
    on: (_) => false,
    panel: BesidePanel.new,
  ),
  Tool(
    id: 'luck',
    name: 'Luck',
    group: 'Play and compare',
    setting: luckSetting,
    icon: (_) => Ph.diceFive,
    choices: const {false: 'Off', true: 'Another for each shot'},
  ),
  PanelTool(
    id: 'lines',
    name: 'Same again',
    group: 'Play and compare',
    icon: (_) => Ph.footprints,
    setting: linesSetting,
    on: (s) => s.pick(linesSetting)['shot'] != null,
    panel: LinesPanel.new,
  ),
  Tool(
    id: 'ghost',
    name: 'Last photo',
    group: 'Play and compare',
    setting: ghostSetting,
    icon: (_) => Ph.ghost,
    choices: const {'off': 'Off', 'small': 'Small', 'whole': 'Over the picture'},
  ),
  Tool(
    id: 'film',
    name: 'Roll of film',
    group: 'Play and compare',
    setting: filmSetting,
    icon: (_) => Ph.filmStrip,
    choices: const {0: 'No limit', 12: '12', 24: '24', 36: '36'},
  ),
  Tool(
    id: 'wait',
    name: 'Develop',
    group: 'Play and compare',
    setting: waitSetting,
    icon: (_) => Ph.hourglassMedium,
    choices: const {'off': 'At once', 'hour': 'In an hour', 'tonight': 'Tonight', 'tomorrow': 'Tomorrow at 9'},
  ),
  Tool(
    id: 'fade',
    name: 'Instant',
    group: 'Play and compare',
    setting: fadeSetting,
    icon: (_) => Ph.vibrate,
    choices: const {false: 'Finished at once', true: 'Fades in'},
  ),
  Tool(
    id: 'body',
    name: 'Body view',
    group: 'Play and compare',
    setting: bodyViewSetting,
    icon: (_) => Ph.camera,
    choices: const {false: 'Off', true: 'On'},
  ),
];

/// What a game means, in one sentence, under its choices.
String? wordsOf(Tool t, Map<String, Object?> settings) => switch (t.id) {
  'film' when settings.pick(filmSetting) > 0 =>
    'Photos appear when the roll is full. You can develop it before that at any time.',
  'wait' when settings.pick(waitSetting) != 'off' => 'You can develop them before that at any time.',
  'fade' when settings.pick(fadeSetting) => 'Photos of instant cameras come slowly. Shake the phone, and they hurry.',
  'luck' when settings.pick(luckSetting) => 'After each photo the dice pick the next camera.',
  'body' => 'The page becomes the back of the camera in use.',
  _ => null,
};

/// Chooses the second camera on a shot, and how much of it.
class SecondPanel extends ConsumerWidget {
  const SecondPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final now = ref.watch(chosenProvider), second = ref.watch(secondProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText(
          second == null ? 'Choose one to go with ${now?.name}.' : '${now?.name} and ${second.camera.name}',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
        const SizedBox(height: 8),
        CameraRow(
          chosen: second?.camera.id,
          without: 'None',
          skip: now?.id,
          onTap: (id) => ref.remember(
            secondSetting,
            id == null ? const {} : {'camera': id, 'mix': ref.read(secondProvider)?.mix ?? 0.5},
          ),
        ),
        if (second != null)
          Rail(
            label: 'How much of ${second.camera.name}',
            value: second.mix,
            usual: 0.5,
            onChanged: (v) => ref.remember(secondSetting, {'camera': second.camera.id, 'mix': v}),
          ),
      ],
    );
  }
}

/// The ways to compare: with another camera, without a look, and all of them at once.
class BesidePanel extends ConsumerWidget {
  const BesidePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final s = ref.watch(besideProvider), now = ref.watch(chosenProvider);
    final beside = ref.read(besideProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText(
          'What stands beside ${now?.name}? Pull the line on the picture.',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
        const SizedBox(height: 8),
        CameraRow(
          chosen: s.open ? s.other ?? '' : null,
          bare: 'No look',
          without: 'Off',
          skip: now?.id,
          onTap: (id) => id == null ? beside.close() : beside.against(id.isEmpty ? null : id),
        ),
        const SizedBox(height: 10),
        Row(
          spacing: 8,
          children: [
            const Expanded(child: HoldBare()),
            Expanded(
              child: Tap(
                label: 'All looks on this picture',
                round: 16,
                tip: false,
                onTap: () => context.push('/all'),
                child: const _Wide(icon: Ph.squaresFour, label: 'Try all'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Wide extends StatelessWidget {
  const _Wide({required this.icon, required this.label, this.on = false});
  final IconData icon;
  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, ink = on ? p.onAccent : p.ink;
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: on ? p.accent : p.ink.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: ink),
          const SizedBox(width: 8),
          Flexible(
            child: YfText(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
              style: YfType.strong.copyWith(color: ink, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

/// As long as a finger holds it, the picture has no look. A tap from a screen reader or a key turns it on and off.
class HoldBare extends ConsumerWidget {
  const HoldBare({super.key, this.small = false});

  /// Only the icon.
  final bool small;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final on = ref.watch(besideProvider.select((s) => s.bare));
    final beside = ref.read(besideProvider.notifier);
    return Semantics(
      container: true,
      button: true,
      toggled: on,
      label: YfWords.of('Without the look'),
      onTap: () => beside.bare(on: !on),
      excludeSemantics: true,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => beside.bare(on: true),
        onPointerUp: (_) => beside.bare(on: false),
        onPointerCancel: (_) => beside.bare(on: false),
        child: small
            ? SizedBox.square(
                dimension: 44,
                child: Icon(on ? Ph.eyeSlash : Ph.eye, size: 20, color: on ? p.accentText : p.ink),
              )
            : _Wide(icon: on ? Ph.eyeSlash : Ph.eye, label: 'Hold: no look', on: on),
      ),
    );
  }
}

/// Favourites first, then all others, to choose one.
class CameraRow extends ConsumerWidget {
  const CameraRow({super.key, required this.chosen, required this.onTap, this.without, this.bare, this.skip});
  final String? chosen;

  /// Null for [without], an empty word for [bare].
  final ValueChanged<String?> onTap;
  final String? without;
  final String? bare;
  final String? skip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final hearts = ref.watch(heartsProvider);
    final all = [
      ...hearts,
      for (final c in ref.watch(shownCamerasProvider))
        if (!hearts.contains(c)) c,
    ].where((c) => c.id != skip).toList();
    final body = ref.watch(bodyPictureProvider);
    final plain = [if (without != null) (null, without!), if (bare != null) ('', bare!)];
    return SizedBox(
      height: 60 + MediaQuery.textScalerOf(context).scale(15),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemExtent: 74,
        itemCount: plain.length + all.length,
        itemBuilder: (context, i) {
          final c = i < plain.length ? null : all[i - plain.length];
          final id = c?.id ?? (i < plain.length ? plain[i].$1 : null);
          final name = c?.name ?? plain[i].$2;
          final on = id == chosen;
          return Tap(
            label: name,
            selected: on,
            round: 14,
            tip: false,
            onTap: () => onTap(id),
            child: Column(
              children: [
                AnimatedContainer(
                  duration: pace(context, 160),
                  width: 68,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: on ? p.accentSoft : p.ink.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: on ? p.accent : p.ink.withValues(alpha: 0), width: 1.5),
                  ),
                  child: c == null ? Icon(id == null ? Ph.prohibit : Ph.eye, size: 20, color: p.inkSoft) : body(c, 48),
                ),
                const SizedBox(height: 4),
                YfText(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.small.copyWith(color: on ? p.accentText : p.inkSoft),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Chooses an older photo, whose edges then lie over the live picture.
class LinesPanel extends ConsumerWidget {
  const LinesPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final roll = ref.watch(rollProvider).where((s) => s.seen > 0 && !s.isFilm).take(60).toList();
    final said = ref.setting(linesSetting);
    final much = ((said['much'] as num?) ?? 0.8).toDouble();
    if (roll.isEmpty) {
      return YfText(
        'Take a photo first. Its lines help you to take it again.',
        style: YfType.body.copyWith(color: p.ink),
      );
    }
    void put(String? id, [double? to]) =>
        ref.remember(linesSetting, id == null ? const {} : {'shot': id, 'much': to ?? much});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText('Choose the photo you want to take again.', style: YfType.caption.copyWith(color: p.inkSoft)),
        const SizedBox(height: 8),
        SizedBox(
          height: 64,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemExtent: 68,
            itemCount: roll.length + 1,
            itemBuilder: (context, i) {
              final s = i == 0 ? null : roll[i - 1];
              final on = said['shot'] == s?.id;
              return Tap(
                label: s == null ? 'No lines' : 'Photo $i',
                selected: on,
                round: 14,
                tip: false,
                onTap: () => put(s?.id),
                child: Container(
                  width: 62,
                  height: 62,
                  clipBehavior: Clip.antiAlias,
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: on ? p.accent : p.ink.withValues(alpha: 0.12), width: on ? 2 : 1),
                  ),
                  decoration: BoxDecoration(
                    color: p.ink.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: s == null
                      ? Icon(Ph.prohibit, size: 20, color: p.inkSoft)
                      : Image.file(File(s.viewPath), cacheWidth: 200, fit: BoxFit.cover),
                ),
              );
            },
          ),
        ),
        if (said['shot'] case final String id)
          Rail(label: 'How clear', value: much, usual: 0.8, min: 0.2, onChanged: (v) => put(id, v)),
      ],
    );
  }
}

/// The panel of a tool, with the way back to the others.
class ToolPanel extends ConsumerWidget {
  const ToolPanel(this.tool, {super.key});
  final PanelTool tool;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Tap(
              label: 'All controls',
              onTap: () => ref.read(openToolProvider.notifier).open('flash'),
              child: Icon(Ph.caretLeft, size: 20, color: p.ink),
            ),
            Expanded(
              child: YfText(tool.name, style: YfType.title.copyWith(color: p.ink)),
            ),
          ],
        ),
        tool.panel(),
      ],
    );
  }
}
