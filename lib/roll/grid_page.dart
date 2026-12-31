import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/place.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/waiting.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'actions.dart';
import 'bring_in.dart';
import 'library_view.dart';
import 'moments.dart';
import 'shot_grid.dart';
import 'sorting.dart';

enum _Show { all, hearts, device }

/// What the third part of the switch is called: a computer looks into a folder.
final String _device = Platform.isIOS || Platform.isAndroid ? 'Phone' : 'Folder';

/// All photos of yfcm. A held finger starts choosing several.
class GridPage extends ConsumerStatefulWidget {
  const GridPage({super.key});

  @override
  ConsumerState<GridPage> createState() => _GridPageState();
}

class _GridPageState extends ConsumerState<GridPage> {
  var _show = _Show.all;

  @override
  Widget build(BuildContext context) {
    final waits = ref.watch(waitsProvider).length;
    final roll = ref.watch(rollProvider);
    final hearts = _show == _Show.hearts;
    final shots = hearts
        ? [
            for (final s in roll)
              if (s.heart) s,
          ]
        : roll;
    final by = ref.watch(sortProvider);
    final roomy = MediaQuery.sizeOf(context).width >= 380;
    final buttons = [
      if (roll.isNotEmpty)
        GlassButton(
          icon: Ph.magnifyingGlass,
          label: 'Search',
          size: 44,
          onTap: () => unawaited(context.push('/search')),
        ),
      GlassButton(
        icon: Ph.folders,
        label: 'Collections',
        size: 44,
        onTap: () => unawaited(context.push('/collections')),
      ),
      if (roomy)
        GlassButton(icon: Ph.plus, label: 'Bring photos in', size: 44, onTap: () => unawaited(bringIn(context, ref))),
    ];
    final choice = Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: YfSegmented<_Show>(
        value: _show,
        onChanged: (v) => setState(() => _show = v),
        values: _Show.values,
        labels: ['All', 'Hearts', _device],
      ),
    );
    if (_show == _Show.device) return LibraryView(above: choice, buttons: buttons);
    return ShotGrid(
      title: 'Photos',
      shots: shots,
      by: by,
      whole: !hearts,
      buttons: buttons,
      above: [
        choice,
        if (!hearts) ...[if (waits > 0) _WaitCard(waits), const MomentCards()],
        if (shots.length > 1) SortRow(count: shots.length),
      ],
      empty: hearts
          ? const YfEmpty(icon: Ph.heart, title: 'No hearts yet', detail: 'Give one to a photo you like.')
          : YfEmpty(
              icon: Ph.images,
              title: 'No photos yet',
              detail: 'Take one, and it stands here.',
              action: YfQuietButton(
                label: 'Bring photos in',
                icon: Ph.plus,
                expand: false,
                onTap: () => unawaited(bringIn(context, ref)),
              ),
            ),
    );
  }
}

/// How many there are, and in which order.
class SortRow extends ConsumerWidget {
  const SortRow({super.key, required this.count});
  final int count;

  static const _icons = {
    SortBy.day: Ph.calendarBlank,
    SortBy.camera: Ph.camera,
    SortBy.look: Ph.sparkle,
    SortBy.place: Ph.mapPin,
    SortBy.heart: Ph.heart,
  };

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final now = ref.read(sortProvider), places = ref.read(settingsProvider).pick(placeSetting);
    final to = await showYfSheet<SortBy>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          YfText('Put in order by', style: YfType.heading.copyWith(color: context.yf.ink)),
          const SizedBox(height: 10),
          for (final by in SortBy.values)
            if (by != SortBy.place || places)
              Semantics(
                selected: by == now,
                child: YfRow(
                  icon: _icons[by]!,
                  title: by.words,
                  trailing: by == now ? Icon(Ph.check, size: 20, color: context.yf.accentText) : const SizedBox(),
                  onTap: () => Navigator.pop(context, by),
                ),
              ),
        ],
      ),
    );
    if (to != null) ref.remember(sortSetting, to.name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final by = ref.watch(sortProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: YfText(counted(count, 'photo'), style: YfType.caption.copyWith(color: p.inkSoft)),
          ),
          Tap(
            label: 'Order',
            value: by.words,
            onTap: () => unawaited(_choose(context, ref)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  YfText('By ${by.words.toLowerCase()}', style: YfType.strong.copyWith(color: p.accentText)),
                  Icon(Ph.caretDown, size: 14, color: p.accentText),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WaitCard extends StatelessWidget {
  const _WaitCard(this.waits);
  final int waits;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final words = waits == 1 ? 'One photo waits' : '$waits photos wait';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Tap(
        label: words,
        round: 16,
        tip: false,
        onTap: () => unawaited(context.push('/waiting')),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(color: p.raised, borderRadius: BorderRadius.circular(16)),
          child: Row(
            children: [
              Icon(Ph.hourglassMedium, size: 20, color: p.inkSoft),
              const SizedBox(width: 12),
              Expanded(
                child: YfText(words, style: YfType.strong.copyWith(color: p.ink)),
              ),
              Icon(Ph.caretRight, size: 16, color: p.inkFaint),
            ],
          ),
        ),
      ),
    );
  }
}

/// What was deleted, for 30 days.
class BinPage extends ConsumerWidget {
  const BinPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gone = [
      for (final s in ref.watch(shotsProvider))
        if (s.gone != null) s,
    ]..sort((a, b) => b.gone!.compareTo(a.gone!));
    return ShotGrid(
      title: 'Bin',
      shots: gone,
      bin: true,
      buttons: [
        if (gone.isNotEmpty)
          GlassButton(
            icon: Ph.broom,
            label: 'Empty the bin',
            size: 44,
            onTap: () => unawaited(RollActions(context, ref).deleteForGood(gone, title: 'Empty the bin?')),
          ),
      ],
      above: [
        if (gone.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: YfText(
              'The number says how many days are left. Then a photo is gone for good.',
              style: YfType.caption.copyWith(color: context.yf.inkSoft),
            ),
          ),
      ],
      empty: const YfEmpty(
        icon: Ph.trash,
        title: 'The bin is empty',
        detail: 'Deleted photos stay here for $binDays days.',
      ),
    );
  }
}
