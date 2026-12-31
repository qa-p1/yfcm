import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/closet.dart';
import '../core/edits.dart';
import '../core/keys.dart';
import '../core/paper.dart';
import '../core/place.dart';
import '../core/shots.dart';
import '../core/widgets/album_sheet.dart';
import '../core/widgets/copy_sheet.dart';
import '../core/widgets/glass.dart';
import 'actions.dart';
import 'grouped_grid.dart';
import 'make_sheet.dart';
import 'photo.dart';
import 'private_page.dart';
import 'sorting.dart';

/// Photos under headings, to look at, to open and to choose from. The roll, an album, the bin and what a search found are
/// all this.
class ShotGrid extends ConsumerStatefulWidget {
  const ShotGrid({
    super.key,
    required this.title,
    required this.shots,
    required this.empty,
    this.by = SortBy.day,
    this.buttons = const [],
    this.above = const [],
    this.instead,
    this.bin = false,
    this.album,
    this.onCover,
    this.whole = true,
  });

  final String title;
  final List<Shot> shots;

  /// What stands there without a photo.
  final Widget empty;
  final SortBy by;

  /// In the bar at the top, while nothing is chosen.
  final List<Widget> buttons;

  /// Between the bar and the photos, each in a block of its own.
  final List<Widget> above;

  /// Slivers in place of the photos, for photos that are no shots.
  final List<Widget>? instead;

  /// These photos are in the bin.
  final bool bin;

  /// The album that is shown.
  final String? album;

  /// Makes one photo the cover of the album.
  final ValueChanged<Shot>? onCover;

  /// All of the roll is shown, so one photo opens in the roll itself.
  final bool whole;

  @override
  ConsumerState<ShotGrid> createState() => _ShotGridState();
}

class _ShotGridState extends ConsumerState<ShotGrid> {
  final _picked = <String>{};
  final _scroll = ScrollController();
  bool _picking = false;
  double _columns = 0;
  double _from = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _pick(Shot s) => setState(() {
    _picking = true;
    if (!_picked.remove(s.id)) _picked.add(s.id);
  });

  void _stop() => setState(() {
    _picking = false;
    _picked.clear();
  });

  void _pickAll(List<Shot> shots) => setState(() {
    _picking = true;
    // A second time lets them go.
    final all = shots.every((s) => _picked.contains(s.id));
    for (final s in shots) {
      all ? _picked.remove(s.id) : _picked.add(s.id);
    }
  });

  void _open(Shot s, List<Group> groups) {
    if (_picking || widget.bin) return _pick(s);
    final same = widget.whole && widget.by == SortBy.day;
    final ids = same
        ? null
        : [
            for (final g in groups)
              for (final x in g.shots) x.id,
          ];
    unawaited(context.push('/roll/${s.id}', extra: ids));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final shots = widget.shots;
    final wide = MediaQuery.sizeOf(context).width;
    if (_columns == 0) _columns = (wide / 130).clamp(3, 9).roundToDouble();
    final columns = _columns.round();
    final world = widget.by == SortBy.place ? ref.watch(worldProvider).value : null;
    final groups = sorted(
      shots,
      widget.by,
      cameraName: (id) => ref.watch(cameraNameProvider(id)),
      kindOf: widget.by == SortBy.look ? ref.watch(kindOfProvider) : null,
      placeName: world?.nameOf,
    );
    final picked = [
      for (final s in shots)
        if (_picked.contains(s.id)) s,
    ];
    final act = RollActions(context, ref);
    return PopScope(
      // The way back first lets go of what is chosen.
      canPop: !_picking,
      onPopInvokedWithResult: (gone, _) => gone ? null : _stop(),
      child: KeyBinds(
        binds: {
          YfKey.backFromAll: (_) => _picking ? _stop() : context.pop(),
          YfKey.chooseAll: (_) => setState(() {
            _picking = true;
            _picked.addAll(shots.map((s) => s.id));
          }),
          YfKey.deleteChosen: (_) {
            if (picked.isEmpty || widget.bin) return;
            unawaited(act.delete(picked));
            _stop();
          },
        },
        autofocus: true,
        child: Scaffold(
          body: BackdropGroup(
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    onScaleStart: (_) => _from = _columns,
                    onScaleUpdate: (d) {
                      if (d.pointerCount > 1) setState(() => _columns = (_from / d.scale).clamp(2, 10));
                    },
                    child: Scrollbar(
                      controller: _scroll,
                      interactive: true,
                      child: CustomScrollView(
                        controller: _scroll,
                        slivers: [
                          SliverToBoxAdapter(child: _bar(context, picked.length)),
                          for (final w in widget.above) SliverToBoxAdapter(child: w),
                          if (widget.instead case final other?)
                            ...other
                          else if (shots.isEmpty)
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: Padding(padding: const EdgeInsets.fromLTRB(20, 24, 20, 90), child: widget.empty),
                            )
                          else
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              sliver: GroupedGrid(
                                groups: [for (final g in groups) (g.name, g.shots.length)],
                                columns: columns,
                                side: !_picking
                                    ? null
                                    : (g) => Tap(
                                        label: 'Choose all of ${groups[g].name}',
                                        onTap: () => _pickAll(groups[g].shots),
                                        child: Icon(
                                          groups[g].shots.every((s) => _picked.contains(s.id))
                                              ? PhFill.checkCircle
                                              : Ph.circle,
                                          size: 20,
                                          color: p.accentText,
                                        ),
                                      ),
                                cell: (g, i) {
                                  final s = groups[g].shots[i];
                                  return ShotCell(
                                    s,
                                    key: ValueKey(s.id),
                                    size: wide / columns,
                                    picking: _picking,
                                    picked: _picked.contains(s.id),
                                    left: widget.bin ? daysLeft(s) : null,
                                    onTap: () => _open(s, groups),
                                    onHold: () {
                                      HapticFeedback.mediumImpact();
                                      _pick(s);
                                    },
                                  );
                                },
                              ),
                            ),
                          const SliverToBoxAdapter(child: SizedBox(height: 120)),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: MediaQuery.paddingOf(context).bottom + 14,
                  child: AnimatedSwitcher(
                    duration: pace(context, 240),
                    child: !_picking || picked.isEmpty ? const SizedBox() : Center(child: _tools(act, picked)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bar(BuildContext context, int n) {
    final p = context.yf;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, 8),
      child: Row(
        children: [
          GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: () => context.pop()),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Semantics(
                header: true,
                child: Text(_picking ? '$n chosen' : widget.title, style: YfType.heading.copyWith(color: p.ink)),
              ),
            ),
          ),
          if (_picking)
            Tap(
              label: 'Done',
              onTap: _stop,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('Done', style: YfType.strong.copyWith(color: p.accentText)),
              ),
            )
          else
            for (final b in [
              ...widget.buttons,
              if (widget.shots.isNotEmpty && widget.instead == null)
                GlassButton(
                  icon: Ph.checkCircle,
                  label: 'Choose',
                  size: 44,
                  onTap: () => setState(() => _picking = true),
                ),
            ])
              Padding(padding: const EdgeInsets.only(left: 6), child: b),
        ],
      ),
    );
  }

  Widget _tools(RollActions act, List<Shot> picked) {
    final shots = ref.read(shotsProvider.notifier);
    return Glass(
      radius: 30,
      padding: const EdgeInsets.all(6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: MediaQuery.sizeOf(context).width < 360 ? 2 : 8,
        children: widget.bin
            ? [
                GlassButton(
                  icon: Ph.arrowCounterClockwise,
                  label: 'Bring back',
                  onTap: () {
                    for (final s in picked) {
                      unawaited(shots.change(s.id, (x) => x.copyWith(gone: () => null)));
                    }
                    _stop();
                  },
                ),
                GlassButton(
                  icon: Ph.trash,
                  label: 'Delete for good',
                  onTap: () async {
                    if (await act.deleteForGood(picked) && mounted) _stop();
                  },
                ),
              ]
            : [
                GlassButton(
                  icon: Ph.export,
                  label: 'Share',
                  onTap: () => unawaited(
                    // The first one that was taken comes first.
                    openMake(
                      context,
                      ref,
                      picked.reversed.toList(),
                      title: 'Share or make',
                      share: () => act.share(picked),
                    ),
                  ),
                ),
                GlassButton(icon: Ph.heart, label: 'Heart', onTap: () => unawaited(act.heart(picked))),
                if (ref.watch(editCopyProvider) != null)
                  GlassButton(
                    icon: Ph.clipboardText,
                    label: 'Paste settings',
                    onTap: () {
                      unawaited(pasteOnto(context, ref, picked));
                      _stop();
                    },
                  ),
                GlassButton(icon: Ph.dotsThree, label: 'More', onTap: () => unawaited(_more(act, picked))),
                GlassButton(
                  icon: Ph.trash,
                  label: 'Delete',
                  onTap: () {
                    unawaited(act.delete(picked));
                    _stop();
                  },
                ),
              ],
      ),
    );
  }

  Future<void> _more(RollActions act, List<Shot> picked) async {
    final one = picked.length == 1 && !picked.single.isFilm ? picked.single : null;
    final album = widget.album;
    final what = await showYfSheet<Future<void> Function()>(
      context,
      builder: (sheet) {
        Widget row(IconData icon, String title, Future<void> Function() run, [String? detail]) =>
            YfRow(icon: icon, title: title, detail: detail, onTap: () => Navigator.pop(sheet, run));
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (one != null) row(Ph.copy, 'Copy settings', () => _copy(one), 'To put them onto other photos'),
            row(Ph.folderPlus, 'Put into an album', () => _intoAlbum(picked)),
            if (album != null)
              row(Ph.folderMinus, 'Take out of $album', () => _out(picked, album), 'They stay in the roll'),
            row(Ph.lockKey, 'Private album', () async {
              if (await hidePhotos(context, ref, picked) && mounted) _stop();
            }, 'Locked with your code, out of the roll'),
            if (picked.length == 1 && widget.onCover != null)
              row(Ph.imageSquare, 'Make it the cover', () async {
                widget.onCover!(picked.single);
                _stop();
              }),
          ],
        );
      },
    );
    if (what != null && mounted) await what();
  }

  Future<void> _copy(Shot shot) async {
    final recipe = await shot.recipe();
    if (!mounted || !await showCopy(context, ref, recipe) || !mounted) return;
    setState(_picked.clear);
    showYfToast(context, 'Copied. Choose photos and paste.');
  }

  Future<void> _intoAlbum(List<Shot> picked) async {
    final name = await askAlbum(context);
    if (name == null) return;
    final shots = ref.read(shotsProvider.notifier);
    for (final s in picked) {
      await shots.change(s.id, (x) => x.copyWith(albums: {...x.albums, name}.toList()));
    }
    if (!mounted) return;
    _stop();
    showYfToast(context, 'In $name.');
  }

  Future<void> _out(List<Shot> picked, String name) async {
    final shots = ref.read(shotsProvider.notifier);
    for (final s in picked) {
      await shots.change(s.id, (x) => x.copyWith(albums: [...x.albums]..remove(name)));
    }
    if (mounted) _stop();
  }
}

/// How many days a photo stays in the bin.
const binDays = 30;

/// Days until a photo of the bin is gone.
int daysLeft(Shot s, {DateTime? now}) =>
    (binDays - (now ?? DateTime.now()).difference(s.gone ?? DateTime.now()).inDays).clamp(0, binDays);

/// One square of the grid.
class ShotCell extends StatelessWidget {
  const ShotCell(
    this.shot, {
    super.key,
    required this.size,
    required this.onTap,
    required this.onHold,
    this.picking = false,
    this.picked = false,
    this.left,
  });
  final Shot shot;
  final double size;
  final bool picking;
  final bool picked;

  /// Days it has left in the bin.
  final int? left;
  final VoidCallback onTap;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Semantics(
      button: true,
      selected: picking ? picked : null,
      label:
          '${shot.isFilm ? 'Film' : 'Photo'} with ${shot.camera}, ${dayWords(shot.taken)}${shot.heart ? ', with a heart' : ''}'
          '${left == null ? '' : ', ${left == 1 ? 'one day' : '$left days'} left'}',
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onHold,
        onSecondaryTap: onHold,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedPadding(
              duration: pace(context, 160),
              padding: EdgeInsets.all(picked ? 8 : 0),
              child: Hero(
                tag: 'shot-${shot.id}',
                child: SmallPhoto(shot, size: size),
              ),
            ),
            // A small shade, so that signs are seen on snow too.
            if (shot.heart || shot.isFilm || picking || left != null)
              const IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      stops: [0, 0.4],
                      colors: [Paper.shade, Paper.clear],
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 6,
              bottom: 6,
              child: Row(
                spacing: 4,
                children: [
                  if (shot.heart) const Icon(PhFill.heart, size: 14, color: Paper.white),
                  if (shot.isFilm) const Icon(PhFill.play, size: 13, color: Paper.white),
                  if (left != null)
                    Text(
                      '$left d',
                      style: YfType.small.copyWith(color: Paper.white),
                      textScaler: TextScaler.noScaling,
                    ),
                ],
              ),
            ),
            if (picking)
              Positioned(
                right: 6,
                bottom: 6,
                child: Icon(picked ? PhFill.checkCircle : Ph.circle, size: 22, color: picked ? p.accent : Paper.white),
              ),
          ],
        ),
      ),
    );
  }
}
