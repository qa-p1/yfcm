import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/closet.dart';
import '../core/looks.dart';
import '../core/settings.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'card.dart';
import 'grow.dart';
import 'search.dart';

/// What was typed and which group is open. It is kept while the app runs, so the shelf opens where it was left.
class ShelfLook extends Notifier<({String typed, String? group})> {
  @override
  ({String typed, String? group}) build() => (typed: '', group: null);
  void type(String s) => state = (typed: s, group: state.group);
  void open(String? g) => state = (typed: state.typed, group: g);
}

final shelfLookProvider = NotifierProvider<ShelfLook, ({String typed, String? group})>(ShelfLook.new);

/// The first page of the shelf: hearts, search, groups, and a card for each camera.
class CamerasList extends ConsumerStatefulWidget {
  const CamerasList({super.key, required this.scroll, required this.onSearch});
  final ScrollController scroll;

  /// Somebody starts to type, so the sheet needs its whole height.
  final VoidCallback onSearch;

  @override
  ConsumerState<CamerasList> createState() => _CamerasListState();
}

class _CamerasListState extends ConsumerState<CamerasList> {
  late final TextEditingController _typed;
  final _field = FocusNode();
  int _throws = 0;
  int _knocks = 0;
  DateTime _knocked = DateTime(0);
  String? _fresh;

  @override
  void initState() {
    super.initState();
    _typed = TextEditingController(text: ref.read(shelfLookProvider).typed);
    _field.addListener(() {
      if (_field.hasFocus) widget.onSearch();
    });
  }

  @override
  void dispose() {
    _typed.dispose();
    _field.dispose();
    super.dispose();
  }

  void _luck() {
    HapticFeedback.mediumImpact();
    ref.read(chosenProvider.notifier).luck();
    setState(() => _throws++);
    // Whoever throws the dice seven times in a row has earned something.
    if (_throws == 7) _find('tumble');
  }

  void _knock() {
    final now = DateTime.now();
    _knocks = now.difference(_knocked).inMilliseconds < 900 ? _knocks + 1 : 1;
    _knocked = now;
    HapticFeedback.lightImpact();
    if (_knocks == 5) _find('cellar');
  }

  Future<void> _find(String id) async {
    if (!ref.read(closetProvider).find(id)) return;
    final all = await ref.read(secretCamerasProvider.future);
    if (!mounted) return;
    unawaited(HapticFeedback.heavyImpact());
    ref.read(shelfLookProvider.notifier)
      ..type('')
      ..open('found');
    _typed.clear();
    setState(() => _fresh = id);
    if (widget.scroll.hasClients) widget.scroll.jumpTo(0);
    ref.read(chosenProvider.notifier).use(all.firstWhere((c) => c.id == id), way: 1);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final every = ref.watch(everyCameraProvider);
    final shown = ref.watch(shownCamerasProvider);
    final byId = ref.watch(cameraByIdProvider);
    ref.watch(settingsProvider.select((s) => s[groupsSetting.name]));
    final groups = CameraGroup.all(ref.read(settingsProvider));
    final look = ref.watch(shelfLookProvider);
    final there = {for (final c in shown) c.group};
    final own = groups.where((g) => 'own:${g.name}' == look.group).firstOrNull;
    final group = own != null || there.contains(look.group) ? look.group : null;
    final inGroup = own != null
        ? [for (final id in own.ids) ?byId[id]]
        : [
            for (final c in shown)
              if (group == null || c.group == group) c,
          ];
    final found = search(look.typed.trim().isEmpty ? inGroup : shown, look.typed);
    final typing = look.typed.trim().isNotEmpty;
    final away = every.length - shown.length;
    final today = cameraOfDay(
      every,
      DateTime.now(),
      away: [
        for (final c in every)
          if (!shown.contains(c)) c.id,
      ],
    );
    final low = MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom;

    return LayoutBuilder(
      builder: (context, box) {
        const side = 16.0, gap = 12.0;
        final columns = ((box.maxWidth - side) / 380).floor().clamp(1, 3);
        final card = (box.maxWidth - side * 2 - gap * (columns - 1)) / columns;
        return CustomScrollView(
          controller: widget.scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: HeartRow(onLuck: _luck, throws: _throws),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(side, 6, side, 0),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(child: _search(context)),
                    const SizedBox(width: 8),
                    Tap(
                      label: 'All looks on one picture',
                      round: 16,
                      onTap: () => context.push('/all'),
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(color: p.raised, borderRadius: BorderRadius.circular(16)),
                        child: Icon(Ph.squaresFour, size: 22, color: p.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!typing)
              SliverToBoxAdapter(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(side, 10, side, 2),
                  child: Row(
                    spacing: 6,
                    children: [
                      _Chip('All', on: group == null, onTap: () => _group(null)),
                      for (final g in groups)
                        _Chip(
                          g.name,
                          icon: Ph.folderSimple,
                          on: group == 'own:${g.name}',
                          onTap: () => _group('own:${g.name}'),
                        ),
                      for (final k in kinds.entries)
                        if (there.contains(k.key)) _Chip(k.value, on: group == k.key, onTap: () => _group(k.key)),
                    ],
                  ),
                ),
              ),
            if (!typing && group == null && today != null)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(side, 8, side, 0),
                sliver: SliverToBoxAdapter(child: _Today(today)),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
            if (found.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(28, 40, 28, 40),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    children: [
                      Icon(own != null && !typing ? Ph.folderSimple : Ph.magnifyingGlass, size: 32, color: p.inkFaint),
                      const SizedBox(height: 12),
                      YfText(
                        own != null && !typing ? 'This group is empty.' : 'No camera fits.',
                        style: YfType.title.copyWith(color: p.ink),
                      ),
                      const SizedBox(height: 4),
                      YfText(
                        own != null && !typing
                            ? 'Open a camera and add it there.'
                            : 'Try a mood, a colour, a year, or what you want to photograph.',
                        textAlign: TextAlign.center,
                        style: YfType.body.copyWith(color: p.inkSoft),
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: side),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: gap,
                    crossAxisSpacing: gap,
                    mainAxisExtent: CameraCard.height(context, card),
                  ),
                  itemCount: found.length,
                  itemBuilder: (_, i) => CameraCard(found[i], key: ValueKey(found[i].id), fresh: found[i].id == _fresh),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(20, 26, 20, 28 + low),
              sliver: SliverToBoxAdapter(
                child: Column(
                  children: [
                    // Only a number at the end of a long shelf. Behind the wood it sounds hollow.
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _knock,
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          child: YfText(
                            found.length == 1 ? '1 camera' : '${found.length} cameras',
                            style: YfType.caption.copyWith(color: p.inkFaint),
                          ),
                        ),
                      ),
                    ),
                    if (away > 0)
                      Tap(
                        label: '$away put away. Show them again.',
                        round: 14,
                        tip: false,
                        onTap: () => context.push('/arrange'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: YfText('$away put away', style: YfType.strong.copyWith(color: p.accentText)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _group(String? g) {
    HapticFeedback.selectionClick();
    ref.read(shelfLookProvider.notifier).open(g);
  }

  Widget _search(BuildContext context) {
    final p = context.yf;
    final typed = ref.watch(shelfLookProvider).typed;
    return AnimatedBuilder(
      animation: _field,
      builder: (context, child) => Container(
        constraints: const BoxConstraints(minHeight: 52),
        decoration: BoxDecoration(
          color: p.raised,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _field.hasFocus ? p.accent : p.raised, width: 1.5),
        ),
        child: child,
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          Icon(Ph.magnifyingGlass, size: 20, color: p.inkSoft),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              label: YfWords.of('Search cameras'),
              child: TextField(
                controller: _typed,
                focusNode: _field,
                onChanged: ref.read(shelfLookProvider.notifier).type,
                textInputAction: TextInputAction.search,
                autocorrect: false,
                style: YfType.body.copyWith(color: p.ink),
                cursorColor: p.accent,
                decoration: InputDecoration(
                  hintText: YfWords.of('Night, food, 1986, blue'),
                  hintStyle: YfType.body.copyWith(color: p.inkFaint),
                  hintMaxLines: 1,
                  filled: false,
                  isDense: true,
                  constraints: const BoxConstraints(minHeight: 44),
                  contentPadding: const EdgeInsets.symmetric(vertical: 13),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
          ),
          if (typed.isNotEmpty)
            Tap(
              label: 'Clear the search',
              onTap: () {
                _typed.clear();
                ref.read(shelfLookProvider.notifier).type('');
              },
              child: Icon(Ph.x, size: 18, color: p.inkSoft),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, {required this.on, required this.onTap, this.icon});
  final String label;
  final bool on;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, ink = on ? p.onAccent : p.ink;
    return Tap(
      label: label,
      selected: on,
      round: 14,
      tip: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: pace(context, 160),
        height: 44,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: on ? p.accent : p.raised, borderRadius: BorderRadius.circular(14)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 17, color: ink), const SizedBox(width: 6)],
            YfText(label, style: YfType.strong.copyWith(color: ink)),
          ],
        ),
      ),
    );
  }
}

/// The favourites, each a drawing with its name under it. The dice stand before them, the way to sort them behind.
class HeartRow extends ConsumerWidget {
  const HeartRow({super.key, required this.onLuck, this.throws = 0});
  final VoidCallback onLuck;

  /// How often the dice were thrown. They turn once for each.
  final int throws;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final hearts = ref.watch(heartsProvider);
    final now = ref.watch(chosenProvider.select((c) => c?.id));
    final body = ref.watch(bodyPictureProvider);
    final words = MediaQuery.textScalerOf(context).scale(15);
    Widget tile({
      required String label,
      required String name,
      required Widget child,
      required VoidCallback onTap,
      VoidCallback? onHold,
      bool on = false,
    }) => Tap(
      label: label,
      selected: on ? true : null,
      round: 18,
      tip: false,
      onTap: onTap,
      onHold: onHold,
      child: SizedBox(
        width: 78,
        child: Column(
          children: [
            AnimatedContainer(
              duration: pace(context, 200),
              width: 74,
              height: 62,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? p.accentSoft : p.raised,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: on ? p.accent : p.raised, width: 1.5),
              ),
              child: child,
            ),
            const SizedBox(height: 5),
            YfText(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: YfType.small.copyWith(color: on ? p.accentText : p.inkSoft),
            ),
          ],
        ),
      ),
    );
    return SizedBox(
      height: 62 + 5 + words + 8,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: [
          tile(
            label: 'Luck. Picks a camera for you.',
            name: 'Luck',
            onTap: onLuck,
            child: _Dice(throws, color: p.ink),
          ),
          for (final c in hearts)
            tile(
              label: '${c.name}, ${c.year}',
              name: c.name,
              on: c.id == now,
              onTap: () => ref.read(chosenProvider.notifier).use(c),
              onHold: () => context.push('/shelf/${Uri.encodeComponent(c.id)}'),
              child: body(c, 58),
            ),
          tile(
            label: 'Sort the favourites and groups',
            name: 'Sort',
            onTap: () => context.push('/arrange'),
            child: Icon(Ph.arrowsLeftRight, size: 24, color: p.inkSoft),
          ),
        ],
      ),
    );
  }
}

/// Turns once with each throw.
class _Dice extends StatelessWidget {
  const _Dice(this.throws, {required this.color});

  final int throws;
  final Color color;

  static const _faces = [Ph.diceOne, Ph.diceTwo, Ph.diceThree, Ph.diceFour, Ph.diceFive, Ph.diceSix];

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: context.yfCalm ? 0 : throws.toDouble(),
    duration: pace(context, 420),
    curve: YfMotion.spring,
    child: Icon(_faces[(throws * 5 + 4) % 6], size: 30, color: color),
  );
}

/// A quiet word for one camera a day.
class _Today extends ConsumerWidget {
  const _Today(this.camera);
  final Camera camera;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    return Tap(
      label: 'Camera of the day: ${camera.name}, ${camera.year}',
      round: 16,
      tip: false,
      onTap: () => context.push('/shelf/${Uri.encodeComponent(camera.id)}', extra: placeOf(context)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            SizedBox(width: 48, child: ref.watch(bodyPictureProvider)(camera, 46)),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${YfWords.say('Today')}  ',
                      style: YfType.caption.copyWith(color: p.inkFaint),
                    ),
                    TextSpan(
                      text: camera.name,
                      style: YfType.strong.copyWith(color: p.inkSoft),
                    ),
                    TextSpan(
                      text: '  ${camera.year}',
                      style: YfType.caption.copyWith(color: p.inkFaint),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(Ph.caretRight, size: 16, color: p.inkFaint),
          ],
        ),
      ),
    );
  }
}
