import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/darkroom.dart';
import '../core/files/places.dart';
import '../core/keys.dart';
import '../core/originals.dart';
import '../core/room.dart';
import '../core/settings.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'actions.dart';

/// How much room yfcm takes, one button that frees what can be made again, and which originals stay.
class RoomPage extends ConsumerWidget {
  const RoomPage({super.key});

  Future<void> _free(BuildContext context, WidgetRef ref) async {
    final n = await freeRoom(ref.read(placesProvider));
    ref.invalidate(roomProvider);
    if (context.mounted) showYfToast(context, n == 0 ? 'Nothing to free now.' : '${sizeWords(n)} are free again.');
  }

  Future<void> _keep(BuildContext context, WidgetRef ref, KeepOriginals to) async {
    final now = KeepOriginals.of(ref.read(settingsProvider));
    if (to == now) return;
    if (to != KeepOriginals.all) {
      final (n, bytes) = await ref.read(originalsProvider.notifier).would(to);
      if (!context.mounted) return;
      final yes = await askFirst(
        context,
        title: 'Let originals go?',
        says: [
          to.says,
          if (n > 0) 'Now this is true for ${counted(n, 'photo')} and frees about ${sizeWords(bytes)}.',
          'Their looks cannot be changed back after that. Films, pages and photos made of several keep theirs.',
        ].join(' '),
        yes: 'Yes, let them go',
        no: 'Keep them all',
      );
      if (!yes) return;
    }
    ref.remember(originalsSetting, to.name);
    if (to == KeepOriginals.all) return;
    final n = await ref.read(originalsProvider.notifier).letGo();
    if (!context.mounted) return;
    ref.invalidate(roomProvider);
    if (n > 0) showYfToast(context, '${counted(n, 'original')} let go.');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final room = ref.watch(roomProvider);
    final keep = KeepOriginals.of(ref.watch(settingsProvider));
    final letting = ref.watch(originalsProvider);
    final saves = ref.setting(saveFinished);
    final all = room.value ?? const <RoomFor, int>{};
    final sum = all.values.fold(0, (a, b) => a + b);
    final again = all[RoomFor.again] ?? 0;
    final kinds = [
      for (final k in RoomFor.values)
        if ((all[k] ?? 0) > 0) k,
    ]..sort((a, b) => all[b]!.compareTo(all[a]!));
    // From strong to quiet, so that the bar is read without its colours too: the list below has the same order.
    Color tone(RoomFor k) {
      final i = kinds.indexOf(k), n = kinds.length;
      return Color.lerp(p.accent, p.line, n < 2 ? 0 : i / (n - 1))!;
    }

    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'Room',
        maxWidth: 620,
        children: [
          YfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                Text(
                  room.isLoading && all.isEmpty ? 'Counting' : sizeWords(sum),
                  style: YfType.display.copyWith(color: p.ink),
                ),
                if (sum > 0)
                  ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(
                        height: 14,
                        child: Row(
                          spacing: 2,
                          children: [
                            for (final k in kinds)
                              Expanded(
                                flex: (all[k]! / sum * 1000).ceil(),
                                child: ColoredBox(color: tone(k), child: const SizedBox.expand()),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                for (final k in kinds)
                  MergeSemantics(
                    child: Row(
                      spacing: 10,
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(color: tone(k), borderRadius: BorderRadius.circular(4)),
                        ),
                        Expanded(
                          child: Text(k.words, style: YfType.body.copyWith(color: p.ink)),
                        ),
                        Text(sizeWords(all[k]!), style: YfType.numberSmall.copyWith(color: p.inkSoft)),
                      ],
                    ),
                  ),
                YfPrimaryButton(
                  label: again == 0 ? 'Nothing to free' : 'Free ${sizeWords(again)}',
                  icon: Ph.broom,
                  onTap: again == 0 ? null : () => unawaited(_free(context, ref)),
                ),
                Text(
                  'This deletes only what yfcm makes again by itself when it is needed. No photo, original or look is touched.',
                  style: YfType.caption.copyWith(color: p.inkSoft),
                ),
              ],
            ),
          ),
          YfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Text('Originals', style: YfType.title.copyWith(color: p.ink)),
                Text(
                  'What the lens saw, before any look. With it a look can be changed or taken away at any time.',
                  style: YfType.body.copyWith(color: p.inkSoft),
                ),
                for (final k in KeepOriginals.values)
                  Semantics(
                    inMutuallyExclusiveGroup: true,
                    checked: k == keep,
                    child: YfRow(
                      icon: switch (k) {
                        KeepOriginals.all => Ph.stack,
                        KeepOriginals.hearts => Ph.heart,
                        KeepOriginals.month => Ph.calendarBlank,
                      },
                      title: k == KeepOriginals.all ? 'Keep all' : 'Keep ${k.words.toLowerCase()}',
                      detail: k.says,
                      trailing: AnimatedSwitcher(
                        duration: pace(context, 160),
                        child: Icon(
                          k == keep ? PhFill.checkCircle : Ph.circle,
                          key: ValueKey(k == keep),
                          size: 24,
                          color: k == keep ? p.accent : p.inkFaint,
                        ),
                      ),
                      onTap: () => unawaited(_keep(context, ref, k)),
                    ),
                  ),
                if (letting > 0)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      '${counted(letting, 'photo')} to go',
                      style: YfType.strong.copyWith(color: p.accentText),
                    ),
                  ),
              ],
            ),
          ),
          YfCard.rows([
            YfSwitchRow(
              icon: Ph.export,
              title: 'Finished photos to your photo library',
              detail: 'So other apps see them too. They take room there as well.',
              value: saves,
              onChanged: (v) => ref.remember(saveFinished, v),
            ),
            YfRow(
              icon: Ph.copy,
              title: 'Doubles and blurred photos',
              detail: 'yfcm looks for them, and you decide',
              onTap: () => unawaited(context.push('/same')),
            ),
            YfRow(
              icon: Ph.trash,
              title: 'Bin',
              detail: 'Empties itself after 30 days, or now',
              onTap: () => unawaited(context.push('/bin').then((_) => ref.invalidate(roomProvider))),
            ),
          ]),
        ],
      ),
    );
  }
}
