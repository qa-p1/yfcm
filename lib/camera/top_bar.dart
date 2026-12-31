import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/long.dart';
import '../core/looks.dart';
import '../core/modes.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';
import 'modes/long.dart';
import 'more_tools.dart';
import 'tools.dart';

/// Small controls at the sides, and in the middle what is not as usual. Holding it lets people choose the controls.
class TopBar extends ConsumerWidget {
  const TopBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final s = ref.watch(shooterProvider.select((s) => (side: s.side, lenses: s.lenses, turned: s.capture.turned)));
    final now = ref.read(shooterProvider);
    final mine = [for (final id in settings.pick(topBarSetting)) ?toolOf(id)].where((t) => t.here(now)).toList();
    final half = (mine.length / 2).ceil();
    Widget button(Tool t) => Tap(
      label: t.name,
      value: t.says(settings),
      onTap: () => t.next(ref),
      onHold: () => chooseTopBar(context),
      child: SizedBox.square(
        dimension: 44,
        child: Turned(
          quarters: s.turned,
          child: Icon(
            t.icon(t.at(settings)),
            size: 23,
            color: t.differs(settings) ? CameraColours.lamp : CameraColours.ink,
          ),
        ),
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => chooseTopBar(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            ?ref.watch(deskButtonProvider),
            for (final t in mine.take(half)) button(t),
            const Expanded(child: _State()),
            for (final t in mine.skip(half)) button(t),
          ],
        ),
      ),
    );
  }
}

/// The state of the shot in the middle: only what differs from normal.
class _State extends ConsumerWidget {
  const _State();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final s = ref.watch(
      shooterProvider.select((s) => (dark: s.capture.dark, hot: s.capture.hot, ev: s.ev, runs: s.capture.runs)),
    );
    final second = ref.watch(secondProvider)?.camera.name;
    final name = [?ref.watch(chosenProvider)?.name, ?second].join(' + ');
    final timer = settings.pick(timerSetting).toInt();
    final shape = settings.pick(shapeSetting);
    final photo = ref.watch(modeProvider.select((m) => m.id == photoMode.id));
    // It can be switched off here, and then it stays to be switched on again.
    final night = s.dark && s.runs && photo && (ref.watch(nightProvider) > 0 || !settings.pick(nightSetting));
    final words = [
      // When it is only dim, the merged photo of the system is night enough.
      if (s.dark && s.runs && photo && !night) 'night',
      if (shape != 'camera') shape,
      if (timer > 0) '$timer s',
      if (s.ev.abs() >= 0.05) '${s.ev > 0 ? '+' : '−'}${s.ev.abs().toStringAsFixed(1)}',
      if (s.hot) 'warm',
    ];
    return Semantics(
      container: true,
      liveRegion: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            AnimatedSwitcher(
              duration: pace(context, 200),
              child: Text(
                name,
                key: ValueKey(name),
                style: YfType.strong.copyWith(color: CameraColours.ink),
              ),
            ),
            if (night) const NightWord(),
            for (final w in words) Text(w, style: YfType.caption.copyWith(color: CameraColours.lamp)),
          ],
        ),
      ),
    );
  }
}

/// A sheet to choose up to five controls for the top bar.
Future<void> chooseTopBar(BuildContext context) => showYfSheet<void>(
  context,
  builder: (context) => Consumer(
    builder: (context, ref, _) {
      final now = ref.setting(topBarSetting);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Top bar', style: YfType.heading.copyWith(color: context.yf.ink)),
          const SizedBox(height: 4),
          Text('Up to five controls, one tap away.', style: YfType.body.copyWith(color: context.yf.inkSoft)),
          const SizedBox(height: 12),
          for (final t in tools)
            if (t is! PanelTool)
              YfSwitchRow(
                icon: t.icon(t.choices.keys.last),
                title: t.name,
                value: now.contains(t.id),
                onChanged: now.contains(t.id) || now.length < 5
                    ? (on) => ref.remember(topBarSetting, [
                        for (final id in now)
                          if (id != t.id) id,
                        if (on) t.id,
                      ])
                    : null,
              ),
          const SizedBox(height: 8),
          YfQuietButton(
            label: 'Numbers of this camera',
            onTap: () {
              Navigator.pop(context);
              unawaited(GoRouter.of(context).push('/numbers'));
            },
          ),
        ],
      );
    },
  ),
);
