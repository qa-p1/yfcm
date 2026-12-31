import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/closet.dart';
import '../core/paper.dart';
import '../core/place.dart';
import '../core/seen.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'search.dart';
import 'shot_grid.dart';
import 'sorting.dart';

/// Every photo of the roll with all that can be said about it.
final findableProvider = Provider<List<Findable>>((ref) {
  final seen = ref.watch(seenProvider.select((s) => s.all));
  final kind = ref.watch(kindOfProvider);
  final spot = ref.watch(spotOfProvider);
  final world = ref.watch(worldProvider).value;
  return [
    for (final s in ref.watch(rollProvider))
      findable(
        s,
        seen: seen[s.id],
        cameraName: ref.watch(cameraNameProvider(s.camera)),
        kind: kind(s.camera),
        town: switch (spot(s)) {
          final at? => world?.nameOf(at),
          null => null,
        },
      ),
  ];
});

/// Finds photos by date, camera, colour, place and what is in them. All of it is worked out on this device.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.ask = ''});
  final String ask;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final _words = TextEditingController(text: widget.ask);
  late final SeenKeeper _keeper = ref.read(seenProvider.notifier);

  @override
  void initState() {
    super.initState();
    // The page is what asks for it, so it works also without a cable.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_keeper.ask()));
  }

  @override
  void dispose() {
    _keeper.enough();
    _words.dispose();
    super.dispose();
  }

  void _add(String w) {
    final now = wordsOf(_words.text);
    setState(() => _words.text = (now.contains(w) ? now.where((x) => x != w) : [...now, w]).join(' '));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final all = ref.watch(findableProvider);
    final typed = _words.text;
    final shots = found(all, typed);
    final asked = wordsOf(typed);
    final left = ref.watch(seenProvider.select((s) => s.left));
    final can = ref.watch(eyesCanProvider).value;
    final tips = offers(all);
    return ShotGrid(
      title: 'Search',
      shots: shots,
      whole: false,
      above: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: YfField(
            controller: _words,
            hint: 'may 2026, red, beach',
            icon: Ph.magnifyingGlass,
            autofocus: widget.ask.isEmpty,
            onPage: true,
            onChanged: (_) => setState(() {}),
            trailing: typed.isEmpty
                ? null
                : YfIconButton(icon: Ph.x, label: 'Clear', onTap: () => setState(_words.clear)),
          ),
        ),
        if (tips.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: 6,
              children: [for (final (w, n) in tips) _Tip(w, n, on: asked.contains(w), onTap: () => _add(w))],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Semantics(
            liveRegion: true,
            child: YfText(
              [
                if (asked.isNotEmpty) counted(shots.length, 'photo'),
                if (left > 0) 'Looking at ${counted(left, 'photo')} for the first time',
              ].join('. '),
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
          ),
        ),
      ],
      empty: asked.isEmpty
          ? YfEmpty(
              icon: Ph.magnifyingGlass,
              title: 'What are you looking for?',
              detail: [
                'A month, a camera, an album, a town, a colour, morning or night.',
                if (can?.words ?? false)
                  'Also what is in the picture, like dog or food.'
                else if (can?.faces ?? false)
                  'Also face, for photos with people.',
                'All of it is found on this device.',
              ].join(' '),
            )
          : const YfEmpty(icon: Ph.magnifyingGlass, title: 'Nothing fits', detail: 'Try fewer words, or another one.'),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip(this.word, this.many, {required this.on, required this.onTap});
  final String word;
  final int many;
  final bool on;
  final VoidCallback onTap;

  static const _icons = {
    'heart': Ph.heart,
    'face': Ph.smiley,
    'sky': Ph.cloudSun,
    'night': Ph.moonStars,
    'morning': Ph.sunHorizon,
    'evening': Ph.sunHorizon,
    'weekend': Ph.calendarBlank,
    'dark': Ph.moon,
    'bright': Ph.sun,
    'film': Ph.filmStrip,
    'panorama': Ph.panorama,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final colour = Paper.named[word];
    final name = '${word[0].toUpperCase()}${word.substring(1)}';
    return Tap(
      label: '$name, ${counted(many, 'photo')}',
      selected: on,
      round: 14,
      tip: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: pace(context, 160),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: on ? p.accent : p.raised, borderRadius: BorderRadius.circular(14)),
        child: Row(
          spacing: 8,
          children: [
            if (colour != null)
              Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: colour,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.line),
                ),
              )
            else
              Icon(_icons[word] ?? Ph.tag, size: 18, color: on ? p.onAccent : p.inkSoft),
            YfText(name, style: YfType.strong.copyWith(color: on ? p.onAccent : p.ink)),
          ],
        ),
      ),
    );
  }
}
