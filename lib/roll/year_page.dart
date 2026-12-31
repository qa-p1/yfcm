import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/closet.dart';
import '../core/keys.dart';
import '../core/look/pieces.dart';
import '../core/paper.dart';
import '../core/place.dart';
import '../core/seen.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'looking.dart';
import 'mine.dart';
import 'photo.dart';
import 'same_page.dart' show blurLimitProvider;

/// A year in pictures. It is made when somebody opens it, and it stays on this device.
class YearPage extends ConsumerStatefulWidget {
  const YearPage({super.key});

  @override
  ConsumerState<YearPage> createState() => _YearPageState();
}

class _YearPageState extends ConsumerState<YearPage> with Looks {
  int? _chosen;

  void _open(Shot s, YearOf y) => unawaited(context.push('/roll/${s.id}', extra: [for (final x in y.picks) x.id]));

  void _make(String kind, YearOf y, int most) => unawaited(
    context.push(
      Uri(path: '/page', queryParameters: {'kind': kind, 'ids': y.best(most).map((s) => s.id).join(',')}).toString(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final roll = ref.watch(rollProvider);
    final years = yearsOf(roll);
    if (years.isEmpty) {
      return KeyBinds(
        autofocus: true,
        binds: {YfKey.backFromAll: (_) => context.pop()},
        child: const YfPage(
          title: 'Your year',
          children: [YfEmpty(icon: Ph.filmStrip, title: 'No year yet', detail: 'With your first photo it begins.')],
        ),
      );
    }
    // In the first days of a new year people want to see the old one.
    final now = DateTime.now();
    final year = _chosen ?? (now.month == 1 && years.contains(now.year - 1) ? now.year - 1 : years.first);
    final wide = MediaQuery.sizeOf(context).width;
    final y = YearOf.of(
      year,
      roll,
      ref.watch(seenProvider.select((s) => s.all)),
      most: wide >= 700 ? 9 : 6,
      wide: wide >= 700,
      blurred: ref.watch(blurLimitProvider).value ?? double.infinity,
    );
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: Scaffold(
        body: BackdropGroup(
          child: Stack(
            children: [
              CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: _Cover(y, onTap: y.cover == null ? null : () => _open(y.cover!, y))),
                  if (years.length > 1)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                        child: Chips<int>(
                          label: 'Year',
                          values: {for (final x in years) x: '$x'},
                          selected: year,
                          onTap: (x) => setState(() => _chosen = x),
                        ),
                      ),
                    ),
                  for (final m in y.months)
                    SliverToBoxAdapter(
                      child: _Centred(child: _MonthBlock(m, onTap: (s) => _open(s, y))),
                    ),
                  SliverToBoxAdapter(
                    child: _Centred(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 32, 16, 0),
                        child: YfCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 12,
                            children: [
                              YfText('$year in short', style: YfType.title.copyWith(color: p.ink)),
                              _Short(y),
                              if (y.picks.length > 1) ...[
                                const SizedBox(height: 4),
                                YfPrimaryButton(
                                  label: 'Make a page of it',
                                  icon: Ph.layout,
                                  onTap: () => _make('collage', y, 12),
                                ),
                                if (y.picks.length > 3)
                                  YfQuietButton(
                                    label: 'As a contact sheet',
                                    icon: Ph.gridFour,
                                    onTap: () => _make('contact', y, 36),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(24, 16, 24, 40 + MediaQuery.paddingOf(context).bottom),
                      child: YfText(
                        'Made now, on this device. Hearts come first.',
                        textAlign: TextAlign.center,
                        style: YfType.caption.copyWith(color: p.inkSoft),
                      ),
                    ),
                  ),
                ],
              ),
              Positioned(
                left: 16,
                top: MediaQuery.paddingOf(context).top + 12,
                child: GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: () => context.pop()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Centred extends StatelessWidget {
  const _Centred({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 980), child: child),
  );
}

/// The best photo as wide as the page, with the year on it.
class _Cover extends StatelessWidget {
  const _Cover(this.year, {required this.onTap});
  final YearOf year;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final y = year;
    return SizedBox(
      height: (size.height * 0.62).clamp(260, 620),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (y.cover case final s?)
            Semantics(
              button: true,
              label: YfWords.of('The photo of the year, ${s.spoken}'),
              child: GestureDetector(
                onTap: onTap,
                child: SmallPhoto(s, size: size.width),
              ),
            ),
          // Not over all of it: some cards break off a gradient that is longer than 250 px.
          const Align(
            alignment: Alignment.bottomCenter,
            child: IgnorePointer(
              child: SizedBox(
                width: double.infinity,
                height: 210,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Paper.shade, Paper.clear],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 18,
            child: IgnorePointer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    child: Semantics(
                      header: true,
                      child: YfText('${y.year}', style: YfType.big.copyWith(color: Paper.white, fontSize: 88)),
                    ),
                  ),
                  YfText('Your year in pictures', style: YfType.title.copyWith(color: Paper.white)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthBlock extends StatelessWidget {
  const _MonthBlock(this.month, {required this.onTap});
  final Month month;
  final ValueChanged<Shot> onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final wide = MediaQuery.sizeOf(context).width;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 30, 16, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: YfText(monthNames[month.month - 1], style: YfType.headline.copyWith(color: p.ink)),
                ),
              ),
              YfText(counted(month.count, 'photo'), style: YfType.caption.copyWith(color: p.inkSoft)),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              for (final (high, row) in rowsOf(
                month.picks,
                (s) => s.ratio,
                box.maxWidth,
                high: wide >= 700 ? 260 : 190,
                // On a phone one upright photo may fill the page.
                most: wide >= 700 ? 1.7 : 2.8,
              ))
                Row(
                  spacing: 4,
                  children: [
                    for (final s in row)
                      Tap(
                        label: '${s.spoken}, ${dayWords(s.taken)}',
                        round: 4,
                        tip: false,
                        onTap: () => onTap(s),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: SizedBox(
                            // Rounding must not push the last one over the edge.
                            width: high * s.ratio - 0.01,
                            height: high,
                            child: SmallPhoto(s, size: high * s.ratio),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The year in a few lines.
class _Short extends ConsumerWidget {
  const _Short(this.year);
  final YearOf year;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final m = Mine.of(year.shots, const {});
    final hearts = year.shots.where((s) => s.heart).length;
    final days = {for (final s in year.shots) (s.taken.month, s.taken.day)}.length;
    final towns = <String>{};
    if (ref.watch(settingsProvider.select((s) => s.pick(placeSetting)))) {
      if (ref.watch(worldProvider).value case final world?) {
        for (final s in year.shots) {
          if (s.spot case final at?) {
            if (world.near(at) case (final town, _)?) towns.add(town.name);
          }
        }
      }
    }
    final names = towns.take(4).toList();
    final lines = [
      (Ph.images, '${counted(year.shots.length, 'photo')} on ${counted(days, 'day')}'),
      if (hearts > 0) (Ph.heart, counted(hearts, 'heart')),
      if (m.cameras.firstOrNull case (final id, final n)?)
        (Ph.camera, 'Mostly with ${ref.watch(cameraNameProvider(id))}, ${counted(n, 'time')}'),
      if (names.isNotEmpty)
        (
          Ph.mapPin,
          '${names.join(', ')}${towns.length > names.length ? ' and ${towns.length - names.length} more' : ''}',
        ),
    ];
    return Column(
      children: [
        for (final (icon, words) in lines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Icon(icon, size: 20, color: p.inkSoft),
                Expanded(
                  child: YfText(words, style: YfType.strong.copyWith(color: p.ink)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
