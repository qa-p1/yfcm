import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/keys.dart';
import '../core/paper.dart';
import '../core/place.dart';
import '../core/seen.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'photo.dart';
import 'world_view.dart';

/// Photos that lie so near to each other on the screen that they are one picture.
@immutable
class Heap {
  const Heap(this.shots, this.at);
  final List<Shot> shots;
  final Offset at;
}

/// Puts photos together that would lie on each other at this scale. `wide` is how large one picture is on the screen.
List<Heap> heaps(List<(Shot, Offset)> all, double scale, {double wide = 62}) {
  final cell = wide / scale;
  final by = <(int, int), int>{};
  final shots = <List<Shot>>[];
  final sum = <Offset>[];
  for (final (s, at) in all) {
    final (x, y) = ((at.dx / cell).floor(), (at.dy / cell).floor());
    int? to;
    var best = cell;
    for (var i = x - 1; i <= x + 1; i++) {
      for (var j = y - 1; j <= y + 1; j++) {
        final h = by[(i, j)];
        if (h == null) continue;
        final far = (sum[h] / shots[h].length.toDouble() - at).distance;
        if (far < best) (to, best) = (h, far);
      }
    }
    if (to == null) {
      by[(x, y)] = shots.length;
      shots.add([s]);
      sum.add(at);
    } else {
      shots[to].add(s);
      sum[to] += at;
    }
  }
  return [for (final (i, s) in shots.indexed) Heap(s, sum[i] / s.length.toDouble())];
}

/// Turns places on, after the system asked the person.
Future<bool> turnPlacesOn(BuildContext context, WidgetRef ref) async {
  final where = ref.read(whereaboutsProvider);
  if (await where.can()) {
    final said = await where.allow();
    if (!context.mounted) return false;
    if (said != 'ok') {
      showYfToast(
        context,
        said == 'off'
            ? 'This device keeps its place from all apps. Switch that on in its settings first.'
            : 'yfcm may not know the place. Allow it in the settings of the system.',
        action: 'Settings',
        onAction: () => unawaited(const MethodChannel('yfcm/capture').invokeMethod<void>('settings')),
      );
      return false;
    }
  }
  ref.remember(placeSetting, true);
  return true;
}

/// Photos on a small map that comes with yfcm. It asks nobody on the net for anything.
class MapPage extends ConsumerStatefulWidget {
  const MapPage({super.key});

  @override
  ConsumerState<MapPage> createState() => _MapPageState();
}

class _MapPageState extends ConsumerState<MapPage> with TickerProviderStateMixin {
  late final _fly = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final _slide = AnimationController.unbounded(vsync: this);
  late final SeenKeeper _keeper;
  Eye? _eye;
  Eye? _from;
  Eye? _to;
  Eye? _slideFrom;
  Offset _slideWay = Offset.zero;
  Size _size = Size.zero;
  double _began = 1;
  Offset _held = Offset.zero;
  WorldPaths? _paths;
  Set<String> _open = const {};

  int _level = -1000;
  Object? _of;
  List<Heap> _heaps = const [];

  @override
  void initState() {
    super.initState();
    _keeper = ref.read(seenProvider.notifier);
    // Photos from elsewhere say in their data where they were taken.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_keeper.ask()));
    _fly.addListener(() => setState(() => _eye = Eye.lerp(_from!, _to!, YfMotion.curve.transform(_fly.value))));
    _slide.addListener(() => setState(() => _eye = _slideFrom!.move(_slideWay * _slide.value, _size)));
  }

  @override
  void dispose() {
    _keeper.enough();
    _fly.dispose();
    _slide.dispose();
    super.dispose();
  }

  void _goTo(Eye to) {
    _slide.stop();
    if (context.yfCalm) return setState(() => _eye = to.within(_size));
    _from = _eye;
    _to = to.within(_size);
    unawaited(_fly.forward(from: 0));
  }

  void _zoom(double by, [Offset? at]) => _goTo(_eye!.zoom(by, at ?? _size.center(Offset.zero), _size));

  /// The heaps are made anew only when the scale has changed by a good part, so pulling the map costs nothing.
  List<Heap> _heapsOf(List<(Shot, Offset)> all) {
    final level = (log(_eye!.scale) / ln2 * 3).floor();
    if (level != _level || !identical(_of, all)) {
      _level = level;
      _of = all;
      _heaps = heaps(all, pow(2, (level + 0.5) / 3).toDouble());
    }
    return _heaps;
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.setting(placeSetting);
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => _open.isEmpty ? context.pop() : setState(() => _open = const {})},
      child: Scaffold(body: on ? _map(context) : _off(context)),
    );
  }

  Widget _off(BuildContext context) => SafeArea(
    child: Stack(
      children: [
        Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 70, 20, 30),
            child: YfEmpty(
              icon: Ph.mapTrifold,
              title: 'Photos on a map',
              detail:
                  'When places are on, yfcm writes into new photos where they were taken. The map comes with yfcm, and nothing '
                  'of it leaves this device. When you share a photo, its place stays out unless you say so.',
              action: YfPrimaryButton(label: 'Turn places on', onTap: () => unawaited(turnPlacesOn(context, ref))),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: YfIconButton(icon: Ph.arrowLeft, label: 'Back', onTap: () => context.pop()),
        ),
      ],
    ),
  );

  Widget _map(BuildContext context) {
    final p = context.yf;
    final world = ref.watch(worldProvider).value;
    final all = ref.watch(_placedProvider);
    final open = [
      for (final (s, _) in all)
        if (_open.contains(s.id)) s,
    ];
    return LayoutBuilder(
      builder: (context, box) {
        if (_size != box.biggest) {
          _size = box.biggest;
          _eye = _eye?.within(_size);
        }
        if (world == null) return ColoredBox(color: p.bg);
        _paths ??= WorldPaths(world);
        _eye ??= Eye.over([for (final a in all) a.$2], _size);
        final eye = _eye!;
        final shown = [
          for (final h in _heapsOf(all))
            if ((Offset.zero & _size).inflate(40).contains(eye.see(h.at, _size))) h,
        ];
        return BackdropGroup(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Listener(
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent) {
                    _fly.stop();
                    setState(() => _eye = eye.zoom(exp(-e.scrollDelta.dy / 300), e.localPosition, _size));
                  }
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _open = const {}),
                  onDoubleTapDown: (d) => _held = d.localPosition,
                  onDoubleTap: () => _zoom(2.4, _held),
                  onScaleStart: (_) {
                    _fly.stop();
                    _slide.stop();
                    _began = 1;
                  },
                  onScaleUpdate: (d) => setState(() {
                    _eye = _eye!.move(d.focalPointDelta, _size).zoom(d.scale / _began, d.localFocalPoint, _size);
                    _began = d.scale;
                  }),
                  onScaleEnd: (d) => _letGo(d.velocity.pixelsPerSecond),
                  child: Semantics(
                    label: YfWords.of('Map with ${counted(all.length, 'photo')}'),
                    child: CustomPaint(
                      painter: WorldPainter(
                        _paths!,
                        eye,
                        p,
                        MediaQuery.textScalerOf(context),
                        covered: [for (final h in shown) Rect.fromCircle(center: eye.see(h.at, _size), radius: 30)],
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
              for (final h in shown)
                Positioned(
                  key: ValueKey(h.shots.first.id),
                  left: eye.see(h.at, _size).dx - 28,
                  top: eye.see(h.at, _size).dy - 28,
                  child: _HeapSign(
                    h,
                    name: world.nameOf(Flat.back(h.at)),
                    on: _open.contains(h.shots.first.id),
                    onTap: () => setState(() => _open = {for (final s in h.shots) s.id}),
                  ),
                ),
              SafeArea(
                minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: () => context.pop()),
                        const Spacer(),
                        GlassButton(
                          icon: Ph.dotsThree,
                          label: 'Places',
                          size: 44,
                          onTap: () => unawaited(showYfSheet<void>(context, builder: (_) => const _PlaceSheet())),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Glass(
                        radius: 24,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _Plain(Ph.plus, 'Closer', () => _zoom(2)),
                            _Plain(Ph.minus, 'Farther', () => _zoom(0.5)),
                            if (all.isNotEmpty)
                              _Plain(
                                Ph.cornersOut,
                                'All photos',
                                () => _goTo(Eye.over([for (final a in all) a.$2], _size)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    AnimatedSwitcher(
                      duration: pace(context, 240),
                      child: open.isNotEmpty
                          ? _Drawer(
                              open,
                              name: world.nameOf(open.first.spot ?? ref.read(spotOfProvider)(open.first)!),
                              onCloser: () => _goTo(
                                Eye.over([
                                  for (final (s, at) in all)
                                    if (_open.contains(s.id)) at,
                                ], _size),
                              ),
                            )
                          : all.isEmpty
                          ? Glass(
                              padding: const EdgeInsets.all(16),
                              child: YfText(
                                'No photo has a place yet. The next ones you take stand here.',
                                style: YfType.body.copyWith(color: p.ink),
                              ),
                            )
                          : const SizedBox(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// The map goes on a little with the speed of the finger.
  void _letGo(Offset speed) {
    if (context.yfCalm || speed.distance < 200) return;
    _slideFrom = _eye!;
    _slideWay = speed / speed.distance;
    unawaited(_slide.animateWith(FrictionSimulation(0.02, 0, min(speed.distance, 4000))));
  }
}

/// The photos that have a place, with where they stand on the flat map.
final _placedProvider = Provider<List<(Shot, Offset)>>((ref) {
  final spot = ref.watch(spotOfProvider);
  return [
    for (final s in ref.watch(rollProvider))
      if (spot(s) case final at? when s.seen > 0) (s, Flat.at(at)),
  ];
});

class _Plain extends StatelessWidget {
  const _Plain(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    label: label,
    onTap: onTap,
    child: SizedBox.square(dimension: 46, child: Icon(icon, size: 20, color: context.yf.ink)),
  );
}

class _HeapSign extends StatelessWidget {
  const _HeapSign(this.heap, {required this.name, required this.on, required this.onTap});
  final Heap heap;
  final String name;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final n = heap.shots.length;
    return Tap(
      label: '$name, ${counted(n, 'photo')}',
      round: 14,
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: on ? p.accent : Paper.white, width: 2.5),
              boxShadow: const [BoxShadow(color: Paper.shade, blurRadius: 8, offset: Offset(0, 2))],
            ),
            child: ClipRRect(borderRadius: BorderRadius.circular(11.5), child: SmallPhoto(heap.shots.first, size: 56)),
          ),
          if (n > 1)
            Positioned(
              right: -6,
              top: -6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(10)),
                child: YfText(
                  n > 999 ? '999+' : '$n',
                  textScaler: TextScaler.noScaling,
                  style: YfType.small.copyWith(color: p.onAccent),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The photos of one place.
class _Drawer extends StatelessWidget {
  const _Drawer(this.shots, {required this.name, required this.onCloser});
  final List<Shot> shots;
  final String name;
  final VoidCallback onCloser;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Glass(
      key: ValueKey(shots.first.id),
      radius: 20,
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.strong.copyWith(color: p.ink),
                    ),
                    YfText(
                      '${counted(shots.length, 'photo')}, ${spanWords(shots.last.taken, shots.first.taken)}',
                      style: YfType.caption.copyWith(color: p.inkSoft),
                    ),
                  ],
                ),
              ),
              _Plain(Ph.magnifyingGlassPlus, 'Go there', onCloser),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: shots.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, i) => Tap(
                label: 'Photo from ${dayWords(shots[i].taken)}',
                round: 12,
                tip: false,
                onTap: () => unawaited(context.push('/roll/${shots[i].id}', extra: [for (final s in shots) s.id])),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox.square(
                    dimension: 76,
                    child: Hero(tag: 'shot-${shots[i].id}', child: SmallPhoto(shots[i], size: 76)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether places are written, and taking them out of all photos again.
class _PlaceSheet extends ConsumerWidget {
  const _PlaceSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final can = ref.watch(canPlaceProvider).value ?? false;
    final n = ref.watch(shotsProvider.select((l) => l.where((s) => s.spot != null).length));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        YfText('Places', style: YfType.heading.copyWith(color: p.ink)),
        YfSwitchRow(
          icon: Ph.mapPin,
          title: 'Places',
          detail: can
              ? 'New photos remember where they were taken.'
              : 'This computer does not know where it is. Photos that bring their place along are shown.',
          value: ref.setting(placeSetting),
          onChanged: (v) {
            if (v) {
              unawaited(turnPlacesOn(context, ref));
            } else {
              ref.remember(placeSetting, false);
              Navigator.pop(context);
            }
          },
        ),
        if (n > 0)
          YfQuietButton(
            label: 'Take the place out of ${counted(n, 'photo')}',
            icon: Ph.eraser,
            onTap: () async {
              final shots = ref.read(shotsProvider.notifier);
              for (final s in [...ref.read(shotsProvider)]) {
                if (s.spot == null) continue;
                await shots.change(s.id, (x) => x.copyWith(rest: {...x.rest}..remove('place')));
              }
              if (context.mounted) Navigator.pop(context);
            },
          ),
        YfText(
          'Made with Natural Earth. The map is a file in yfcm and is never fetched.',
          style: YfType.caption.copyWith(color: p.inkSoft),
        ),
      ],
    );
  }
}
