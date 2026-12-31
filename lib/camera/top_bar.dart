import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/long.dart';
import '../core/looks.dart';
import '../core/modes.dart';
import '../core/capture/capture.dart';
import '../core/pro/by_hand.dart';
import '../core/pro/steady.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';
import 'modes/long.dart';
import 'more_tools.dart';
import 'tools.dart';

/// Whether a way to shoot makes films, so that its own controls stand in the bar.
bool films(ShootMode m) => const {'video', 'film', 'slow', 'lapse', 'stop', 'cinema'}.contains(m.id);

/// Small controls at the sides, and in the middle what is not as usual. Holding it lets people choose the controls.
class TopBar extends ConsumerWidget {
  const TopBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final s = ref.watch(shooterProvider.select((s) => (side: s.side, lenses: s.lenses, turned: s.capture.turned)));
    final now = ref.read(shooterProvider);
    final film = ref.watch(modeProvider.select(films));
    final mine = [for (final id in settings.pick(film ? filmBarSetting : topBarSetting)) ?toolOf(id)]
        .where((t) => t.here(now))
        .toList();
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
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: YfWords.of('Buttons at the top'),
      hint: YfWords.of('Hold to choose them'),
      onLongPress: () => chooseTopBar(context),
      child: GestureDetector(
        excludeFromSemantics: true,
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
      shooterProvider.select(
        (s) => (
          dark: s.capture.dark,
          hot: s.capture.hot,
          ev: s.ev,
          runs: s.capture.runs,
          guarded: s.guarded,
          near: s.capture.pro.closeUp,
        ),
      ),
    );
    final second = ref.watch(secondProvider)?.camera.name;
    final name = [?ref.watch(chosenProvider)?.name, ?second].join(' + ');
    final timer = settings.pick(timerSetting).toInt();
    final shape = settings.pick(shapeSetting) == 'own'
        ? settings.pick(ownShape).join(':')
        : settings.pick(shapeSetting);
    final kind = ref.watch(askProvider.select((a) => a.kind.name));
    final hand = ref.watch(byHandProvider) != const ProAsk();
    final photo = ref.watch(modeProvider.select((m) => m.id == photoMode.id));
    // It can be switched off here, and then it stays to be switched on again.
    final night = s.dark && s.runs && photo && (ref.watch(nightProvider) > 0 || !settings.pick(nightSetting));
    final words = [
      // When it is only dim, the merged photo of the system is night enough.
      if (s.dark && s.runs && photo && !night) 'night',
      if (shape != 'camera') shape,
      if (timer > 0) '$timer s',
      if (kind == 'natural' || kind == 'max') kind,
      if (hand) 'by hand',
      if (s.guarded <= -0.1) 'white ${evWords(s.guarded)}',
      if (s.near) 'close up',
      if (ref.watch(calmingProvider)) 'hold still',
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
            for (final w in words) YfText(w, style: YfType.caption.copyWith(color: CameraColours.lamp)),
          ],
        ),
      ),
    );
  }
}

/// A sheet to choose up to five controls for the top bar, apart for photos and for films.
Future<void> chooseTopBar(BuildContext context) => showYfSheet<void>(context, builder: (context) => const _ChooseBar());

class _ChooseBar extends ConsumerStatefulWidget {
  const _ChooseBar();

  @override
  ConsumerState<_ChooseBar> createState() => _ChooseBarState();
}

class _ChooseBarState extends ConsumerState<_ChooseBar> {
  late bool _film = films(ref.read(modeProvider));

  @override
  Widget build(BuildContext context) {
    final setting = _film ? filmBarSetting : topBarSetting;
    final now = [...ref.setting(setting)], p = context.yf;
    final hasFilm = ref.watch(modesHereProvider).any(films);
    final here = ref.watch(shooterProvider.select((s) => (s.side, s.lenses)));
    final shooting = ref.read(shooterProvider);
    // Before a camera was seen, everything can be chosen.
    final all = [
      for (final t in tools)
        if (t is! PanelTool && (here.$2.isEmpty || t.here(shooting))) t,
    ];
    void put(List<Object?> to) => ref.remember(setting, to);
    final chosen = [for (final id in now) ?all.where((t) => t.id == id).firstOrNull];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        YfText('Top bar', style: YfType.heading.copyWith(color: p.ink)),
        const SizedBox(height: 4),
        YfText('Up to five controls, one tap away.', style: YfType.body.copyWith(color: p.inkSoft)),
        const SizedBox(height: 12),
        if (hasFilm) ...[
          YfSegmented(
            values: const [false, true],
            labels: const ['Photo', 'Film'],
            value: _film,
            onChanged: (film) => setState(() => _film = film),
          ),
          const SizedBox(height: 12),
        ],
        // In the order of the bar. The arrows change it.
        for (final (i, t) in chosen.indexed)
          Row(
            children: [
              Expanded(
                child: YfSwitchRow(
                  icon: t.icon(t.choices.keys.last),
                  title: t.name,
                  value: true,
                  onChanged: (_) => put([...now]..remove(t.id)),
                ),
              ),
              if (chosen.length > 1)
                Tap(
                  label: i == 0 ? '${t.name} to the end' : '${t.name} further to the left',
                  onTap: () {
                    final to = [for (final c in chosen) c.id]..removeAt(i);
                    put(to..insert(i == 0 ? to.length : i - 1, t.id));
                  },
                  child: Icon(i == 0 ? Ph.arrowLineDown : Ph.arrowUp, size: 18, color: p.inkSoft),
                ),
            ],
          ),
        for (final t in all)
          if (!now.contains(t.id))
            YfSwitchRow(
              icon: t.icon(t.choices.keys.last),
              title: t.name,
              value: false,
              onChanged: chosen.length < 5 ? (_) => put([for (final c in chosen) c.id, t.id]) : null,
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
  }
}
