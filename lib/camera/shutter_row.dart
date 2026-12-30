import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/looks.dart';
import '../core/modes.dart';
import '../core/shooter.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';

/// Last photo, camera, shutter, controls, turn around. Upright they stand in a row, on a computer in a column.
class ShutterRow extends ConsumerWidget {
  const ShutterRow({super.key, required this.onControls, required this.controls, this.axis = Axis.horizontal});
  final VoidCallback onControls;
  final bool controls;
  final Axis axis;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final turned = ref.watch(shooterProvider.select((s) => s.capture.turned));
    final canTurn = ref.watch(shooterProvider.select((s) => s.canTurn));
    return Flex(
      direction: axis,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        const LastPhoto(),
        CameraButton(axis: axis),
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
    final stops = counting || run.busy;
    return Semantics(
      container: true,
      button: true,
      enabled: can,
      label: counting ? 'Stop the timer' : mode.says?.call(run) ?? 'Take a photo',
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
    final last = ref.watch(rollProvider.select((r) => r.where((s) => s.seen > 0).firstOrNull));
    final busy = ref.watch(shooterProvider.select((s) => s.taking > 0));
    final p = context.yf;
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

/// The camera in use. A tap opens the shelf; held and pulled, it goes through the favourites.
class CameraButton extends ConsumerStatefulWidget {
  const CameraButton({super.key, required this.axis});
  final Axis axis;

  @override
  ConsumerState<CameraButton> createState() => _CameraButtonState();
}

class _CameraButtonState extends ConsumerState<CameraButton> {
  final _above = OverlayPortalController();
  final _link = LayerLink();
  double _pulled = 0;
  int _start = 0;
  int _at = 0;

  static const _step = 44.0;

  void _open() {
    final hearts = ref.read(heartsProvider);
    if (hearts.isEmpty) return;
    HapticFeedback.mediumImpact();
    _start = hearts.indexWhere((c) => c.id == ref.read(chosenProvider)?.id);
    if (_start < 0) _start = 0;
    _at = _start;
    _pulled = 0;
    setState(_above.show);
  }

  void _pull(double way) {
    if (!_above.isShowing) return;
    final hearts = ref.read(heartsProvider);
    _pulled = way;
    final now = (_start + (_pulled / _step).round()).clamp(0, hearts.length - 1);
    if (now == _at) return;
    HapticFeedback.selectionClick();
    setState(() => _at = now);
    ref.read(chosenProvider.notifier).use(hearts[now]);
  }

  void _leave() {
    if (_above.isShowing) setState(_above.hide);
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(chosenProvider);
    final body = ref.watch(bodyPictureProvider);
    final turned = ref.watch(shooterProvider.select((s) => s.capture.turned));
    final flat = widget.axis == Axis.horizontal;
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _above,
        overlayChildBuilder: (context) => _Hearts(at: _at, link: _link, flat: flat),
        child: GestureDetector(
          onLongPressStart: (_) => _open(),
          onLongPressMoveUpdate: (d) => _pull(d.localOffsetFromOrigin.dx),
          onLongPressEnd: (_) => _leave(),
          onLongPressCancel: _leave,
          child: Tap(
            label: 'Cameras',
            value: c?.name,
            onTap: () => context.push('/shelf'),
            child: SizedBox.square(
              dimension: 48,
              child: Glass(
                radius: 24,
                child: Center(
                  child: Turned(quarters: turned, child: c == null ? const SizedBox() : body(c, 32)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The favourites in a row above the finger.
class _Hearts extends ConsumerWidget {
  const _Hearts({required this.at, required this.link, required this.flat});
  final int at;
  final LayerLink link;
  final bool flat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hearts = ref.watch(heartsProvider);
    final body = ref.watch(bodyPictureProvider);
    Camera? c(int i) => i < 0 || i >= hearts.length ? null : hearts[i];
    return Positioned(
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: link,
        targetAnchor: flat ? Alignment.topLeft : Alignment.centerLeft,
        followerAnchor: flat ? Alignment.bottomLeft : Alignment.centerRight,
        offset: flat ? const Offset(-72, -14) : const Offset(-14, 0),
        child: Glass(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = at - 2; i <= at + 2; i++)
                    AnimatedOpacity(
                      duration: pace(context, 160),
                      opacity: i == at ? 1 : 0.45,
                      child: AnimatedScale(
                        duration: pace(context, 160),
                        scale: i == at ? 1.15 : 0.85,
                        child: SizedBox.square(
                          dimension: 52,
                          child: c(i) == null ? null : Center(child: body(c(i)!, 42)),
                        ),
                      ),
                    ),
                ],
              ),
              Text(c(at)?.name ?? '', style: YfType.strong.copyWith(color: CameraColours.ink)),
            ],
          ),
        ),
      ),
    );
  }
}
