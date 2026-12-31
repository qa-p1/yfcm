import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/closet.dart';
import '../core/keys.dart';
import '../core/paper.dart';
import '../core/shots.dart';
import '../core/burst.dart';
import '../core/film/plays.dart';
import '../core/widgets/film_view.dart';
import '../core/widgets/glass.dart';
import 'actions.dart';
import 'burst_page.dart';
import 'make_sheet.dart';
import 'moment_page.dart';
import 'photo.dart';

/// One photo on black ground. Sideways to the next, down to go back, two fingers together for all of them.
class RollPage extends ConsumerStatefulWidget {
  const RollPage({super.key, required this.start, this.within});
  final String start;

  /// The photos to go through, in this order, when it is not the whole roll: an album, a place, what a search found.
  final List<String>? within;

  /// The photos of this page out of the whole roll.
  List<Shot> of(List<Shot> roll) {
    if (within == null) return roll;
    final all = {for (final s in roll) s.id: s};
    return [for (final id in within!) ?all[id]];
  }

  @override
  ConsumerState<RollPage> createState() => _RollPageState();
}

class _RollPageState extends ConsumerState<RollPage> with SingleTickerProviderStateMixin {
  late String _id = widget.start;
  late final PageController _pages;
  final _strip = ScrollController();
  bool _bare = false;
  bool _close = false;
  double _down = 0;
  bool _left = false;

  static const _cell = 36.0;

  @override
  void initState() {
    super.initState();
    final at = widget.of(ref.read(rollProvider)).indexWhere((s) => s.id == _id);
    _pages = PageController(initialPage: at < 0 ? 0 : at);
    _pages.addListener(_follow);
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
  }

  @override
  void dispose() {
    _pages.dispose();
    _strip.dispose();
    super.dispose();
  }

  /// The strip goes with the pages.
  void _follow() {
    if (_strip.hasClients && _pages.hasClients && _pages.position.haveDimensions) {
      _strip.jumpTo((_pages.page! * _cell).clamp(0, _strip.position.maxScrollExtent));
    }
  }

  void _toGrid() {
    if (_left) return;
    _left = true;
    // From an album or a search the way back leads to those photos already.
    widget.within == null ? context.pushReplacement('/roll') : context.pop();
  }

  void _go(int by) {
    final to = (_pages.page ?? 0).round() + by;
    if (to < 0 || to >= widget.of(ref.read(rollProvider)).length) return;
    unawaited(_pages.animateToPage(to, duration: pace(context, 260), curve: YfMotion.curve));
  }

  DateTime _wheeled = DateTime(0);
  void _wheel(int by) {
    // A touchpad sends many small steps for one push.
    final now = DateTime.now();
    if (now.difference(_wheeled) < const Duration(milliseconds: 220)) return;
    _wheeled = now;
    _go(by);
  }

  @override
  Widget build(BuildContext context) {
    final roll = widget.of(ref.watch(rollProvider));
    if (roll.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && context.canPop() && !_left) {
          _left = true;
          context.pop();
        }
      });
      return const ColoredBox(color: Paper.black);
    }
    var at = roll.indexWhere((s) => s.id == _id);
    if (at < 0) at = ((_pages.hasClients ? _pages.page : null) ?? 0).round().clamp(0, roll.length - 1);
    final shot = roll[at];
    final gone = (_down.abs() / 300).clamp(0.0, 1.0);
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: Builder(builder: (context) => _page(context, roll, at, shot, RollActions(context, ref), gone)),
    );
  }

  Widget _page(BuildContext context, List<Shot> roll, int at, Shot shot, RollActions act, double gone) => KeyBinds(
    autofocus: true,
    binds: {
      YfKey.nextPhoto: (_) => _go(1),
      YfKey.photoBefore: (_) => _go(-1),
      YfKey.back: (_) => context.pop(),
      YfKey.heart: (_) => unawaited(act.heart([shot])),
      YfKey.details: (_) => unawaited(act.details(shot)),
      YfKey.share: (_) => unawaited(act.share([shot])),
      YfKey.versions: (_) => unawaited(context.push('/compare/${shot.id}')),
      YfKey.edit: (_) => unawaited(context.push('/${shot.isFilm ? 'cut' : 'edit'}/${shot.id}')),
      if (shot.asFilmed)
        YfKey.play: (_) => unawaited(ref.read(filmPlayProvider(shot.id).notifier).toggle())
      else if (!shot.isFilm) ...{
        YfKey.looks: (_) => unawaited(context.push('/all/${shot.id}')),
        if (shot.lives) YfKey.play: (_) => unawaited(ref.read(filmPlayProvider(shot.id).notifier).once()),
      },
      YfKey.all: (_) => _toGrid(),
      YfKey.delete: (_) => unawaited(act.delete([shot])),
    },
    child: Listener(
      // The wheel goes from photo to photo, as the arrows do.
      onPointerSignal: (e) {
        if (e is PointerScrollEvent && !_close && e.scrollDelta.dy.abs() > 4) _wheel(e.scrollDelta.dy > 0 ? 1 : -1);
      },
      child: Scaffold(
        backgroundColor: Paper.black.withValues(alpha: 1 - gone * 0.8),
        body: BackdropGroup(
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  onVerticalDragUpdate: _close ? null : (d) => setState(() => _down += d.delta.dy),
                  onVerticalDragEnd: _close
                      ? null
                      : (d) {
                          final v = d.velocity.pixelsPerSecond.dy;
                          if (_down > 110 || (_down > 20 && v > 700)) return context.pop();
                          if (_down < -70 || v < -900) unawaited(act.details(shot));
                          setState(() => _down = 0);
                        },
                  child: AnimatedContainer(
                    duration: _down == 0 ? pace(context, 240) : Duration.zero,
                    curve: YfMotion.curve,
                    transformAlignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..translateByDouble(0, _down > 0 ? _down : _down * 0.4, 0, 1)
                      ..scaleByDouble(1 - gone * 0.25, 1 - gone * 0.25, 1, 1),
                    child: PageView.builder(
                      controller: _pages,
                      physics: _close ? const NeverScrollableScrollPhysics() : null,
                      itemCount: roll.length,
                      onPageChanged: (i) => setState(() {
                        _id = roll[i].id;
                        _close = false;
                      }),
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: LargePhoto(
                          roll[i],
                          key: ValueKey(roll[i].id),
                          onZoom: (c) => setState(() => _close = c),
                          onTap: () => setState(() => _bare = !_bare),
                          onPinchOut: _toGrid,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _bars(context, roll, at, shot, act, hidden: _bare || _down != 0),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _bars(BuildContext context, List<Shot> roll, int at, Shot shot, RollActions act, {required bool hidden}) {
    final p = context.yf;
    String two(int n) => '$n'.padLeft(2, '0');
    return IgnorePointer(
      ignoring: hidden,
      child: AnimatedOpacity(
        opacity: hidden ? 0 : 1,
        duration: pace(context, 180),
        child: SafeArea(
          minimum: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            children: [
              Row(
                children: [
                  GlassButton(icon: Ph.caretLeft, label: 'Back to the camera', size: 44, onTap: context.pop),
                  Expanded(
                    child: Column(
                      children: [
                        Text(dayWords(shot.taken), style: YfType.strong.copyWith(color: p.ink)),
                        Text(
                          '${two(shot.taken.hour)}:${two(shot.taken.minute)}  ${ref.watch(cameraNameProvider(shot.camera))}',
                          style: YfType.caption.copyWith(color: p.inkSoft),
                        ),
                      ],
                    ),
                  ),
                  GlassButton(icon: Ph.gridNine, label: 'All photos', size: 44, onTap: _toGrid),
                ],
              ),
              const Spacer(),
              if (shot.burst.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: BurstBadge(shot)),
              if (shot.lives) Padding(padding: const EdgeInsets.only(bottom: 10), child: MomentBar(shot)),
              if (shot.isFilm)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: FilmBar(shot, key: ValueKey(shot.id)),
                  ),
                ),
              SizedBox(
                height: 44,
                child: LayoutBuilder(
                  builder: (context, box) => ListView.builder(
                    controller: _strip,
                    scrollDirection: Axis.horizontal,
                    itemExtent: _cell,
                    padding: EdgeInsets.symmetric(horizontal: box.maxWidth / 2 - _cell / 2),
                    itemCount: roll.length,
                    itemBuilder: (_, i) => Semantics(
                      button: true,
                      label: 'Photo ${i + 1}',
                      child: GestureDetector(
                        onTap: () => _pages.jumpToPage(i),
                        child: AnimatedPadding(
                          duration: pace(context, 160),
                          padding: EdgeInsets.symmetric(horizontal: i == at ? 0 : 3, vertical: i == at ? 0 : 5),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SmallPhoto(roll[i], size: 44),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  GlassButton(
                    icon: Ph.export,
                    label: 'Share',
                    onTap: () => unawaited(openMake(context, ref, [shot], title: 'Share')),
                  ),
                  GlassButton(
                    icon: shot.heart ? PhFill.heart : Ph.heart,
                    label: shot.heart ? 'Take the heart away' : 'Heart',
                    on: shot.heart,
                    onTap: () => unawaited(act.heart([shot])),
                  ),
                  if (!shot.isFilm)
                    GlassButton(
                      icon: Ph.squaresFour,
                      label: 'All looks on this photo',
                      onTap: () => unawaited(context.push('/all/${shot.id}')),
                    ),
                  if (!shot.isFilm)
                    GlassButton(
                      icon: Ph.squaresFour,
                      label: 'All looks on this photo',
                      onTap: () => unawaited(context.push('/all/${shot.id}')),
                    ),
                  GlassButton(
                    icon: shot.isFilm ? Ph.scissors : Ph.slidersHorizontal,
                    label: 'Edit',
                    onTap: () => unawaited(context.push('/${shot.isFilm ? 'cut' : 'edit'}/${shot.id}')),
                  ),
                  if (context.yfWide && !shot.isFilm)
                    GlassButton(
                      icon: Ph.columns,
                      label: 'Side by side',
                      onTap: () => unawaited(context.push('/compare/${shot.id}')),
                    ),
                  GlassButton(icon: Ph.info, label: 'Details', onTap: () => unawaited(act.details(shot))),
                  GlassButton(icon: Ph.trash, label: 'Delete', onTap: () => unawaited(act.delete([shot]))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
