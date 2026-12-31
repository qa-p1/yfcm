import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/paper.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'photo.dart';
import 'word.dart';
import 'word_page.dart' show capital;

/// Photos of this day in an earlier year.
@immutable
class Memory {
  const Memory(this.years, this.shots);
  final int years;
  final List<Shot> shots;

  String get words => years == 1 ? 'One year ago' : '$years years ago';
}

/// The last year that has photos of today, or of a day beside it. Only the newest year, so that it stays one quiet card.
Memory? memoryOf(List<Shot> shots, DateTime now) {
  final all = <int, List<Shot>>{};
  final today = DateTime.utc(now.year, now.month, now.day);
  for (final s in shots) {
    final years = now.year - s.taken.year;
    for (final n in [years - 1, years, years + 1]) {
      // On the first days of January the photos of last December are near too.
      if (n < 1) continue;
      final then = DateTime.utc(now.year - n, now.month, now.day);
      final day = DateTime.utc(s.taken.year, s.taken.month, s.taken.day);
      if (day.difference(then).inDays.abs() <= 1 && today.difference(day).inDays > 300) (all[n] ??= []).add(s);
    }
  }
  if (all.isEmpty) return null;
  final n = all.keys.reduce((a, b) => a < b ? a : b);
  return Memory(n, all[n]!);
}

/// The day on which the person put the card away. It comes back with the next day.
const _awaySetting = Setting('memoryAway', '');

String _day(DateTime t) => '${t.year}-${two(t.month)}-${two(t.day)}';

final memoryProvider = Provider<Memory?>((ref) {
  final now = DateTime.now();
  if (ref.watch(settingsProvider.select((s) => s.pick(_awaySetting))) == _day(now)) return null;
  return memoryOf([
    for (final s in ref.watch(rollProvider))
      if (s.seen > 0) s,
  ], now);
});

/// What the roll says about today, above the photos. Nothing of it ever sends a message.
class MomentCards extends ConsumerWidget {
  const MomentCards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memory = ref.watch(memoryProvider);
    final words = ref.setting(wordSetting) ? ref.watch(wordsProvider).value : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (words != null) _WordCard(wordOf(DateTime.now(), words)),
        if (memory != null) _MemoryCard(memory, onAway: () => ref.remember(_awaySetting, _day(DateTime.now()))),
      ],
    );
  }
}

/// The word of today and the photo for it. Without a photo it does not ask for one.
class _WordCard extends ConsumerWidget {
  const _WordCard(this.word);
  final String word;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final now = DateTime.now();
    final mine = ref.watch(wordShotsProvider).where((s) => sameDay(s.taken, now)).firstOrNull;
    final says = 'Today: ${capital(word)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Tap(
        label: says,
        value: mine == null ? null : 'With a photo',
        round: 16,
        tip: false,
        onTap: () => unawaited(context.push('/word')),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(color: p.raised, borderRadius: BorderRadius.circular(16)),
          child: Row(
            spacing: 12,
            children: [
              Icon(Ph.textAa, size: 20, color: p.inkSoft),
              Expanded(
                child: YfText(says, style: YfType.strong.copyWith(color: p.ink)),
              ),
              if (mine != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.square(dimension: 36, child: SmallPhoto(mine, size: 36)),
                )
              else
                Icon(Ph.caretRight, size: 16, color: p.inkFaint),
            ],
          ),
        ),
      ),
    );
  }
}

class _MemoryCard extends StatelessWidget {
  const _MemoryCard(this.memory, {required this.onAway});
  final Memory memory;
  final VoidCallback onAway;

  @override
  Widget build(BuildContext context) {
    final shots = memory.shots.take(MediaQuery.sizeOf(context).width >= 700 ? 5 : 3).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Stack(
        children: [
          Tap(
            label: '${memory.words}, ${counted(memory.shots.length, 'photo')}',
            round: 16,
            tip: false,
            onTap: () =>
                unawaited(context.push('/roll/${memory.shots.first.id}', extra: [for (final s in memory.shots) s.id])),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 148,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 2,
                      children: [for (final s in shots) Expanded(child: SmallPhoto(s, size: 240))],
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          stops: [0, 0.7],
                          colors: [Paper.shade, Paper.clear],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 10,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          YfText(memory.words, style: YfType.heading.copyWith(color: Paper.white)),
                          YfText(
                            dayWords(memory.shots.first.taken),
                            style: YfType.caption.copyWith(color: Paper.white),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: 4,
            top: 4,
            child: GlassButton(icon: Ph.x, label: 'Not today', size: 44, onTap: onAway),
          ),
        ],
      ),
    );
  }
}
