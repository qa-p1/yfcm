import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/keys.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'photo.dart';
import 'word.dart';

String capital(String word) => '${word[0].toUpperCase()}${word.substring(1)}';

/// The word of today, the photo that stands for it, and those of the days before.
class WordPage extends ConsumerWidget {
  const WordPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final on = ref.setting(wordSetting);
    final words = ref.watch(wordsProvider).value;
    final now = DateTime.now();
    final word = words == null ? null : wordOf(now, words);
    final roll = ref.watch(rollProvider);
    final today = [
      for (final s in roll)
        if (sameDay(s.taken, now) && s.seen > 0) s,
    ];
    final mine = today.where((s) => s.word != null).firstOrNull;
    final before = [
      for (final s in ref.watch(wordShotsProvider))
        if (s.id != mine?.id) s,
    ];
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'Word of the day',
        maxWidth: 620,
        children: [
          if (on && word != null)
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: YfText(capital(word), style: YfType.big.copyWith(color: p.accentText)),
                  ),
                  if (mine != null)
                    Tap(
                      label: 'Your photo for it, ${mine.spoken}',
                      round: 16,
                      tip: false,
                      onTap: () => unawaited(context.push('/roll/${mine.id}', extra: [mine.id])),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: AspectRatio(aspectRatio: mine.ratio.clamp(0.8, 2), child: SmallPhoto(mine, size: 580)),
                      ),
                    ),
                  YfText(
                    today.isEmpty
                        ? 'One photo of it today, if you like. Any way you see it is right.'
                        : (mine == null ? 'Is it one of these from today?' : 'Another one says it better?'),
                    style: YfType.body.copyWith(color: p.inkSoft),
                  ),
                  if (today.length > (mine == null ? 0 : 1))
                    SizedBox(
                      height: 84,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: today.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (_, i) {
                          final s = today[i], chosen = s.id == mine?.id;
                          return Tap(
                            label: 'Choose the photo of ${timeWords(s.taken)}',
                            selected: chosen,
                            round: 12,
                            tip: false,
                            onTap: () {
                              unawaited(HapticFeedback.selectionClick());
                              unawaited(chooseFor(ref.read(shotsProvider.notifier), roll, s, word));
                            },
                            child: AnimatedContainer(
                              duration: pace(context, 160),
                              width: 84,
                              height: 84,
                              padding: EdgeInsets.all(chosen ? 3 : 0),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: chosen ? p.accent : p.accent.withValues(alpha: 0),
                                  width: chosen ? 2.5 : 0,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(chosen ? 8 : 12),
                                child: SmallPhoto(s, size: 84),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  if (mine == null) YfPrimaryButton(label: 'Take one', icon: Ph.camera, onTap: () => context.go('/')),
                ],
              ),
            ),
          YfCard.rows([
            YfSwitchRow(
              icon: Ph.textAa,
              title: 'A word each day',
              detail: 'It stands in the roll. No message, no points, and a day without a photo is a good day too.',
              value: on,
              onChanged: (v) => ref.remember(wordSetting, v),
            ),
          ]),
          if (before.isNotEmpty) ...[
            YfSection('Your words', note: '${before.length}'),
            LayoutBuilder(
              builder: (context, box) {
                final n = (box.maxWidth / MediaQuery.textScalerOf(context).scale(120)).floor().clamp(2, 5);
                final wide = (box.maxWidth - 10 * (n - 1)) / n;
                return Wrap(
                  spacing: 10,
                  runSpacing: 14,
                  children: [
                    for (final s in before)
                      Tap(
                        label: '${capital(s.word!)}, ${dayWords(s.taken)}',
                        round: 14,
                        tip: false,
                        onTap: () => unawaited(context.push('/roll/${s.id}', extra: [for (final x in before) x.id])),
                        child: SizedBox(
                          width: wide,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: SizedBox.square(
                                  dimension: wide,
                                  child: SmallPhoto(s, size: wide),
                                ),
                              ),
                              const SizedBox(height: 6),
                              YfText(capital(s.word!), style: YfType.strong.copyWith(color: p.ink)),
                              YfText(dayWords(s.taken), style: YfType.caption.copyWith(color: p.inkSoft)),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
