import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/sight.dart' as rust;
import '../core/keys.dart';
import '../core/paper.dart';
import '../core/rust.dart';
import '../core/seen.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'actions.dart';
import 'doubles.dart';
import 'photo.dart';

/// How soft the edges of a photo are before it counts as blurred. The engine knows.
final blurLimitProvider = FutureProvider<double>((ref) async {
  await Rust.loaded();
  return rust.sightBlurred();
});

/// Doubles and blurred photos. yfcm only suggests: what goes is what the person leaves ticked, into the bin.
class SamePage extends ConsumerStatefulWidget {
  const SamePage({super.key});

  @override
  ConsumerState<SamePage> createState() => _SamePageState();
}

class _SamePageState extends ConsumerState<SamePage> {
  late final SeenKeeper _keeper = ref.read(seenProvider.notifier);

  /// What the person said about a photo, against or for the suggestion.
  final _said = <String, bool>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_keeper.ask()));
  }

  @override
  void dispose() {
    _keeper.enough();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final roll = ref.watch(rollProvider);
    final seen = ref.watch(seenProvider);
    final limit = ref.watch(blurLimitProvider).value ?? double.infinity;
    final groups = doubles(roll, seen.all);
    final inGroups = {for (final g in groups) ...g.map((s) => s.id)};
    final soft = [
      for (final s in blurred(roll, seen.all, limit))
        if (!inGroups.contains(s.id)) s,
    ];
    // Of doubles all but the first are suggested, never one with a heart. A blurred photo may be meant that way, so it
    // is only shown.
    final suggested = {
      for (final g in groups)
        for (final s in g.skip(1))
          if (!s.heart) s.id,
    };
    bool on(Shot s) => _said[s.id] ?? suggested.contains(s.id);
    final go = [
      for (final s in roll)
        if ((inGroups.contains(s.id) || soft.contains(s)) && on(s)) s,
    ];
    Widget cell(Shot s, double size, {bool best = false}) => _Choice(
      s,
      size: size,
      on: on(s),
      best: best,
      onTap: () => setState(() => _said[s.id] = !on(s)),
      onLook: () => unawaited(context.push('/roll/${s.id}', extra: [s.id])),
    );
    final nothing = groups.isEmpty && soft.isEmpty;
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'Doubles and blurred',
        maxWidth: 860,
        bottom: nothing
            ? null
            : YfPrimaryButton(
                label: go.isEmpty ? 'Nothing is ticked' : 'Put ${counted(go.length, 'photo')} into the bin',
                icon: Ph.trash,
                onTap: go.isEmpty
                    ? null
                    : () {
                        unawaited(RollActions(context, ref).delete(go));
                        setState(_said.clear);
                      },
              ),
        children: [
          if (seen.left > 0)
            Semantics(
              liveRegion: true,
              child: Text(
                'Looking at ${counted(seen.left, 'photo')} for the first time',
                style: YfType.caption.copyWith(color: p.inkSoft),
              ),
            ),
          if (nothing && seen.left == 0)
            const Padding(
              padding: EdgeInsets.only(top: 80),
              child: YfEmpty(
                icon: Ph.checks,
                title: 'Nothing to clear up',
                detail: 'No two photos are the same, and none is blurred.',
              ),
            ),
          if (groups.isNotEmpty) ...[
            YfSection('Nearly the same', note: '${groups.length}'),
            Text('The sharpest one stays. Tap to change what goes.', style: YfType.caption.copyWith(color: p.inkSoft)),
            for (final g in groups)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(spacing: 6, children: [for (final (i, s) in g.indexed) cell(s, 150, best: i == 0)]),
              ),
          ],
          if (soft.isNotEmpty) ...[
            YfSection('Blurred', note: '${soft.length}'),
            Text(
              'Nothing in them is sharp. Maybe you like them that way.',
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
            LayoutBuilder(
              builder: (context, box) {
                final n = (box.maxWidth / 130).floor().clamp(2, 6), size = (box.maxWidth - 6 * (n - 1)) / n;
                return Wrap(spacing: 6, runSpacing: 6, children: [for (final s in soft) cell(s, size)]);
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice(
    this.shot, {
    required this.size,
    required this.on,
    required this.best,
    required this.onTap,
    required this.onLook,
  });
  final Shot shot;
  final double size;
  final bool on;
  final bool best;
  final VoidCallback onTap;
  final VoidCallback onLook;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Tap(
            label: 'Photo from ${dayWords(shot.taken)}, ${timeWords(shot.taken)}${best ? ', the sharpest' : ''}',
            value: on ? 'Goes into the bin' : 'Stays',
            round: 14,
            tip: false,
            onTap: onTap,
            child: AnimatedOpacity(
              duration: pace(context, 160),
              opacity: on ? 0.45 : 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox.square(
                  dimension: size,
                  child: SmallPhoto(shot, size: size),
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: on
                    ? Icon(PhFill.trash, size: 22, color: p.accent)
                    : Icon(best ? PhFill.star : PhFill.checkCircle, size: 22, color: Paper.white),
              ),
            ),
          ),
          Align(
            alignment: Alignment.topRight,
            child: GlassButton(icon: Ph.arrowsOutSimple, label: 'Look at it', size: 44, onTap: onLook),
          ),
        ],
      ),
    );
  }
}
