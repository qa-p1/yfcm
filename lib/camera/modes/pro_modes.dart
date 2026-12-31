import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/modes.dart';
import '../../core/pro/interval.dart';
import '../../core/pro/rows.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';
import 'over.dart';
import 'panels.dart';

/// The modes for a row of pictures and for photos by the clock.
final proModes = <ShootMode>[
  ShootMode(
    id: 'bracket',
    name: 'bracket',
    icon: Ph.stackSimple,
    press: takeRow,
    says: (run) => 'Take a row of pictures',
    panel: (_) => const BracketPanel(),
    over: (_) => const _BracketOver(),
    here: (s) => s.canLight || s.can.focus,
  ),
  ShootMode(
    id: 'interval',
    name: 'interval',
    icon: Ph.clockCountdown,
    press: pressInterval,
    leave: leaveInterval,
    says: (run) => run.busy ? 'Stop' : 'Take photos by the clock',
    panel: (_) => const IntervalPanel(),
    over: (_) => const _IntervalOver(),
  ),
];

class BracketPanel extends ConsumerWidget {
  const BracketPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(runProvider).busy) return const SizedBox();
    final can = ref.watch(shooterProvider.select((s) => (light: s.canLight, focus: s.can.focus)));
    final focus = can.focus && (ref.setting(rowWhat) == 'focus' || !can.light);
    final joins = ref.setting(rowJoins);
    Widget number(Setting<num> s, num n, String word, String label) =>
        ModeWord(word, label: label, on: ref.setting(s) == n, onTap: () => ref.remember(s, n));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (focus) const _Distances(),
        ModeBar(
          last: [
            const ModeLine(),
            ModeWord(
              'Join',
              label: joins ? 'All become one photo' : 'Each stays a photo of its own',
              icon: joins ? Ph.intersect : Ph.images,
              on: joins,
              onTap: () {
                ref.remember(rowJoins, !joins);
                showYfToast(context, joins ? 'Each stays a photo of its own.' : 'All become one photo.');
              },
            ),
          ],
          children: [
            if (can.light && can.focus) ...[
              ModeWord(
                'Light',
                label: 'A row of light',
                icon: Ph.sun,
                on: !focus,
                onTap: () => ref.remember(rowWhat, 'light'),
              ),
              ModeWord(
                'Focus',
                label: 'A row of distances',
                icon: Ph.target,
                on: focus,
                onTap: () => ref.remember(rowWhat, 'focus'),
              ),
              const ModeLine(),
            ],
            if (focus)
              for (final n in const [5, 8, 12, 20]) number(focusCount, n, '$n', '$n pictures')
            else ...[
              for (final n in const [3, 5, 7]) number(rowCount, n, '$n', '$n pictures'),
              const ModeLine(),
              for (final (n, word) in const [(1 / 3, '⅓'), (0.5, '½'), (1, '1'), (2, '2')])
                number(rowStep, n, word, '$word steps of light apart'),
            ],
          ],
        ),
      ],
    );
  }
}

/// Where a row of distances begins and ends.
class _Distances extends ConsumerWidget {
  const _Distances();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final from = ref.setting(focusFrom).toDouble(), to = ref.setting(focusTo).toDouble();
    final now = ref.watch(shooterProvider.select((s) => s.capture.pro.focus)) ?? 0.5;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Glass(
        radius: 18,
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SliderTheme(
                data: SliderThemeData(
                  activeTrackColor: CameraColours.lamp,
                  inactiveTrackColor: CameraColours.line,
                  thumbColor: CameraColours.ink,
                  overlayColor: CameraColours.shade,
                  trackHeight: 3,
                  showValueIndicator: ShowValueIndicator.never,
                ),
                child: RangeSlider(
                  values: RangeValues(1 - max(from, to), 1 - min(from, to)),
                  labels: const RangeLabels('near end', 'far end'),
                  onChanged: (v) {
                    if (v.end - v.start < 0.05) return;
                    ref
                      ..remember(focusFrom, 1 - v.start)
                      ..remember(focusTo, 1 - v.end);
                  },
                ),
              ),
              Row(
                children: [
                  YfText('Near', style: YfType.small.copyWith(color: CameraColours.inkSoft)),
                  const Spacer(),
                  Tap(
                    label: 'Begin where the lens stands now',
                    tip: false,
                    round: 12,
                    onTap: () => ref.remember(focusFrom, max(now, to + 0.05).clamp(0.0, 1.0)),
                    child: YfText('Begin here', style: YfType.small.copyWith(color: CameraColours.lamp)),
                  ),
                  const SizedBox(width: 14),
                  Tap(
                    label: 'End where the lens stands now',
                    tip: false,
                    round: 12,
                    onTap: () => ref.remember(focusTo, min(now, from - 0.05).clamp(0.0, 1.0)),
                    child: YfText('End here', style: YfType.small.copyWith(color: CameraColours.lamp)),
                  ),
                  const Spacer(),
                  YfText('Far', style: YfType.small.copyWith(color: CameraColours.inkSoft)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BracketOver extends ConsumerWidget {
  const _BracketOver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final run = ref.watch(runProvider);
    if (!run.busy) return const SizedBox();
    return Align(
      alignment: const Alignment(0, -0.86),
      child: Hint(run.have == 0 ? 'Hold still' : '${run.have} of ${run.want}. Hold still', lit: true),
    );
  }
}

const _paces = {
  1: '1 s',
  2: '2 s',
  5: '5 s',
  10: '10 s',
  30: '30 s',
  60: '1 min',
  300: '5 min',
  900: '15 min',
  3600: '1 h',
};

String clockWords(int minutes) => '${'${minutes ~/ 60}'.padLeft(2, '0')}:${'${minutes % 60}'.padLeft(2, '0')}';

class IntervalPanel extends ConsumerWidget {
  const IntervalPanel({super.key});

  Future<void> _start(BuildContext context, WidgetRef ref) async {
    final now = TimeOfDay.now(), was = ref.read(settingsProvider).pick(intervalStart).toInt();
    if (was >= 0) return ref.remember(intervalStart, -1);
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: (now.hour + 1) % 24, minute: 0),
      helpText: 'The first photo',
    );
    if (t != null && context.mounted) ref.remember(intervalStart, t.hour * 60 + t.minute);
  }

  Future<void> _own(BuildContext context, WidgetRef ref) async {
    final got = await showYfSheet<num>(
      context,
      builder: (_) => _OwnPace(now: ref.read(settingsProvider).pick(intervalEvery)),
    );
    if (got != null && context.mounted) ref.remember(intervalEvery, got);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final every = ref.setting(intervalEvery), count = ref.setting(intervalCount).toInt();
    final start = ref.setting(intervalStart).toInt(), dim = ref.setting(intervalDim);
    if (ref.watch(intervalProvider.select((i) => i.on))) return const SizedBox();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ModeBar(
          children: [
            for (final e in _paces.entries)
              ModeWord(
                e.value,
                label: 'A photo every ${e.value}',
                on: every == e.key,
                onTap: () => ref.remember(intervalEvery, e.key),
              ),
            ModeWord(
              _paces.containsKey(every) ? 'Other' : paceWords(every),
              label: 'Another time between photos',
              on: !_paces.containsKey(every),
              onTap: () => unawaited(_own(context, ref)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ModeBar(
          children: [
            for (final n in const [0, 10, 30, 100, 300])
              ModeWord(
                n == 0 ? '∞' : '$n',
                label: n == 0 ? 'Until it is stopped' : '$n photos',
                on: count == n,
                onTap: () => ref.remember(intervalCount, n),
              ),
            const ModeLine(),
            ModeWord(
              start < 0 ? 'Now' : 'At ${clockWords(start)}',
              label: start < 0 ? 'Begins at once. Set a time' : 'Begins at ${clockWords(start)}. Begin at once',
              on: start >= 0,
              onTap: () => unawaited(_start(context, ref)),
            ),
            ModeWord(
              'Dark',
              label: dim ? 'The screen goes dark' : 'The screen stays light',
              icon: Ph.moon,
              on: dim,
              onTap: () => ref.remember(intervalDim, !dim),
            ),
          ],
        ),
      ],
    );
  }
}

String paceWords(num seconds) {
  final s = seconds.round();
  if (s >= 3600) return '1 h';
  if (s % 60 == 0) return '${s ~/ 60} min';
  return s > 60 ? '${s ~/ 60} min ${s % 60} s' : '$s s';
}

/// Any time between two photos, from a second to an hour.
class _OwnPace extends StatefulWidget {
  const _OwnPace({required this.now});
  final num now;

  @override
  State<_OwnPace> createState() => _OwnPaceState();
}

class _OwnPaceState extends State<_OwnPace> {
  late int _minutes = widget.now.round() ~/ 60;
  late int _seconds = widget.now.round() % 60;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    Widget row(String name, int v, int most, ValueChanged<int> on) => Row(
      children: [
        Expanded(
          child: YfText(name, style: YfType.body.copyWith(color: p.ink)),
        ),
        Tap(
          label: 'Fewer $name',
          onTap: v > 0 ? () => on(v - 1) : null,
          child: Icon(Ph.minus, size: 20, color: p.ink),
        ),
        SizedBox(
          width: 56,
          child: YfText(
            '$v',
            textAlign: TextAlign.center,
            style: YfType.title.copyWith(color: p.ink),
          ),
        ),
        Tap(
          label: 'More $name',
          onTap: v < most ? () => on(v + 1) : null,
          child: Icon(Ph.plus, size: 20, color: p.ink),
        ),
      ],
    );
    final all = (_minutes * 60 + _seconds).clamp(1, 3600);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText('Time between photos', style: YfType.heading.copyWith(color: p.ink)),
        const SizedBox(height: 8),
        row('minutes', _minutes, 60, (v) => setState(() => _minutes = v)),
        row('seconds', _seconds, 59, (v) => setState(() => _seconds = v)),
        const SizedBox(height: 12),
        YfPrimaryButton(label: 'Every ${paceWords(all)}', onTap: () => Navigator.pop(context, all)),
      ],
    );
  }
}

class _IntervalOver extends ConsumerWidget {
  const _IntervalOver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(intervalProvider);
    if (!now.on) return const SizedBox();
    return Align(alignment: const Alignment(0, -0.86), child: Hint(intervalWords(now)));
  }
}

/// `12 photos. Next in 0:07`
String intervalWords(IntervalNow now, {DateTime? at}) {
  final wait = now.next!.difference(at ?? DateTime.now());
  final s = max(0, (wait.inMilliseconds / 1000).ceil());
  final time = s >= 3600
      ? '${s ~/ 3600}:${'${s ~/ 60 % 60}'.padLeft(2, '0')}:${'${s % 60}'.padLeft(2, '0')}'
      : '${s ~/ 60}:${'${s % 60}'.padLeft(2, '0')}';
  return now.have == 0 ? 'First photo in $time' : '${now.have} ${now.have == 1 ? 'photo' : 'photos'}. Next in $time';
}

/// The dark screen of an interval. It says how far it is, very dimly, and never in one place for long.
class DarkCover extends ConsumerWidget {
  const DarkCover({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(intervalProvider);
    // The words follow the clock.
    if (now.dark) ref.watch(runProvider);
    return IgnorePointer(
      ignoring: !now.dark,
      child: AnimatedOpacity(
        opacity: now.dark ? 1 : 0,
        duration: pace(context, 700),
        child: !now.on
            ? const SizedBox()
            : Semantics(
                button: true,
                label: YfWords.of('${intervalWords(now)}. Show the picture'),
                excludeSemantics: true,
                onTap: ref.read(intervalProvider.notifier).wake,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: ref.read(intervalProvider.notifier).wake,
                  // It lies over the page, where words have no ground of their own.
                  child: Material(
                    color: CameraColours.ground,
                    child: AnimatedAlign(
                      duration: const Duration(seconds: 2),
                      alignment: Alignment(
                        sin(DateTime.now().minute * 1.7) * 0.5,
                        cos(DateTime.now().minute * 1.1) * 0.6,
                      ),
                      child: YfText(
                        intervalWords(now),
                        style: YfType.body.copyWith(color: CameraColours.ink.withValues(alpha: 0.28)),
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
