import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/easel.dart' show EaselShape;
import '../core/easel.dart';
import '../core/log.dart';
import '../core/paper.dart';
import '../core/recipe.dart';
import '../core/widgets/glass.dart';

/// Where the picture lies in its paper, and in the negative. Tools that work on a place get this.
@immutable
class Lay {
  const Lay(this.size, this.hole, this.ground);

  /// The whole with its paper, on the screen.
  final Size size;

  /// The picture alone.
  final Rect hole;
  final Ground ground;

  Offset toNegative(Offset p) =>
      ground.toNegative(Offset((p.dx - hole.left) / hole.width, (p.dy - hole.top) / hole.height));
  Offset toScreen(Offset n) {
    final p = ground.toPicture(n);
    return Offset(hole.left + p.dx * hole.width, hole.top + p.dy * hole.height);
  }
}

typedef LayerBuilder = Widget Function(BuildContext context, Lay lay);

/// The photo on black. Two fingers bring it closer, down to its pixels; a held finger shows how it was. While a tool works
/// on the picture its [layer] has the finger, and two fingers still zoom.
class Stage extends ConsumerStatefulWidget {
  const Stage({
    super.key,
    required this.easel,
    required this.recipe,
    required this.before,
    required this.moving,
    this.comparing = false,
    this.layer,
  });
  final Easel easel;
  final Recipe recipe;

  /// How it looked before anything was done.
  final Recipe before;
  final bool moving;
  final bool comparing;
  final LayerBuilder? layer;

  @override
  ConsumerState<Stage> createState() => StageState();
}

class StageState extends ConsumerState<Stage> {
  final _at = TransformationController();
  int _longest = 0;
  bool _held = false;
  bool _close = false;
  ui.Image? _before;
  String _beforeOf = '';
  ui.Image? _full;
  Timer? _still;
  EaselShape? _shape;

  @override
  void initState() {
    super.initState();
    _at.addListener(_zoomed);
    widget.easel.addListener(_drawn);
  }

  @override
  void didUpdateWidget(Stage old) {
    super.didUpdateWidget(old);
    if (old.easel != widget.easel) {
      old.easel.removeListener(_drawn);
      widget.easel.addListener(_drawn);
    }
    if (old.recipe != widget.recipe) {
      _dropFull();
      _shape = widget.easel.shape(widget.recipe);
      _ask();
    }
    if (widget.comparing && !old.comparing) unawaited(_lookBack());
  }

  @override
  void dispose() {
    widget.easel.removeListener(_drawn);
    _still?.cancel();
    _at.dispose();
    _before?.dispose();
    _full?.dispose();
    super.dispose();
  }

  void _drawn() {
    if (!mounted) return;
    setState(() => _shape ??= widget.easel.shape(widget.recipe));
    _askFull();
  }

  void _ask() {
    if (_longest > 0) widget.easel.show(widget.recipe, longest: _longest, moving: widget.moving);
  }

  void _dropFull() {
    _still?.cancel();
    final f = _full;
    _full = null;
    if (f != null) WidgetsBinding.instance.addPostFrameCallback((_) => f.dispose());
  }

  void _zoomed() {
    final close = _at.value.getMaxScaleOnAxis() > 1.01;
    if (close != _close) setState(() => _close = close);
    _askFull();
  }

  /// So close that the pixels of the screen picture are seen: all pixels are made, once the finger rests.
  void _askFull() {
    _still?.cancel();
    if (_full != null || widget.moving || _at.value.getMaxScaleOnAxis() < 1.4) return;
    final of = widget.recipe;
    _still = Timer(const Duration(milliseconds: 500), () async {
      try {
        final image = await widget.easel.full(of);
        if (!mounted || widget.recipe != of) return image.dispose();
        setState(() => _full = image);
      } on Object catch (e) {
        // The smaller one stays.
        Log.say('full', e);
      }
    });
  }

  Future<void> _lookBack() async {
    final of = widget.before.write();
    if (_beforeOf == of && _before != null) return;
    try {
      final image = await widget.easel.picture(widget.before, _longest);
      if (!mounted) return image.dispose();
      setState(() {
        _before?.dispose();
        _before = image;
        _beforeOf = of;
      });
    } on Object catch (e) {
      Log.say('before', e);
    }
  }

  void _hold(bool on) {
    if (on) {
      unawaited(HapticFeedback.selectionClick());
      unawaited(_lookBack());
    }
    setState(() => _held = on);
  }

  void _twice(Offset p) {
    _at.value = _at.value.getMaxScaleOnAxis() > 1.01
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(-p.dx * 2, -p.dy * 2, 0, 1)
            ..scaleByDouble(3, 3, 1, 1));
  }

  /// For keys and buttons.
  void zoom(double by) {
    final box = context.size!;
    final now = _at.value.getMaxScaleOnAxis();
    final to = (now * by).clamp(1.0, 16.0);
    final c = _at.toScene(box.center(Offset.zero));
    _at.value = to == 1
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(box.width / 2 - c.dx * to, box.height / 2 - c.dy * to, 0, 1)
            ..scaleByDouble(to, to, 1, 1));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final dots = MediaQuery.devicePixelRatioOf(context);
      final want = (box.biggest.longestSide * dots).clamp(400, 2200).round();
      if ((want - _longest).abs() > 60) {
        _longest = want;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _ask();
        });
      }
      final back = (_held || widget.comparing) && _before != null && _beforeOf == widget.before.write();
      final image = back ? _before : (_full ?? widget.easel.image);
      if (image == null) {
        return Center(
          child: widget.easel.failed
              ? YfText('This photo could not be opened.', style: YfType.body.copyWith(color: context.yf.inkSoft))
              : Semantics(
                  label: YfWords.of('Opening the photo'),
                  child: SizedBox.square(
                    dimension: 28,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: context.yf.inkSoft),
                  ),
                ),
        );
      }
      final whole = applyBoxFit(
        BoxFit.contain,
        Size(image.width.toDouble(), image.height.toDouble()),
        box.biggest,
      ).destination;
      final h = _shape?.hole ?? const [0.0, 0.0, 1.0, 1.0];
      final lay = Lay(
        whole,
        Rect.fromLTWH(h[0] * whole.width, h[1] * whole.height, h[2] * whole.width, h[3] * whole.height),
        _shape == null ? Ground.same : Ground(_shape!.toNegative),
      );
      final layer = widget.layer;
      return Stack(
        fit: StackFit.expand,
        children: [
          _TwoFingers(
            free: layer == null,
            child: InteractiveViewer(
              transformationController: _at,
              maxScale: 16,
              minScale: 1,
              // A tool has the single finger. Two always zoom.
              panEnabled: layer == null && _close,
              child: Center(
                child: Semantics(
                  container: true,
                  label: YfWords.of('The photo'),
                  hint: layer == null ? YfWords.of('Hold to see it as it was') : null,
                  child: GestureDetector(
                    onLongPressStart: layer == null ? (_) => _hold(true) : null,
                    onLongPressEnd: layer == null ? (_) => _hold(false) : null,
                    onLongPressCancel: layer == null && _held ? () => _hold(false) : null,
                    onDoubleTapDown: layer == null ? (d) => _twice(d.globalPosition - _corner(context)) : null,
                    child: SizedBox.fromSize(
                      size: whole,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          RawImage(
                            image: image,
                            fit: BoxFit.fill,
                            filterQuality: _full != null ? FilterQuality.low : FilterQuality.medium,
                          ),
                          if (layer != null && !back) layer(context, lay),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (back)
            Positioned(
              top: 10,
              left: 0,
              right: 0,
              child: Center(
                child: Glass(
                  radius: 14,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: YfText('Before', style: YfType.small.copyWith(color: Paper.white)),
                ),
              ),
            ),
        ],
      );
    },
  );

  Offset _corner(BuildContext context) => (this.context.findRenderObject()! as RenderBox).localToGlobal(Offset.zero);
}

/// While a tool has the picture, a mouse wheel and two fingers still reach the zoom below.
class _TwoFingers extends StatelessWidget {
  const _TwoFingers({required this.free, required this.child});
  final bool free;
  final Widget child;

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: const ScrollBehavior().copyWith(dragDevices: PointerDeviceKind.values.toSet()),
    child: child,
  );
}

/// Listens to one finger only, so that two of them can zoom the picture below. Tools that draw or move a place use it.
class OneFinger extends StatefulWidget {
  const OneFinger({super.key, required this.child, this.onStart, this.onMove, this.onEnd, this.onCancel, this.onTap});
  final Widget child;
  final ValueChanged<Offset>? onStart;
  final ValueChanged<Offset>? onMove;
  final VoidCallback? onEnd;

  /// A second finger came: what the first one did was meant for the zoom.
  final VoidCallback? onCancel;
  final ValueChanged<Offset>? onTap;

  @override
  State<OneFinger> createState() => _OneFingerState();
}

class _OneFingerState extends State<OneFinger> {
  final _down = <int>{};
  Offset _first = Offset.zero;
  bool _on = false;
  bool _moved = false;

  void _up(PointerEvent e, {bool lost = false}) {
    final was = _on && _down.length == 1;
    _down.remove(e.pointer);
    if (!was) {
      if (_down.isEmpty) _on = false;
      return;
    }
    _on = false;
    if (!_moved && !lost && widget.onTap != null) {
      widget.onTap!(_first);
    } else if (_moved) {
      widget.onEnd?.call();
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (e) {
      _down.add(e.pointer);
      if (_down.length == 1 && e.buttons == kPrimaryButton) {
        _first = e.localPosition;
        _on = true;
        _moved = false;
      } else if (_on) {
        if (_moved) widget.onCancel?.call();
        _on = false;
      }
    },
    onPointerMove: (e) {
      if (!_on || _down.length != 1) return;
      if (!_moved) {
        if ((e.localPosition - _first).distance < 4) return;
        _moved = true;
        widget.onStart?.call(_first);
      }
      widget.onMove?.call(e.localPosition);
    },
    onPointerUp: _up,
    onPointerCancel: (e) => _up(e, lost: true),
    child: widget.child,
  );
}
