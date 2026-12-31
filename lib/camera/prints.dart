import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/frame.dart' as rust;
import '../core/capture/shake.dart';
import '../core/log.dart';
import '../core/paper.dart';
import '../core/rust.dart';
import '../core/shots.dart';
import '../core/waiting.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';

/// Instant photos that just came out of the camera. They hang over a corner of the picture until they are there, and are
/// never in the way of the shutter.
class PrintsLayer extends ConsumerStatefulWidget {
  const PrintsLayer({super.key});

  @override
  ConsumerState<PrintsLayer> createState() => _PrintsLayerState();
}

class _PrintsLayerState extends ConsumerState<PrintsLayer> {
  StreamSubscription<double>? _shake;

  @override
  void dispose() {
    unawaited(_shake?.cancel());
    super.dispose();
  }

  /// The sensor runs only while something can be shaken.
  void _listen(bool on) {
    if (on == (_shake != null)) return;
    if (on) {
      _shake = ref.read(shakeProvider).listen((much) {
        HapticFeedback.lightImpact();
        ref.read(fadingProvider.notifier).shake(much);
      });
    } else {
      unawaited(_shake!.cancel());
      _shake = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ids = ref.watch(fadingProvider.select((f) => f.keys.join(' ')));
    _listen(ids.isNotEmpty);
    if (ids.isEmpty) return const SizedBox();
    final all = {for (final s in ref.watch(shotsProvider)) s.id: s};
    final prints = [for (final id in ids.split(' ')) ?all[id]].where((s) => s.seen > 0).toList();
    // The last three. More would be a heap.
    final seen = prints.length > 3 ? prints.sublist(prints.length - 3) : prints;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = (box.maxWidth * 0.3).clamp(84.0, 150.0);
        return Stack(
          children: [
            for (final (i, s) in seen.indexed)
              Positioned(
                key: ValueKey(s.id),
                left: 12.0 + (seen.length - 1 - i) * 9,
                bottom: 62.0 + (seen.length - 1 - i) * 7,
                width: wide,
                child: _Out(
                  child: Tap(
                    label: 'Instant photo, still coming',
                    round: 4,
                    tip: false,
                    onTap: () => context.push('/print/${s.id}'),
                    child: Transform.rotate(
                      angle: context.yfCalm ? 0 : (i.isEven ? -0.035 : 0.03),
                      child: ComingPrint(s),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// It comes out of the camera from below.
class _Out extends StatelessWidget {
  const _Out({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(begin: context.yfCalm ? 1 : 0, end: 1),
    duration: const Duration(milliseconds: 900),
    curve: Curves.easeOutCubic,
    // No fading here: the graphics card cannot fade a picture that has a colour filter.
    builder: (_, v, child) => FractionalTranslation(
      translation: Offset(0, (1 - v) * 0.8),
      child: Transform.scale(scale: 0.2 + 0.8 * v, alignment: Alignment.bottomCenter, child: child),
    ),
    child: child,
  );
}

/// An instant photo on its paper. The paper is there at once, the picture comes: first grey green, then pale and yellow,
/// then all of it.
class ComingPrint extends ConsumerStatefulWidget {
  const ComingPrint(this.shot, {super.key});
  final Shot shot;

  @override
  ConsumerState<ComingPrint> createState() => _ComingPrintState();
}

class _ComingPrintState extends ConsumerState<ComingPrint> {
  Rect? _hole;

  @override
  void initState() {
    super.initState();
    unawaited(_find());
  }

  Future<void> _find() async {
    try {
      final r = await widget.shot.recipe();
      await Rust.ready();
      final f = await rust.frameShape(recipe: r.write(), ratio: ((r.rest['shape'] as num?) ?? 1).toDouble());
      final h = f?.holes.firstOrNull;
      if (mounted)
        setState(
          () => _hole = h == null ? Offset.zero & const Size(1, 1) : Rect.fromLTWH(h.left, h.top, h.wide, h.high),
        );
    } on Object catch (e) {
      Log.say('print', e);
      if (mounted) setState(() => _hole = Offset.zero & const Size(1, 1));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.shot, hole = _hole;
    final at = ref.watch(fadingProvider.select((f) => f[s.id])) ?? 1;
    final image = Image.file(File(s.viewPath), fit: BoxFit.fill, gaplessPlayback: true, cacheWidth: 1200);
    return DecoratedBox(
      decoration: const BoxDecoration(
        boxShadow: [BoxShadow(color: CameraColours.shade, blurRadius: 16, offset: Offset(0, 6))],
      ),
      child: AspectRatio(
        aspectRatio: s.ratio,
        child: hole == null
            ? const ColoredBox(color: Paper.unborn)
            : LayoutBuilder(
                builder: (context, box) {
                  final size = box.biggest;
                  final r = Rect.fromLTWH(
                    hole.left * size.width,
                    hole.top * size.height,
                    hole.width * size.width,
                    hole.height * size.height,
                  );
                  return Stack(
                    children: [
                      Positioned.fill(child: image),
                      if (at < 1)
                        Positioned.fill(
                          child: ClipRect(
                            clipper: _Hole(r),
                            child: ColorFiltered(colorFilter: ColorFilter.matrix(coming(at)), child: image),
                          ),
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

class _Hole extends CustomClipper<Rect> {
  const _Hole(this.rect);
  final Rect rect;
  @override
  Rect getClip(Size size) => rect.inflate(0.5);
  @override
  bool shouldReclip(_Hole old) => old.rect != rect;
}

/// How the colours of an instant photo look at [t], 0 to 1: a matrix for a colour filter.
List<double> coming(double t) {
  double step(double from, double to) {
    final x = ((t - from) / (to - from)).clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  // Dark shapes come first, then yellow and red, blue at last.
  final much = step(0.04, 0.85), colour = step(0.25, 1), pale = 1 - step(0.45, 1);
  const luma = [0.2126, 0.7152, 0.0722];
  final from = [Paper.unborn.r, Paper.unborn.g, Paper.unborn.b];
  final cast = [0.06, 0.03, -0.09];
  return [
    for (var row = 0; row < 3; row++) ...[
      for (var c = 0; c < 3; c++) much * (1 - pale * 0.35) * ((c == row ? colour : 0) + luma[c] * (1 - colour)),
      0,
      255 * (from[row] * (1 - much) + much * pale * (0.22 + cast[row])),
    ],
    0, 0, 0, 1, 0, //
  ];
}

/// One instant photo, large. It can be shaken here, or finished at once.
class PrintPage extends ConsumerStatefulWidget {
  const PrintPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<PrintPage> createState() => _PrintPageState();
}

class _PrintPageState extends ConsumerState<PrintPage> with SingleTickerProviderStateMixin {
  StreamSubscription<double>? _shake;
  late final _swing = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  @override
  void initState() {
    super.initState();
    // The layer on the picture counts the shakes. Here the paper swings with them.
    _shake = ref.read(shakeProvider).listen((_) {
      if (mounted && !context.yfCalm) unawaited(_swing.forward(from: 0));
    });
  }

  @override
  void dispose() {
    unawaited(_shake?.cancel());
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(shotsProvider.select((l) => l.where((s) => s.id == widget.id).firstOrNull));
    final at = ref.watch(fadingProvider.select((f) => f[widget.id]));
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: Builder(
        builder: (context) {
          final p = context.yf;
          return Scaffold(
            backgroundColor: CameraColours.ground,
            body: BackdropGroup(
              child: SafeArea(
                minimum: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: GlassButton(icon: Ph.caretLeft, label: 'Back to the camera', size: 44, onTap: context.pop),
                    ),
                    Expanded(
                      child: s == null
                          ? const SizedBox()
                          : Padding(
                              padding: const EdgeInsets.all(18),
                              child: Center(
                                child: AnimatedBuilder(
                                  animation: _swing,
                                  builder: (_, child) => Transform.rotate(
                                    angle: _swing.isAnimating
                                        ? 0.05 * (1 - _swing.value) * (1 - 4 * ((_swing.value * 3) % 1 - 0.5).abs())
                                        : 0,
                                    child: child,
                                  ),
                                  child: ComingPrint(s),
                                ),
                              ),
                            ),
                    ),
                    SizedBox(
                      height: 92,
                      child: AnimatedSwitcher(
                        duration: pace(context, 240),
                        child: at == null
                            ? Center(
                                child: YfText('It is there.', style: YfType.title.copyWith(color: p.ink)),
                              )
                            : Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        YfText('Shake it, or wait', style: YfType.title.copyWith(color: p.ink)),
                                        const SizedBox(height: 10),
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(3),
                                          child: LinearProgressIndicator(
                                            value: at,
                                            minHeight: 5,
                                            color: p.accent,
                                            backgroundColor: p.line,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Tap(
                                    label: 'Finish it at once',
                                    round: 16,
                                    tip: false,
                                    onTap: () => ref.read(fadingProvider.notifier).atOnce(widget.id),
                                    child: Container(
                                      height: 52,
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.symmetric(horizontal: 18),
                                      decoration: BoxDecoration(
                                        color: p.raised,
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: YfText('At once', style: YfType.strong.copyWith(color: p.ink)),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
