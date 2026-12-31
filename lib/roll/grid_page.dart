import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/albums.dart';
import '../core/edits.dart';
import '../core/look/pieces.dart';
import '../core/paper.dart';
import '../core/shots.dart';
import '../core/waiting.dart';
import '../core/widgets/album_sheet.dart';
import '../core/widgets/copy_sheet.dart';
import '../core/widgets/glass.dart';
import 'actions.dart';
import 'bring_in.dart';
import 'make_sheet.dart';
import 'photo.dart';

enum _Show { all, hearts, bin }

/// All photos by day. A held finger starts choosing several.
class GridPage extends ConsumerStatefulWidget {
  const GridPage({super.key});

  @override
  ConsumerState<GridPage> createState() => _GridPageState();
}

class _GridPageState extends ConsumerState<GridPage> {
  var _show = _Show.all;
  String? _album;
  final _picked = <String>{};
  bool _picking = false;
  double _columns = 0;
  double _from = 0;

  void _pick(Shot s) => setState(() {
    _picking = true;
    if (!_picked.remove(s.id)) _picked.add(s.id);
  });

  void _stop() => setState(() {
    _picking = false;
    _picked.clear();
  });

  @override
  Widget build(BuildContext context) {
    final waits = ref.watch(waitsProvider);
    final all = ref.watch(shotsProvider).where((s) => !waits.contains(s.id));
    final shots = [
      for (final s in all)
        if (switch (_show) {
          _Show.all => s.gone == null,
          _Show.hearts => s.gone == null && s.heart,
          _Show.bin => s.gone != null,
        })
          if (_album == null || s.albums.contains(_album)) s,
    ];
    final albums = ref.watch(albumNamesProvider);
    if (_album != null && !albums.contains(_album)) _album = null;
    final p = context.yf;
    final wide = MediaQuery.sizeOf(context).width;
    if (_columns == 0) _columns = (wide / 130).clamp(3, 9).roundToDouble();
    final columns = _columns.round();
    final days = <String, List<Shot>>{};
    for (final s in shots) {
      (days[dayWords(s.taken)] ??= []).add(s);
    }
    final picked = [
      for (final s in shots)
        if (_picked.contains(s.id)) s,
    ];
    final act = RollActions(context, ref);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => _picking ? _stop() : context.pop(),
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () => setState(() {
          _picking = true;
          _picked.addAll(shots.map((s) => s.id));
        }),
      },
      child: Focus(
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
                    child: CustomScrollView(
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, 8),
                          sliver: SliverToBoxAdapter(
                            child: Row(
                              children: [
                                GlassButton(
                                  icon: Ph.caretLeft,
                                  label: 'Back to the camera',
                                  size: 44,
                                  onTap: context.pop,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      _picking ? '${picked.length} chosen' : 'Photos',
                                      style: YfType.heading.copyWith(color: p.ink),
                                    ),
                                  ),
                                ),
                                if (!_picking) ...[
                                  GlassButton(
                                    icon: Ph.folder,
                                    label: 'Albums',
                                    size: 44,
                                    on: ref.watch(albumProvider) != null,
                                    value: ref.watch(albumProvider)?.name,
                                    onTap: () => unawaited(showAlbums(context)),
                                  ),
                                  const SizedBox(width: 6),
                                  GlassButton(
                                    icon: Ph.plus,
                                    label: 'Bring photos in',
                                    size: 44,
                                    onTap: () => unawaited(bringIn(context, ref)),
                                  ),
                                ],
                                if (shots.isNotEmpty)
                                  Tap(
                                    label: _picking ? 'Done' : 'Choose',
                                    onTap: _picking ? _stop : () => setState(() => _picking = true),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12),
                                      child: Text(
                                        _picking ? 'Done' : 'Choose',
                                        style: YfType.strong.copyWith(color: p.accentText),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          sliver: SliverToBoxAdapter(
                            child: YfSegmented<_Show>(
                              value: _show,
                              onChanged: (v) => setState(() {
                                _show = v;
                                _picked.clear();
                              }),
                              values: _Show.values,
                              labels: const ['All', 'Hearts', 'Bin'],
                            ),
                          ),
                        ),
                        if (_show == _Show.all && waits.isNotEmpty)
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                            sliver: SliverToBoxAdapter(
                              child: Tap(
                                label: waits.length == 1 ? 'One photo waits' : '${waits.length} photos wait',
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
                                        child: Text(
                                          waits.length == 1 ? 'One photo waits' : '${waits.length} photos wait',
                                          style: YfType.strong.copyWith(color: p.ink),
                                        ),
                                      ),
                                      Icon(Ph.caretRight, size: 16, color: p.inkFaint),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (albums.isNotEmpty)
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 0, 4),
                            sliver: SliverToBoxAdapter(
                              child: Chips<String>(
                                label: 'Album',
                                values: {'': 'All albums', for (final a in albums) a: a},
                                selected: _album ?? '',
                                onTap: (a) => setState(() {
                                  _album = a.isEmpty ? null : a;
                                  _picked.clear();
                                }),
                              ),
                            ),
                          ),
                        if (shots.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: YfEmpty(
                              icon: switch (_show) {
                                _Show.all => Ph.images,
                                _Show.hearts => Ph.heart,
                                _Show.bin => Ph.trash,
                              },
                              title: switch (_show) {
                                _Show.all => 'No photos yet',
                                _Show.hearts => 'No hearts yet',
                                _Show.bin => 'The bin is empty',
                              },
                              detail: switch (_show) {
                                _Show.all => 'Take one, and it stands here.',
                                _Show.hearts => 'Give one to a photo you like.',
                                _Show.bin => 'Deleted photos stay here for 30 days.',
                              },
                            ),
                          ),
                        for (final d in days.entries) ...[
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                            sliver: SliverToBoxAdapter(
                              child: Semantics(
                                header: true,
                                child: Text(d.key, style: YfType.title.copyWith(color: p.ink)),
                              ),
                            ),
                          ),
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            sliver: SliverGrid.builder(
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                mainAxisSpacing: 2,
                                crossAxisSpacing: 2,
                              ),
                              itemCount: d.value.length,
                              itemBuilder: (_, i) => _Cell(
                                d.value[i],
                                size: wide / columns,
                                picking: _picking,
                                picked: _picked.contains(d.value[i].id),
                                onTap: () => _picking || _show == _Show.bin
                                    ? _pick(d.value[i])
                                    : unawaited(context.push('/roll/${d.value[i].id}')),
                                onHold: () {
                                  HapticFeedback.mediumImpact();
                                  _pick(d.value[i]);
                                },
                              ),
                            ),
                          ),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: 120)),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: MediaQuery.paddingOf(context).bottom + 14,
                  child: AnimatedSwitcher(
                    duration: pace(context, 240),
                    child: !_picking || picked.isEmpty ? const SizedBox() : Center(child: _bar(act, picked)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bar(RollActions act, List<Shot> picked) {
    final shots = ref.read(shotsProvider.notifier);
    return Glass(
      radius: 30,
      padding: const EdgeInsets.all(6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: _show == _Show.bin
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
                GlassButton(icon: Ph.trash, label: 'Delete for good', onTap: () => unawaited(_forGood(picked))),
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
                GlassButton(icon: Ph.dotsThree, label: 'More', onTap: () => unawaited(_more(picked))),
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

  Future<void> _more(List<Shot> picked) async {
    final one = picked.length == 1 && !picked.single.isFilm ? picked.single : null;
    final what = await showYfSheet<String>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (one != null)
            YfRow(
              icon: Ph.copy,
              title: 'Copy settings',
              detail: 'To put them onto other photos',
              onTap: () => Navigator.pop(context, 'copy'),
            ),
          YfRow(icon: Ph.folderPlus, title: 'Put into an album', onTap: () => Navigator.pop(context, 'album')),
          if (_album != null)
            YfRow(
              icon: Ph.folderMinus,
              title: 'Take out of $_album',
              detail: 'They stay in the roll',
              onTap: () => Navigator.pop(context, 'out'),
            ),
        ],
      ),
    );
    if (what == null || !mounted) return;
    final shots = ref.read(shotsProvider.notifier);
    switch (what) {
      case 'copy':
        final recipe = await one!.recipe();
        if (!mounted || !await showCopy(context, ref, recipe) || !mounted) return;
        setState(_picked.clear);
        showYfToast(context, 'Copied. Choose photos and paste.');
      case 'album':
        final name = await askAlbum(context);
        if (name == null) return;
        for (final s in picked) {
          await shots.change(s.id, (x) => x.copyWith(albums: {...x.albums, name}.toList()));
        }
        if (mounted) {
          _stop();
          showYfToast(context, 'In $name.');
        }
      case 'out':
        final name = _album;
        for (final s in picked) {
          await shots.change(s.id, (x) => x.copyWith(albums: [...x.albums]..remove(name)));
        }
        if (mounted) _stop();
    }
  }

  Future<void> _forGood(List<Shot> picked) async {
    final n = picked.length;
    final yes = await showYfSheet<bool>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            n == 1 ? 'Delete this photo for good?' : 'Delete $n photos for good?',
            style: YfType.heading.copyWith(color: context.yf.ink),
          ),
          Text(
            'The originals go as well. Finished photos in your photo library stay.',
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
          YfPrimaryButton(label: 'Delete for good', onTap: () => Navigator.pop(context, true)),
          YfQuietButton(label: 'Keep', onTap: () => Navigator.pop(context, false)),
        ],
      ),
    );
    if (yes != true) return;
    await ref.read(shotsProvider.notifier).remove(picked);
    if (mounted) _stop();
  }
}

class _Cell extends StatelessWidget {
  const _Cell(
    this.shot, {
    required this.size,
    required this.picking,
    required this.picked,
    required this.onTap,
    required this.onHold,
  });
  final Shot shot;
  final double size;
  final bool picking;
  final bool picked;
  final VoidCallback onTap;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Semantics(
      button: true,
      selected: picking ? picked : null,
      label: 'Photo with ${shot.camera}, ${dayWords(shot.taken)}${shot.heart ? ', with a heart' : ''}',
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
            if (shot.heart)
              const Positioned(left: 6, bottom: 6, child: Icon(PhFill.heart, size: 14, color: Paper.white)),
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
