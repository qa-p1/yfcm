import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/closet.dart';
import '../core/keys.dart';
import '../core/seen.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/words_of_time.dart';
import 'looking.dart';
import 'mine.dart';

/// How somebody takes photos: which cameras, at which hours, in which light. Counted now, on this device.
class MinePage extends ConsumerStatefulWidget {
  const MinePage({super.key});

  @override
  ConsumerState<MinePage> createState() => _MinePageState();
}

class _MinePageState extends ConsumerState<MinePage> with Looks {
  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final m = Mine.of(ref.watch(rollProvider), ref.watch(seenProvider.select((s) => s.all)));
    final all = m.photos + m.films;
    final (bright, middle, dark) = m.light;
    final lit = bright + middle + dark;
    Widget card(String title, List<Widget> children) => YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Semantics(
            header: true,
            child: YfText(title, style: YfType.title.copyWith(color: p.ink)),
          ),
          ...children,
        ],
      ),
    );
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'Your numbers',
        maxWidth: 620,
        children: [
          if (all == 0)
            const YfEmpty(
              icon: Ph.chartBar,
              title: 'Nothing to count yet',
              detail: 'Take a few photos, and this page tells you how you do it.',
            )
          else ...[
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  YfText('$all', style: YfType.big.copyWith(color: p.accentText)),
                  YfText(
                    '${m.films == 0 ? (all == 1 ? 'photo' : 'photos') : (m.photos == 0 ? 'films' : 'photos and films')} on ${counted(m.days, 'day')}, since ${dateWords(m.since!)}',
                    style: YfType.body.copyWith(color: p.inkSoft),
                  ),
                  if (m.hearts > 0 || m.best != null) const SizedBox(height: 12),
                  if (m.hearts > 0)
                    _Line(icon: Ph.heart, words: '${m.hearts == 1 ? 'One has' : '${m.hearts} have'} your heart'),
                  if (m.best case (final day, final n))
                    _Line(icon: Ph.calendarBlank, words: 'The most in one day: $n, on ${dateWords(day)}'),
                ],
              ),
            ),
            if (m.cameras.isNotEmpty)
              card('Your cameras', [for (final (id, n) in m.cameras.take(6)) _Camera(id, n, of: m.cameras.first.$2)]),
            card('Your hours', [
              _Hours(m.hours),
              YfText(
                'Most of them around ${timeWords(DateTime(2026, 1, 1, m.hour!))}',
                style: YfType.body.copyWith(color: p.inkSoft),
              ),
            ]),
            if (lit > 0)
              card('Your light', [
                _Light(m.light),
                if (lit < all)
                  YfText(
                    'Counted from ${counted(lit, 'photo')} that say how much light there was.',
                    style: YfType.caption.copyWith(color: p.inkSoft),
                  ),
              ]),
            YfText(
              'Counted now, on this device. It is written down nowhere.',
              textAlign: TextAlign.center,
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.words});
  final IconData icon;
  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        Icon(icon, size: 18, color: context.yf.inkSoft),
        Expanded(
          child: YfText(words, style: YfType.strong.copyWith(color: context.yf.ink)),
        ),
      ],
    ),
  );
}

class _Camera extends ConsumerWidget {
  const _Camera(this.id, this.n, {required this.of});
  final String id;
  final int n;

  /// How often the most used one was.
  final int of;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final camera = ref.watch(cameraByIdProvider)[id], name = ref.watch(cameraNameProvider(id));
    return Semantics(
      label: YfWords.of('$name, ${counted(n, 'photo')}'),
      excludeSemantics: true,
      child: Row(
        spacing: 12,
        children: [
          SizedBox(
            width: 52,
            height: 40,
            child: camera == null
                ? Icon(Ph.camera, size: 24, color: p.inkFaint)
                : FittedBox(child: ref.watch(bodyPictureProvider)(camera, 64)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.strong.copyWith(color: p.ink),
                      ),
                    ),
                    YfText('$n', style: YfType.numberSmall.copyWith(color: p.inkSoft)),
                  ],
                ),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: (n / of).clamp(0.02, 1),
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(3)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A bar for each hour, from midnight to midnight.
class _Hours extends StatelessWidget {
  const _Hours(this.hours);
  final List<int> hours;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final most = hours.reduce((a, b) => a > b ? a : b);
    final small = YfType.small.copyWith(color: p.inkSoft);
    return Semantics(
      label:
          'Photos by the hour. ${[for (final (h, n) in hours.indexed)
            if (n > 0) '$h: $n'].join(', ')}',
      excludeSemantics: true,
      child: Column(
        children: [
          SizedBox(
            height: 110,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 2,
              children: [
                for (final n in hours)
                  Expanded(
                    child: Container(
                      height: n == 0 ? 3 : 8 + 102 * n / most,
                      decoration: BoxDecoration(
                        color: n == 0 ? p.line : (n == most ? p.accent : p.accent.withValues(alpha: 0.5)),
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (final h in const [0, 6, 12, 18]) Expanded(child: YfText('$h', style: small)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Light extends StatelessWidget {
  const _Light(this.light);
  final (int, int, int) light;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final (bright, middle, dark) = light;
    final sum = bright + middle + dark;
    final parts = [
      (Ph.sun, 'Bright light', bright, p.accent),
      (Ph.house, 'Shade and rooms', middle, Color.lerp(p.accent, p.line, 0.5)!),
      (Ph.moon, 'Little light', dark, p.inkFaint),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 14,
              child: Row(
                spacing: 2,
                children: [
                  for (final (_, _, n, tone) in parts)
                    if (n > 0)
                      Expanded(
                        flex: n,
                        child: ColoredBox(color: tone, child: const SizedBox.expand()),
                      ),
                ],
              ),
            ),
          ),
        ),
        for (final (icon, words, n, tone) in parts)
          MergeSemantics(
            child: Row(
              spacing: 10,
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(color: tone, borderRadius: BorderRadius.circular(4)),
                ),
                Icon(icon, size: 18, color: p.inkSoft),
                Expanded(
                  child: YfText(words, style: YfType.body.copyWith(color: p.ink)),
                ),
                YfText('${(n / sum * 100).round()} %', style: YfType.numberSmall.copyWith(color: p.inkSoft)),
              ],
            ),
          ),
      ],
    );
  }
}
