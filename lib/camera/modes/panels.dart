import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/modes.dart';
import '../../core/settings.dart';
import '../../core/shots.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/shot_picker.dart';
import '../colours.dart';
import 'growing.dart';
import 'sweeping.dart';

/// The few controls of a mode in one glass row. It goes on to the side when there is not enough room.
class ModeBar extends StatelessWidget {
  const ModeBar({super.key, required this.children, this.last = const []});
  final List<Widget> children;

  /// What always stays in view at the right end.
  final List<Widget> last;

  @override
  Widget build(BuildContext context) => Glass(
    radius: 22,
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
        ...last,
      ],
    ),
  );
}

/// One word of a row, lit when it is chosen.
class ModeWord extends StatelessWidget {
  const ModeWord(this.word, {super.key, required this.label, required this.on, required this.onTap, this.icon});
  final String word;
  final String label;
  final bool on;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Tap(
    label: label,
    selected: on,
    round: 14,
    tip: false,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: icon == null
          ? YfText(word, style: YfType.strong.copyWith(color: on ? CameraColours.lamp : CameraColours.ink))
          : Icon(icon, size: 20, color: on ? CameraColours.lamp : CameraColours.ink),
    ),
  );
}

class ModeLine extends StatelessWidget {
  const ModeLine({super.key});
  @override
  Widget build(BuildContext context) =>
      Container(width: 1, height: 20, margin: const EdgeInsets.symmetric(horizontal: 4), color: CameraColours.line);
}

/// What stands there while a shot is growing: how many there are, enough, and not this one.
class _Grows extends ConsumerWidget {
  const _Grows({this.more = const []});
  final List<Widget> more;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final run = ref.watch(runProvider);
    final growing = ref.read(growingProvider.notifier);
    return ModeBar(
      last: [
        const ModeLine(),
        ModeWord(
          'Throw away',
          label: 'Throw this one away',
          icon: Ph.trash,
          on: false,
          onTap: () => unawaited(growing.drop()),
        ),
        ModeWord(
          'Done',
          label: 'Done, keep it as it is',
          icon: Ph.check,
          on: true,
          onTap: () => unawaited(growing.finish()),
        ),
      ],
      children: [
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: YfText('${run.have} of ${run.want}', style: YfType.strong.copyWith(color: CameraColours.ink)),
          ),
        ),
        ...more,
      ],
    );
  }
}

class DoublePanel extends ConsumerWidget {
  const DoublePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final way = ref.setting(doubleWay);
    final count = ref.setting(doubleCount).toInt();
    final growing = ref.read(growingProvider.notifier);
    final words = [
      for (final w in ways.entries)
        ModeWord(w.value, label: 'Mix, ${w.value}', on: way == w.key, onTap: () => growing.way(w.key)),
    ];
    if (ref.watch(runProvider).on) return _Grows(more: [const ModeLine(), ...words]);
    return ModeBar(
      children: [
        ModeWord(
          'From a photo',
          label: 'Begin with a photo',
          icon: Ph.imagesSquare,
          on: false,
          onTap: () => unawaited(_first(context, ref)),
        ),
        const ModeLine(),
        for (var n = 2; n <= 9; n++)
          ModeWord('$n', label: '$n exposures', on: count == n, onTap: () => ref.remember(doubleCount, n)),
        const ModeLine(),
        ...words,
      ],
    );
  }

  Future<void> _first(BuildContext context, WidgetRef ref) async {
    final growing = ref.read(growingProvider.notifier);
    final List<Shot> got = await pickShots(context, title: 'The first exposure', most: 1);
    if (got.isNotEmpty) await growing.beginWith(got.first);
  }
}

class ClonePanel extends ConsumerWidget {
  const ClonePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(runProvider).on) return const _Grows();
    final count = ref.setting(cloneCount).toInt();
    return ModeBar(
      children: [
        for (var n = 2; n <= 6; n++)
          ModeWord('$n', label: '$n times', on: count == n, onTap: () => ref.remember(cloneCount, n)),
      ],
    );
  }
}

class HalfPanel extends ConsumerWidget {
  const HalfPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(runProvider).on ? const _Grows() : const SizedBox.shrink();
}

class FourPanel extends ConsumerWidget {
  const FourPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final run = ref.watch(runProvider);
    if (run.on) {
      return ModeBar(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: YfText('${run.have} of ${run.want}', style: YfType.strong.copyWith(color: CameraColours.ink)),
          ),
        ],
      );
    }
    final across = ref.setting(fourAcross).toInt(), seconds = ref.setting(fourSeconds);
    return ModeBar(
      children: [
        for (final n in const [2, 3])
          ModeWord('${n * n}', label: '${n * n} pictures', on: across == n, onTap: () => ref.remember(fourAcross, n)),
        const ModeLine(),
        for (final s in const [1, 2, 4, 10])
          ModeWord('$s s', label: 'In $s seconds', on: seconds == s, onTap: () => ref.remember(fourSeconds, s)),
      ],
    );
  }
}

class WigglePanel extends ConsumerWidget {
  const WigglePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(runProvider).on) return const SizedBox.shrink();
    final n = ref.setting(wiggleViews);
    return ModeBar(
      children: [
        for (final v in const [3, 4])
          ModeWord('$v views', label: '$v views', on: n == v, onTap: () => ref.remember(wiggleViews, v)),
      ],
    );
  }
}

class WidePanel extends ConsumerWidget {
  const WidePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(runProvider).on) return const SizedBox.shrink();
    final up = ref.setting(wideUp);
    return ModeBar(
      children: [
        ModeWord(
          'To the side',
          label: 'To the side',
          icon: Ph.arrowsHorizontal,
          on: !up,
          onTap: () => ref.remember(wideUp, false),
        ),
        ModeWord('Upwards', label: 'Upwards', icon: Ph.arrowsVertical, on: up, onTap: () => ref.remember(wideUp, true)),
      ],
    );
  }
}

class SlitPanel extends ConsumerWidget {
  const SlitPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(runProvider).on) return const SizedBox.shrink();
    final kind = ref.setting(slitKind), down = ref.setting(slitDown), seconds = ref.setting(slitSeconds);
    return ModeBar(
      children: [
        ModeWord(
          'Line',
          label: 'A line runs over the picture',
          on: kind == 'line',
          onTap: () => ref.remember(slitKind, 'line'),
        ),
        ModeWord(
          'Slit',
          label: 'A slit stands still, and time goes by',
          on: kind == 'slit',
          onTap: () => ref.remember(slitKind, 'slit'),
        ),
        const ModeLine(),
        ModeWord('Across', label: 'Across', icon: Ph.arrowRight, on: !down, onTap: () => ref.remember(slitDown, false)),
        ModeWord('Down', label: 'Down', icon: Ph.arrowDown, on: down, onTap: () => ref.remember(slitDown, true)),
        const ModeLine(),
        for (final s in const [4, 8, 15, 30])
          ModeWord('$s s', label: '$s seconds', on: seconds == s, onTap: () => ref.remember(slitSeconds, s)),
      ],
    );
  }
}
