import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/live.dart';
import '../core/look/editors.dart';
import '../core/look/extras.dart';
import '../core/look/frame_editor.dart';
import '../core/look/pieces.dart';
import '../core/look/stamp_editor.dart';
import '../core/looks.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';
import '../core/words.dart';
import 'colours.dart';
import 'more_tools.dart';
import 'pro/pro_tools.dart';
import 'tools.dart';

/// The glass panel over the lower part of the page. The picture stays visible above it.
class Controls extends ConsumerStatefulWidget {
  const Controls({super.key, required this.onClose});
  final VoidCallback onClose;

  @override
  ConsumerState<Controls> createState() => _ControlsState();
}

class _ControlsState extends ConsumerState<Controls> {
  late final Target _target = ref.read(targetProvider.notifier);

  @override
  void initState() {
    super.initState();
    _target;
  }

  @override
  void dispose() {
    // The finger is free again when the panel is gone.
    Future.microtask(_target.done);
    super.dispose();
  }

  Widget _button(Tool t, Tool open) {
    final settings = ref.read(settingsProvider), now = ref.read(shooterProvider), p = context.yf;
    return Column(
      children: [
        GlassButton(
          icon: t.icon(t.at(settings)),
          label: t.name,
          value: t.says(settings),
          quarters: now.capture.turned,
          on: t.id == open.id || t.differs(settings),
          onTap: () {
            ref.read(openToolProvider.notifier).open(t.id);
            // Two choices need no second tap.
            if (t.offered(now).length == 2 && t is! PartTool && t is! PanelTool) t.next(ref);
          },
        ),
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: YfText(
            t.differs(settings) ? t.says(settings) : t.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: YfType.small.copyWith(color: t.differs(settings) ? CameraColours.lamp : p.ink),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    ref.watch(shooterProvider.select((s) => (s.side, s.lenses, s.capture.runs)));
    final now = ref.read(shooterProvider);
    final here = [
      for (final t in tools)
        if (t.here(now)) t,
    ];
    final open = here.where((t) => t.id == ref.watch(openToolProvider)).firstOrNull ?? here.first;
    ref.watch(shooterProvider.select((s) => s.capture.turned));
    final p = context.yf;
    return GestureDetector(
      onVerticalDragEnd: (d) {
        if (d.velocity.pixelsPerSecond.dy > 200) widget.onClose();
      },
      child: Glass(
        radius: 28,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: ScrollConfiguration(
          // A mouse pulls the rows as a finger does.
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The way to all other settings stands beside the one that closes this.
                Row(
                  children: [
                    const SizedBox(width: 44),
                    Expanded(
                      child: Tap(
                        label: 'Close the controls',
                        onTap: widget.onClose,
                        child: Icon(Ph.caretDown, size: 20, color: p.inkSoft),
                      ),
                    ),
                    Tap(
                      label: 'Settings'.t,
                      onTap: () => unawaited(context.push('/settings')),
                      child: Icon(Ph.gearSix, size: 22, color: p.inkSoft),
                    ),
                  ],
                ),
                if (open is PartTool)
                  PartPanel(open)
                else if (open is PanelTool)
                  ToolPanel(open)
                else ...[
                  if (now.canLight) const _Light(),
                  const Row(
                    children: [
                      Expanded(child: _Strength()),
                      HoldBare(small: true),
                    ],
                  ),
                  const SizedBox(height: 8),
                  YfText(open.name, style: YfType.caption.copyWith(color: p.inkSoft)),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 6,
                      children: [
                        for (final c in open.offered(now).entries)
                          Tap(
                            label: '${open.name}, ${c.value}',
                            selected: open.at(settings) == c.key,
                            round: 14,
                            tip: false,
                            onTap: () => open.put(ref, c.key),
                            child: AnimatedContainer(
                              duration: pace(context, 160),
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              height: 44,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                color: open.at(settings) == c.key ? p.accent : p.ink.withValues(alpha: 0.08),
                              ),
                              child: YfText(
                                c.value,
                                style: YfType.strong.copyWith(color: open.at(settings) == c.key ? p.onAccent : p.ink),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (open.more case final more?) more(),
                  if (wordsOf(open, settings) ?? proWords(open, settings) case final words?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: YfText(words, style: YfType.caption.copyWith(color: p.inkSoft)),
                    ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, box) {
                      final columns = (box.maxWidth / 84).floor().clamp(3, 8);
                      final groups = <String, List<Tool>>{};
                      for (final t in here) {
                        (groups[t.group] ??= []).add(t);
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, g) in groups.entries.indexed) ...[
                            if (groups.length > 1)
                              Padding(
                                padding: EdgeInsets.only(top: i == 0 ? 0 : 14, bottom: 8),
                                child: Semantics(
                                  header: true,
                                  child: YfText(g.key, style: YfType.caption.copyWith(color: p.inkSoft)),
                                ),
                              ),
                            Wrap(
                              runSpacing: 8,
                              children: [
                                for (final t in g.value)
                                  SizedBox(width: box.maxWidth / columns, child: _button(t, open)),
                              ],
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The editor of one part, with the way back to the other controls.
class PartPanel extends ConsumerWidget {
  const PartPanel(this.tool, {super.key});
  final PartTool tool;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final c = ref.watch(chosenProvider);
    if (c == null) return const SizedBox();
    final all = Extras.of(ref.watch(settingsProvider));
    // The flash of a camera is on the picture only while the lamp is on.
    ref.watch(shooterProvider.select((s) => s.hasFlash));
    final waits = tool.extra == Extra.flash && !all.says(Extra.flash) && !ref.read(shooterProvider.notifier).flashes;
    final value = waits ? null : all.on(c, tool.extra);
    void put(Part? to) => tool.put(ref, to ?? (Usual.of(c, tool.extra) == null ? 'camera' : Extra.without));
    final live = ref.watch(shooterProvider.select((s) => s.live));
    Widget picture(BuildContext _) => live == null ? ColoredBox(color: p.line) : LiveView(live);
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
            if (all.says(tool.extra))
              Flexible(
                child: Tap(
                  label: 'As ${c.name} has it',
                  round: 14,
                  onTap: () {
                    tool.put(ref, 'camera');
                    ref.read(targetProvider.notifier).aim(null);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: YfText(
                      'Like ${c.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.strong.copyWith(color: p.accentText),
                    ),
                  ),
                ),
              ),
          ],
        ),
        switch (tool.extra) {
          Extra.glass => GlassEditor(value: value, onChanged: put),
          Extra.texture => TextureEditor(value: value, onChanged: put),
          Extra.flash => FlashEditor(value: value, onChanged: put),
          Extra.stamp => StampEditor(value: value, onChanged: put),
          Extra.frame => FrameEditor(
            value: value,
            onChanged: put,
            ratio: ref.watch(shooterProvider.select((s) => s.ratio)),
            picture: picture,
          ),
        },
      ],
    );
  }
}

class _Light extends ConsumerWidget {
  const _Light();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ev = ref.watch(shooterProvider.select((s) => s.ev));
    return Rail(
      label: 'Light',
      value: ev,
      min: -3,
      max: 3,
      says: (v) => v.abs() < 0.05 ? '0' : '${v > 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)}',
      onChanged: ref.read(shooterProvider.notifier).light,
    );
  }
}

/// How much of the camera's look is on the picture.
class _Strength extends ConsumerWidget {
  const _Strength();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(chosenProvider);
    if (c == null) return const SizedBox();
    final all = ref.setting(tweaks);
    final v = Tweak.of(ref.watch(settingsProvider), c.id).at('strength').clamp(0.0, 1.0);
    return Rail(
      label: 'Strength of ${c.name}',
      value: v,
      usual: 1,
      says: (v) => '${(v * 100).round()}%',
      onChanged: (to) => ref.remember(tweaks, {
        ...all,
        c.id: {...?(all[c.id] as Map<String, Object?>?), 'strength': (to * 100).round() / 100},
      }),
    );
  }
}
