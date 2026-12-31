import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/looks.dart';
import '../core/modes.dart';
import '../core/shooter.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/waiting.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';

/// Last photo, camera, shutter, controls, turn around. Upright they stand in a row, on a computer in a column.
class ShutterRow extends ConsumerWidget {
  const ShutterRow({
    super.key,
    required this.onControls,
    required this.controls,
    this.axis = Axis.horizontal,
    this.onCameras,
  });
  final VoidCallback onControls;
  final bool controls;
  final Axis axis;

  /// Opens the shelf another way than as a sheet.
  final VoidCallback? onCameras;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final turned = ref.watch(shooterProvider.select((s) => s.capture.turned));
    final canTurn = ref.watch(shooterProvider.select((s) => s.canTurn));
    return Flex(
      direction: axis,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const LastPhoto(),
        CameraButton(axis: axis, onTap: onCameras),
        const Shutter(),
        GlassButton(icon: Ph.slidersHorizontal, label: 'Controls', on: controls, quarters: turned, onTap: onControls),
        if (canTurn)
          GlassButton(
            icon: Ph.cameraRotate,
            label: 'Turn around',
            quarters: turned,
            onTap: () => unawaited(ref.read(shooterProvider.notifier).turnAround()),
          )
        else
          const SizedBox.square(dimension: 48),
      ],
    );
  }
}

class Shutter extends ConsumerStatefulWidget {
  const Shutter({super.key, this.size = 76});
  final double size;

  @override
  ConsumerState<Shutter> createState() => _ShutterState();
}

class _ShutterState extends ConsumerState<Shutter> {
  bool _down = false;

  void _press() {
    HapticFeedback.mediumImpact();
    ref.read(shooterProvider.notifier).press();
  }

  @override
  Widget build(BuildContext context) {
    final can = ref.watch(shooterProvider.select((s) => s.capture.runs));
    final counting = ref.watch(shooterProvider.select((s) => s.countdown > 0));
    final run = ref.watch(runProvider);
    final mode = ref.watch(modeProvider);
    // A square says that the next press ends what is on its way.
    final stops = counting || (run.busy && run.ends);
    return Semantics(
      container: true,
      button: true,
      enabled: can,
      label: counting
          ? 'Stop the timer'
          : run.busy && !run.ends
          ? 'Hold still'
          : mode.says?.call(run) ?? 'Take a photo',
      onTap: can ? _press : null,
      child: Listener(
        // The photo is taken when the finger lands, not when it leaves.
        onPointerDown: can
            ? (_) {
                setState(() => _down = true);
                _press();
              }
            : null,
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: CustomPaint(
          foregroundPainter: _RingPainter(run),
          child: SizedBox.square(
            dimension: widget.size,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: can ? CameraColours.ink : CameraColours.line, width: 4),
              ),
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  curve: Curves.easeOut,
                  width: stops ? 28 : widget.size - (_down ? 20 : 14),
                  height: stops ? 28 : widget.size - (_down ? 20 : 14),
                  decoration: BoxDecoration(
                    color: can ? CameraColours.ink : CameraColours.line,
                    borderRadius: BorderRadius.circular(stops ? 6 : widget.size / 2),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How far a mode is, on the rim of the shutter: a part of it for each picture, or time that runs around.
class _RingPainter extends CustomPainter {
  _RingPainter(this.run);
  final ModeRun run;

  @override
  void paint(Canvas canvas, Size size) {
    if (!run.on) return;
    final paint = Paint()
      ..color = CameraColours.lamp
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    final rim = (Offset.zero & size).deflate(2);
    const top = -pi / 2;
    if (run.want < 2) {
      canvas.drawArc(rim, top, 2 * pi * run.done, false, paint);
      return;
    }
    const gap = 0.12;
    for (var i = 0; i < run.have && i < run.want; i++) {
      canvas.drawArc(rim, top + 2 * pi * i / run.want + gap / 2, 2 * pi / run.want - gap, false, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.run != run;
}

/// The newest photo. The roll grows out of it.
class LastPhoto extends ConsumerWidget {
  const LastPhoto({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // One that still comes on its paper is not shown here before it is there.
    final coming = ref.watch(fadingProvider.select((f) => f.keys.join(' '))).split(' ');
    final last = ref.watch(
      rollProvider.select((r) => r.where((s) => s.seen > 0 && !coming.contains(s.id)).firstOrNull),
    );
    final busy = ref.watch(shooterProvider.select((s) => s.taking > 0));
    final p = context.yf;
    if (ref.watch(newestWaitsProvider)) return const WaitingPhotos();
    return Tap(
      label: last == null ? 'No photos yet' : 'Last photo',
      round: 14,
      onTap: last == null ? null : () => context.push('/roll/${last.id}'),
      child: Hero(
        tag: last == null ? 'roll' : 'shot-${last.id}',
        child: Container(
          width: 48,
          height: 48,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: p.raised.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: busy ? CameraColours.lamp : p.ink.withValues(alpha: 0.18)),
          ),
          child: AnimatedSwitcher(
            duration: pace(context, 240),
            transitionBuilder: (child, a) => ScaleTransition(
              scale: context.yfCalm ? const AlwaysStoppedAnimation(1) : Tween(begin: 1.25, end: 1.0).animate(a),
              child: FadeTransition(opacity: a, child: child),
            ),
            child: last == null
                ? Icon(Ph.image, size: 20, color: p.inkFaint)
                : Image.file(
                    File(last.viewPath),
                    key: ValueKey('${last.id}-${last.seen}'),
                    width: 48,
                    height: 48,
                    cacheWidth: 160,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(Ph.image, size: 20, color: p.inkFaint),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Stands in the place of the last photo while photos wait to be developed: how full the roll is, or a clock.
class WaitingPhotos extends ConsumerWidget {
  const WaitingPhotos({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final waits = ref.watch(waitsProvider), all = ref.watch(shotsProvider);
    final last = all.where((s) => waits.contains(s.id)).firstOrNull;
    final w = last == null ? null : Wait.read(last);
    final on = w?.film == null ? 0 : onFilm(all, w!.film!);
    final filling = w?.film != null && on < w!.of;
    return Tap(
      label: filling ? 'Roll of film, $on of ${w.of}' : '${waits.length} photos wait to be developed',
      round: 14,
      onTap: () => context.push('/waiting'),
      child: SizedBox.square(
        dimension: 48,
        child: Glass(
          radius: 14,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (filling)
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: CircularProgressIndicator(
                      value: on / w.of,
                      strokeWidth: 2.5,
                      strokeCap: StrokeCap.round,
                      color: CameraColours.lamp,
                      backgroundColor: p.ink.withValues(alpha: 0.16),
                    ),
                  ),
                ),
              if (filling)
                Text(
                  '$on',
                  textScaler: TextScaler.noScaling,
                  style: YfType.number.copyWith(color: p.ink, fontSize: 16),
                )
              else
                Icon(Ph.hourglassMedium, size: 21, color: p.ink),
            ],
          ),
        ),
      ),
    );
  }
}

/// The camera in use. A tap opens the shelf; held and pulled, it goes through the favourites.
class CameraButton extends ConsumerStatefulWidget {
  const CameraButton({super.key, required this.axis, this.onTap});
  final Axis axis;
  final VoidCallback? onTap;

  @override
  ConsumerState<CameraButton> createState() => _CameraButtonState();
}

class _CameraButtonState extends ConsumerState<CameraButton> {
  final _above = OverlayPortalController();
  int _start = 0;
  int _at = 0;
  Offset _way = Offset.zero;
  Timer? _on;

  static const _step = 40.0;
  static const _rim = 26.0;

  void _open() {
    final hearts = ref.read(heartsProvider);
    if (hearts.isEmpty) return;
    HapticFeedback.mediumImpact();
    _start = hearts.indexWhere((c) => c.id == ref.read(chosenProvider)?.id);
    // One that has no heart stays in use until the finger moves.
    if (_start < 0) _start = 0;
    _at = _start;
    setState(_above.show);
  }

  /// At the edge of the page the finger cannot go on, so the row does. Otherwise a long one would have an end that
  /// nobody reaches.
  void _edge(Offset at) {
    final page = MediaQuery.sizeOf(context);
    final (now, end) = widget.axis == Axis.vertical ? (at.dy, page.height) : (at.dx, page.width);
    final by = now < _rim ? -1 : (now > end - _rim ? 1 : 0);
    if (by == 0 || !_above.isShowing) {
      _on?.cancel();
      _on = null;
      return;
    }
    _on ??= Timer.periodic(const Duration(milliseconds: 260), (_) {
      final to = _at + by;
      if (to < 0 || to >= ref.read(heartsProvider).length) return;
      _start += by;
      _pull(_way);
    });
  }

  void _pull(Offset way) {
    if (!_above.isShowing) return;
    _way = way;
    final hearts = ref.read(heartsProvider);
    // Beside the picture a hand rather moves up and down.
    final by = widget.axis == Axis.vertical && way.dy.abs() > way.dx.abs() ? way.dy : way.dx;
    final now = (_start + (by / _step).round()).clamp(0, hearts.length - 1);
    if (now == _at) return;
    HapticFeedback.selectionClick();
    final way_ = now > _at ? 1 : -1;
    setState(() => _at = now);
    ref.read(chosenProvider.notifier).use(hearts[now], way: way_);
  }

  @override
  void dispose() {
    _on?.cancel();
    super.dispose();
  }

  void _leave() {
    _on?.cancel();
    _on = null;
    if (_above.isShowing) setState(_above.hide);
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(chosenProvider);
    final body = ref.watch(bodyPictureProvider);
    final turned = ref.watch(shooterProvider.select((s) => s.capture.turned));
    return OverlayPortal(
      controller: _above,
      overlayChildBuilder: (_) => HeartsWheel(at: _at, button: this.context, axis: widget.axis),
      child: RawGestureDetector(
        gestures: {
          LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 280)),
            (g) => g
              ..onLongPressStart = ((_) => _open())
              ..onLongPressMoveUpdate = ((d) {
                _pull(d.localOffsetFromOrigin);
                _edge(d.globalPosition);
              })
              ..onLongPressEnd = ((_) => _leave())
              ..onLongPressCancel = _leave,
          ),
        },
        child: Tap(
          label: 'Cameras',
          value: c?.name,
          // The name in a bubble waits for a long press too, and would win it.
          tip: false,
          onTap: widget.onTap ?? () => context.push('/shelf'),
          child: SizedBox.square(
            dimension: 48,
            child: Glass(
              radius: 24,
              child: Center(
                child: Turned(
                  quarters: turned,
                  child: AnimatedSwitcher(
                    duration: pace(context, 220),
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: context.yfCalm
                          ? child
                          : ScaleTransition(scale: Tween(begin: 0.7, end: 1.0).animate(a), child: child),
                    ),
                    child: c == null ? const SizedBox() : KeyedSubtree(key: ValueKey(c.id), child: body(c, 36)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The favourites above the finger, like a wheel: the one in the middle is in use, the others pass by.
class HeartsWheel extends ConsumerWidget {
  const HeartsWheel({super.key, required this.at, required this.button, required this.axis});
  final int at;

  /// Where the finger is.
  final BuildContext button;
  final Axis axis;

  static const _each = 62.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hearts = ref.watch(heartsProvider);
    final body = ref.watch(bodyPictureProvider);
    final box = button.findRenderObject()! as RenderBox;
    final over = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final from = box.localToGlobal(Offset.zero, ancestor: over) & box.size;
    final page = over.size;
    final wide = min(page.width - 24, 330.0), high = 96 + MediaQuery.textScalerOf(context).scale(38);
    final flat = axis == Axis.horizontal;
    final left = flat ? (from.center.dx - wide / 2).clamp(12.0, page.width - 12 - wide) : from.left - 14 - wide;
    final top = flat ? from.top - 26 - high : (from.center.dy - high / 2).clamp(12.0, page.height - 12 - high);
    final c = at < hearts.length ? hearts[at] : null;
    return Positioned(
      left: left,
      top: top,
      width: wide,
      height: high,
      child: IgnorePointer(
        child: TweenAnimationBuilder(
          tween: Tween<double>(begin: 0, end: 1),
          duration: pace(context, 240),
          curve: YfMotion.curve,
          builder: (context, v, child) => Opacity(
            opacity: v,
            child: context.yfCalm
                ? child
                : Transform.scale(
                    scale: 0.86 + 0.14 * v,
                    // It grows out of the button.
                    origin: flat ? Offset(from.center.dx - left - wide / 2, high / 2) : Offset(wide / 2, 0),
                    child: child,
                  ),
          ),
          child: Glass(
            radius: 26,
            child: Column(
              children: [
                const SizedBox(height: 8),
                SizedBox(
                  height: 74,
                  child: ClipRect(
                    child: Stack(
                      children: [
                        for (final (i, h) in hearts.indexed)
                          if ((i - at).abs() < 5)
                            AnimatedPositioned(
                              key: ValueKey(h.id),
                              duration: pace(context, 200),
                              curve: YfMotion.curve,
                              left: wide / 2 - _each / 2 + (i - at) * _each,
                              top: 0,
                              width: _each,
                              height: 74,
                              child: AnimatedOpacity(
                                duration: pace(context, 200),
                                opacity: i == at ? 1 : 0.42,
                                child: AnimatedScale(
                                  duration: pace(context, 200),
                                  curve: YfMotion.curve,
                                  scale: i == at ? 1.3 : 0.86,
                                  child: Center(child: body(h, 52)),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
                Text(
                  c?.name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.strong.copyWith(color: CameraColours.ink),
                ),
                Text('${c?.year ?? ''}', style: YfType.small.copyWith(color: CameraColours.inkSoft)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
