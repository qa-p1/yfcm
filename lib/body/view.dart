import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/live.dart';
import '../core/looks.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/waiting.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';
import 'painter.dart';
import 'picture.dart';

/// The back of the camera in use as the whole page. The live picture stands in its window, and its own shutter, dials,
/// switches and levers do the work. Pulled to the side, the next camera comes.
class BodyViewPage extends ConsumerStatefulWidget {
  const BodyViewPage({super.key, required this.picture, required this.onControls, this.covered = false});

  /// The live picture with everything that fingers do on it.
  final Widget picture;
  final VoidCallback onControls;

  /// A panel lies over the page, so nothing here is for fingers or for a screen reader.
  final bool covered;

  @override
  ConsumerState<BodyViewPage> createState() => _BodyViewPageState();
}

class _BodyViewPageState extends ConsumerState<BodyViewPage> {
  PageController? _pages;
  double _part = 1;
  List<Camera> _row = const [];

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  void _step(int by) {
    final to = (_pages!.page ?? 0).round() + by;
    if (to < 0 || to >= _row.length) return;
    unawaited(_pages!.animateToPage(to, duration: pace(context, 360), curve: YfMotion.curve));
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(chosenProvider);
    if (now == null) return const SizedBox();
    final hearts = ref.watch(heartsProvider);
    // The favourites, and the one in use before them when it has no heart. It stays while one goes through the row.
    final stranger = hearts.any((h) => h.id == now.id) ? _row.where((c) => !hearts.contains(c)).firstOrNull : now;
    _row = [?stranger, ...hearts];
    final at = max(0, _row.indexWhere((c) => c.id == now.id));
    _pages ??= PageController(initialPage: at, viewportFraction: _part);
    // Somebody chose another one on the shelf or with a key.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages!.hasClients || _pages!.position.isScrollingNotifier.value) return;
      final far = at - (_pages!.page ?? 0).round();
      if (far.abs() == 1 && !context.yfCalm) {
        unawaited(_pages!.animateToPage(at, duration: pace(context, 360), curve: YfMotion.curve));
      } else if (far != 0) {
        _pages!.jumpToPage(at);
      }
    });
    final ratio = ref.watch(shooterProvider.select((s) => s.ratio));
    final live = ref.watch(shooterProvider.select((s) => s.live));
    final side = MediaQuery.paddingOf(context);

    Widget window(Widget child) => ColoredBox(
      color: BodyColours.black,
      child: Center(
        child: AspectRatio(aspectRatio: ratio, child: child),
      ),
    );
    final p = context.yf;
    return IgnorePointer(
      ignoring: widget.covered,
      child: ExcludeSemantics(
        excluding: widget.covered,
        child: Padding(
          padding: side,
          child: Column(
            children: [
              SizedBox(
                height: 48,
                child: Row(
                  children: [
                    const SizedBox(width: 6),
                    Tap(
                      label: 'The camera before',
                      onTap: at > 0 ? () => _step(-1) : null,
                      child: Icon(Ph.caretLeft, size: 18, color: at > 0 ? p.ink : p.inkFaint),
                    ),
                    Tap(
                      label: 'The next camera',
                      onTap: at < _row.length - 1 ? () => _step(1) : null,
                      child: Icon(Ph.caretRight, size: 18, color: at < _row.length - 1 ? p.ink : p.inkFaint),
                    ),
                    Expanded(
                      child: Tap(
                        label: 'Cameras',
                        value: now.name,
                        round: 14,
                        tip: false,
                        onTap: () => context.push('/shelf'),
                        child: AnimatedSwitcher(
                          duration: pace(context, 200),
                          child: Text.rich(
                            TextSpan(
                              text: now.name,
                              style: YfType.strong.copyWith(color: p.ink),
                              children: [
                                TextSpan(
                                  text: '  ${now.year}',
                                  style: YfType.caption.copyWith(color: p.inkSoft),
                                ),
                              ],
                            ),
                            key: ValueKey(now.id),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 44),
                    Tap(
                      label: 'Leave the body view',
                      onTap: () => ref.remember(bodyViewSetting, false),
                      child: Icon(Ph.frameCorners, size: 20, color: p.ink),
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    // Turned on its side when the page and the picture lie.
                    final lies = box.maxWidth > box.maxHeight * 1.1 && ratio > 1;
                    // Where there is room beside it, the neighbours look in from both sides.
                    final body = BodySide.back.size, one = lies ? 1 / body.aspectRatio : body.aspectRatio;
                    final wide = min(box.maxWidth, box.maxHeight * one) + 56;
                    final part = wide * 1.35 < box.maxWidth ? wide / box.maxWidth : 1.0;
                    if ((part - _part).abs() > 0.001) {
                      _part = part;
                      final old = _pages!;
                      _pages = PageController(initialPage: at, viewportFraction: part);
                      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
                    }
                    return ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context)
                          .copyWith(dragDevices: PointerDeviceKind.values.toSet(), scrollbars: false),
                      child: PageView.builder(
                        controller: _pages,
                        itemCount: _row.length,
                        onPageChanged: (i) {
                          if (_row[i].id == ref.read(chosenProvider)?.id) return;
                          HapticFeedback.selectionClick();
                          ref.read(chosenProvider.notifier).use(_row[i], way: i > at ? 1 : -1);
                        },
                        itemBuilder: (context, i) {
                          final c = _row[i], mine = c.id == now.id;
                          final picture = mine
                              ? widget.picture
                              : live == null
                              ? const SizedBox()
                              : LiveView(live);
                          final body = WorkingBack(
                            key: ValueKey(c.id),
                            camera: c,
                            works: mine,
                            onControls: widget.onControls,
                            child: window(lies ? RotatedBox(quarterTurns: 1, child: picture) : picture),
                          );
                          final whole = Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                            child: lies ? RotatedBox(quarterTurns: 3, child: body) : body,
                          );
                          if (part == 1) return whole;
                          return AnimatedOpacity(
                            duration: pace(context),
                            opacity: mine ? 1 : 0.45,
                            child: GestureDetector(
                              excludeFromSemantics: true,
                              onTap: mine ? null : () => _step(i > at ? 1 : -1),
                              child: whole,
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One back whose parts can be pressed, turned and pulled.
class WorkingBack extends ConsumerStatefulWidget {
  const WorkingBack({
    super.key,
    required this.camera,
    required this.child,
    required this.onControls,
    this.works = true,
  });
  final Camera camera;
  final Widget child;
  final VoidCallback onControls;

  /// False for a body that only passes by.
  final bool works;

  @override
  ConsumerState<WorkingBack> createState() => _WorkingBackState();
}

class _WorkingBackState extends ConsumerState<WorkingBack> with TickerProviderStateMixin {
  final _moves = <BodyUse, AnimationController>{};

  /// What each finger does on its part. There can be several: one turns a dial while another one shoots.
  final _held = <BodyUse, _Hold>{};

  @override
  void dispose() {
    for (final h in _held.values) {
      h.again?.cancel();
    }
    for (final m in _moves.values) {
      m.dispose();
    }
    super.dispose();
  }

  Shooter get _shooter => ref.read(shooterProvider.notifier);

  AnimationController _move(BodyUse use) => _moves[use] ??= AnimationController.unbounded(vsync: this)
    ..addListener(() {
      if (mounted) setState(() {});
    });

  /// A part goes to a place by itself, on the spring of yfcm.
  void _go(BodyUse use, double to, {bool quick = false}) {
    final m = _move(use);
    if (context.yfCalm) {
      m.value = to;
    } else if (quick) {
      unawaited(m.animateTo(to, duration: const Duration(milliseconds: 70), curve: Curves.easeOut));
    } else {
      unawaited(m.animateWith(SpringSimulation(spring, m.value, to, 0)));
    }
  }

  // ---- what each part does

  static const _flashes = ['off', 'auto', 'on'];

  int get _flash {
    final at = ref.read(settingsProvider).pick(flashSetting);
    return at == 'always' ? 2 : max(0, _flashes.indexOf(at));
  }

  /// Where a part rests: what it sets decides, so that it is right after another way changed it.
  double _rest(BodyControl c) => switch (c.use) {
    BodyUse.flash => _flash / 2,
    BodyUse.light when c.kind == BodyKind.dial => ref.read(shooterProvider).ev / 3,
    BodyUse.turn when c.kind == BodyKind.toggle => ref.read(shooterProvider).isFront ? 1 : 0,
    _ => 0,
  };

  void _act(BodyControl c, [int way = 1]) {
    switch (c.use) {
      case BodyUse.shutter:
        HapticFeedback.mediumImpact();
        _shooter.press();
      case BodyUse.flash:
        HapticFeedback.selectionClick();
        ref.remember(flashSetting, _flashes[(_flash + way) % 3]);
      case BodyUse.light:
        HapticFeedback.selectionClick();
        _shooter.light(((ref.read(shooterProvider).ev * 3).round() + way) / 3);
      case BodyUse.lens:
        HapticFeedback.selectionClick();
        _nextLens(way);
      case BodyUse.roll:
        HapticFeedback.selectionClick();
        if (ref.read(newestWaitsProvider)) {
          unawaited(context.push('/waiting'));
        } else if (ref.read(rollProvider).firstOrNull case final last?) {
          unawaited(context.push('/roll/${last.id}'));
        } else {
          showYfToast(context, 'No photos yet.');
        }
      case BodyUse.turn:
        HapticFeedback.mediumImpact();
        unawaited(_shooter.turnAround());
      case BodyUse.cameras:
        HapticFeedback.selectionClick();
        unawaited(context.push('/shelf'));
      case BodyUse.controls:
        HapticFeedback.selectionClick();
        widget.onControls();
    }
  }

  void _nextLens(int way) {
    final s = ref.read(shooterProvider);
    final all = ({
      for (final l in s.here) l.factor,
      1.0,
      2.0,
    }.toList()..sort()).where((f) => f >= s.least && f <= s.most).toList();
    if (all.isEmpty) return;
    final at = all.lastIndexWhere((f) => f <= s.zoom + 0.01);
    final to = at + way;
    _shooter.zoom(all[to >= all.length ? 0 : max(0, to)]);
  }

  // ---- what a finger does

  void _down(BodyControl c, Offset at, Size size) {
    // A second finger on the same part starts anew.
    _held.remove(c.use)?.again?.cancel();
    final h = _held[c.use] = _Hold(at, _move(c.use).value);
    switch (c.kind) {
      case BodyKind.button:
        _go(c.use, 1, quick: true);
        // The shutter works when the finger lands, everything else when it leaves.
        if (c.use == BodyUse.shutter) {
          h.done = true;
          _act(c);
        }
      case BodyKind.lever:
        if (c.use == BodyUse.shutter) {
          h.done = true;
          _go(c.use, 1, quick: true);
          _act(c);
        }
      case BodyKind.rocker:
        final way = _side(at, size);
        _go(c.use, way.toDouble(), quick: true);
        _rock(c, way);
        // Held, it goes on.
        h.again = Timer.periodic(const Duration(milliseconds: 260), (_) => _rock(c, way));
      case BodyKind.dial:
        h.click = (h.start * 9).round();
      case BodyKind.toggle:
    }
  }

  static int _side(Offset at, Size size) =>
      (size.width >= size.height ? at.dx > size.width / 2 : at.dy < size.height / 2) ? 1 : -1;

  void _rock(BodyControl c, int way) {
    if (c.use == BodyUse.lens) {
      _shooter.zoom(ref.read(shooterProvider).zoom * (way > 0 ? 1.12 : 1 / 1.12));
      HapticFeedback.selectionClick();
    } else {
      _act(c, way);
      if (c.use != BodyUse.light) _held[c.use]?.again?.cancel();
    }
  }

  void _pull(BodyControl c, Offset at, Size size) {
    final h = _held[c.use];
    if (h == null) return;
    final way = at - h.from;
    if (way.distance > 6) h.moved = true;
    // To the right and up is more.
    final by = way.dx.abs() > way.dy.abs() ? way.dx : -way.dy;
    switch (c.kind) {
      case BodyKind.dial:
        final to = (h.start + by / max(90, size.longestSide * 1.6)).clamp(-1.0, 1.0);
        _move(c.use).value = to;
        final click = (to * 9).round();
        if (click == h.click) return;
        final step = click > h.click ? 1 : -1;
        h.click = click;
        if (c.use == BodyUse.light) {
          // A third of a step for each click, and nothing in the middle.
          HapticFeedback.selectionClick();
          _shooter.light(click / 3);
        } else if (c.use == BodyUse.lens) {
          HapticFeedback.selectionClick();
          _shooter.zoom(ref.read(shooterProvider).zoom * (step > 0 ? 1.18 : 1 / 1.18));
        } else if (click.abs() % 4 == 0) {
          _act(c, step);
        }
      case BodyKind.lever:
        if (h.done && c.use == BodyUse.shutter) return;
        final to = (way.distance / max(40, size.longestSide * 0.8)).clamp(0.0, 1.0);
        _move(c.use).value = to;
        if (to > 0.7 && !h.done) {
          h.done = true;
          _act(c);
        }
      case BodyKind.toggle:
        final places = max(2, c.places);
        final step = max(16, size.longestSide / places);
        _move(c.use).value = (h.start + by / step / (places - 1)).clamp(0.0, 1.0);
      case BodyKind.button || BodyKind.rocker:
    }
  }

  void _up(BodyControl c, {bool gone = false}) {
    final h = _held.remove(c.use);
    if (h == null) return;
    h.again?.cancel();
    switch (c.kind) {
      case BodyKind.button:
        if (!h.done && !gone) _act(c);
      case BodyKind.lever:
        // A tap pulls it once.
        if (!h.done && !h.moved && !gone) {
          _act(c);
          if (!context.yfCalm) {
            final m = _move(c.use);
            unawaited(
              m.animateTo(1, duration: const Duration(milliseconds: 130), curve: Curves.easeOut).then((_) {
                if (mounted) _go(c.use, _rest(c));
              }),
            );
            return;
          }
        }
      case BodyKind.toggle:
        if (gone) break;
        if (c.use == BodyUse.flash) {
          if (h.moved) {
            final to = (_move(c.use).value * 2).round();
            if (to != _flash) {
              HapticFeedback.selectionClick();
              ref.remember(flashSetting, _flashes[to]);
            }
          } else {
            _act(c);
          }
        } else if (!h.moved || (_move(c.use).value - h.start).abs() > 0.4) {
          _act(c);
        }
      case BodyKind.dial:
        // A tap on a dial turns it by one.
        if (!h.moved && !gone) _act(c);
      case BodyKind.rocker:
    }
    // Turning around takes its time, so the switch follows what the camera does.
    if (c.use != BodyUse.turn || c.kind != BodyKind.toggle) _go(c.use, _rest(c));
  }

  String? _value(BodyControl c) => switch (c.use) {
    BodyUse.flash => const ['Off', 'Auto', 'On'][_flash],
    BodyUse.light => ref.read(shooterProvider).ev.toStringAsFixed(1),
    BodyUse.lens => '${ref.read(shooterProvider).zoom.toStringAsFixed(1)} times',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final sketch = BodySketch.of(widget.camera, BodySide.back), layout = BodyPainter.layoutOf(sketch);
    ref
      ..watch(settingsProvider.select((s) => s.pick(flashSetting)))
      ..watch(shooterProvider.select((s) => (s.ev, s.side)));
    final parts = widget.works ? layout.controls : const <BodyControl>[];
    for (final c in layout.controls) {
      if (_held.containsKey(c.use) || (_moves[c.use]?.isAnimating ?? false)) continue;
      final rest = _rest(c), m = _moves[c.use];
      if (m == null) {
        if (rest != 0) _move(c.use).value = rest;
      } else if ((m.value - rest).abs() > 0.001) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_held.containsKey(c.use) && !m.isAnimating) _go(c.use, _rest(c));
        });
      }
    }
    final films = ref.watch(settingsProvider.select((s) => s.pick(filmSetting))).toInt();
    final taken = ref.watch(shotsProvider.select((s) => s.length));
    final film = films > 0 ? filmOf(ref.read(shotsProvider), films) : null;
    // On a roll it counts how many are left, else how many there are.
    final count = films > 0 ? films - (film == null ? 0 : onFilm(ref.read(shotsProvider), film)) : taken % 1000;
    final state = BodyState({for (final m in _moves.entries) m.key: m.value.value.clamp(-1.0, 1.0)}, '$count');
    return LayoutBuilder(
      builder: (context, box) {
        final (:at, :scale) = BodyPainter.place(BodySide.back, box.biggest);
        return Stack(
          children: [
            Positioned.fill(
              child: BodyBack(widget.camera, state: state, child: widget.child),
            ),
            for (final c in parts)
              Positioned.fromRect(
                rect: _reach(c, layout, scale).shift(at),
                child: _Part(control: c, value: _value(c), onDown: _down, onPull: _pull, onUp: _up, onAct: _act),
              ),
          ],
        );
      },
    );
  }

  /// Where a finger finds a part, on the page: at least 44 px, but never on the picture or on another part.
  static Rect _reach(BodyControl c, BodyLayout l, double scale) {
    Rect page(Rect r) => Rect.fromLTRB(r.left * scale, r.top * scale, r.right * scale, r.bottom * scale);
    final own = page(c.rect);
    final large = Rect.fromCenter(center: own.center, width: max(44, own.width), height: max(44, own.height));
    if (large == own) return own;
    final free =
        !large.overlaps(page(l.picture)) &&
        !l.controls.any((o) => o.use != c.use && page(o.rect).overlaps(large)) &&
        (Offset.zero & l.size * scale).contains(large.topLeft);
    return free ? large : own;
  }
}

/// One finger on one part: where it landed, where the part stood then, and what has happened since.
class _Hold {
  _Hold(this.from, this.start);
  final Offset from;
  final double start;
  int click = 0;
  bool done = false;
  bool moved = false;
  Timer? again;
}

/// A part under a finger. It takes the finger at once, so that turning a dial does not pull the whole camera away.
class _Part extends StatelessWidget {
  const _Part({
    required this.control,
    required this.value,
    required this.onDown,
    required this.onPull,
    required this.onUp,
    required this.onAct,
  });
  final BodyControl control;
  final String? value;
  final void Function(BodyControl, Offset, Size) onDown;
  final void Function(BodyControl, Offset, Size) onPull;
  final void Function(BodyControl, {bool gone}) onUp;
  final void Function(BodyControl, [int way]) onAct;

  bool get _goesBothWays => const {BodyUse.light, BodyUse.lens}.contains(control.use);

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: !_goesBothWays,
    slider: _goesBothWays,
    label: YfWords.of(control.use == BodyUse.shutter ? 'Take a photo' : control.use.label),
    value: YfWords.of(value),
    onTap: _goesBothWays ? null : () => onAct(control),
    increasedValue: _goesBothWays ? 'more' : null,
    decreasedValue: _goesBothWays ? 'less' : null,
    onIncrease: _goesBothWays ? () => onAct(control, 1) : null,
    onDecrease: _goesBothWays ? () => onAct(control, -1) : null,
    child: LayoutBuilder(
      builder: (context, box) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              EagerGestureRecognizer.new,
              (_) {},
            ),
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => onDown(control, e.localPosition, box.biggest),
            onPointerMove: (e) => onPull(control, e.localPosition, box.biggest),
            onPointerUp: (_) => onUp(control),
            onPointerCancel: (_) => onUp(control, gone: true),
          ),
        ),
      ),
    ),
  );
}
