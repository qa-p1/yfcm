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
import 'grow.dart';
import 'sample_view.dart';
import 'search.dart';

/// `film, 1986`, and for a version which camera it comes from.
String kindOf(Camera c, Map<String, Camera> all) =>
    c.of == null ? '${kinds[c.group] ?? c.group}, ${c.year}' : 'Your ${all[c.of]?.name ?? 'version'}';

/// One camera on the shelf: a picture it made, its body standing in front of it, what it is, and one button.
class CameraCard extends ConsumerStatefulWidget {
  const CameraCard(this.camera, {super.key, this.fresh = false});
  final Camera camera;

  /// It was found a moment ago.
  final bool fresh;

  /// The height of a card of this width.
  static double height(BuildContext context, double width) =>
      (width * 0.62).roundToDouble() + 66 + MediaQuery.textScalerOf(context).scale(64);

  @override
  ConsumerState<CameraCard> createState() => _CameraCardState();
}

class _CameraCardState extends ConsumerState<CameraCard> {
  /// Until the sample is there, the body stands large in its place.
  bool _seen = false;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, c = widget.camera, fresh = widget.fresh;
    final on = ref.watch(chosenProvider.select((x) => x?.id == c.id));
    final heart = ref.watch(settingsProvider.select((s) => s.pick(favourites).contains(c.id)));
    final own = ref.watch(settingsProvider.select((s) => changed(s, c)));
    final all = ref.watch(cameraByIdProvider);
    final body = ref.watch(bodyPictureProvider);
    final kind = kindOf(c, all);

    void open() => context.push('/shelf/${Uri.encodeComponent(c.id)}', extra: placeOf(this.context));
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, picture = (w * 0.62).roundToDouble();
        final small = (w * 0.32).clamp(92.0, 128.0);
        return Stack(
          children: [
            Positioned.fill(
              child: Tap(
                label: '${c.name}, $kind. ${c.note}',
                value: on ? 'In use' : null,
                round: 22,
                tip: false,
                onTap: open,
                child: Container(
                  width: double.infinity,
                  height: double.infinity,
                  clipBehavior: Clip.antiAlias,
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: on || fresh ? p.accent : p.line, width: on || fresh ? 1.5 : 1),
                  ),
                  decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(22)),
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: picture,
                        child: SampleView(
                          camera: c,
                          subject: c.seen.firstOrNull ?? 'canal',
                          onSeen: () {
                            if (mounted && !_seen) setState(() => _seen = true);
                          },
                          waiting: Stage(
                            camera: c,
                            child: Center(child: body(c, picture * 0.95)),
                          ),
                          over: Stack(
                            children: [
                              // The ground on which the body stands, so that it is seen on every picture.
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                height: small * 0.75,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [p.surface.withValues(alpha: 0), p.surface.withValues(alpha: 0.75)],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 14,
                        top: picture - small * 0.75 * 0.62,
                        child: AnimatedOpacity(
                          opacity: _seen ? 1 : 0,
                          duration: pace(context, 260),
                          child: body(c, small),
                        ),
                      ),
                      Positioned(
                        left: small + 26,
                        right: 14,
                        top: picture + 8,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(c.name, maxLines: 1, style: YfType.heading.copyWith(color: p.ink)),
                            ),
                            YfText(
                              own ? '$kind, changed' : kind,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: YfType.caption.copyWith(color: p.inkSoft),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 16,
                        right: 14,
                        bottom: 12,
                        height: 52,
                        child: Row(
                          children: [
                            Expanded(
                              child: YfText(
                                c.note,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: YfType.caption.copyWith(color: p.ink),
                              ),
                            ),
                            const SizedBox(width: 96),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(right: 14, bottom: 16, child: UseButton(camera: c)),
            Positioned(
              right: 8,
              top: 8,
              child: HeartButton(camera: c, on: heart),
            ),
          ],
        );
      },
    );
  }
}

/// The one button of a card.
class UseButton extends ConsumerWidget {
  const UseButton({super.key, required this.camera});
  final Camera camera;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final on = ref.watch(chosenProvider.select((x) => x?.id == camera.id));
    return Tap(
      label: on ? '${camera.name} is in use' : 'Use ${camera.name}',
      selected: on,
      round: 14,
      tip: false,
      onTap: () {
        HapticFeedback.mediumImpact();
        ref.read(chosenProvider.notifier).use(camera);
      },
      child: AnimatedContainer(
        duration: pace(context, 200),
        curve: YfMotion.curve,
        height: 44,
        width: 84,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: on ? p.accentSoft : p.accent, borderRadius: BorderRadius.circular(14)),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: YfText(on ? 'In use' : 'Use', style: YfType.strong.copyWith(color: on ? p.accentText : p.onAccent)),
        ),
      ),
    );
  }
}

class HeartButton extends ConsumerWidget {
  const HeartButton({super.key, required this.camera, required this.on});
  final Camera camera;
  final bool on;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    return Tap(
      label: on ? 'Take the heart away from ${camera.name}' : 'Heart for ${camera.name}',
      onTap: () {
        HapticFeedback.selectionClick();
        ref.read(closetProvider).heart(camera.id);
      },
      child: DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: p.bg.withValues(alpha: 0.5)),
        child: SizedBox.square(
          dimension: 36,
          child: AnimatedSwitcher(
            duration: pace(context, 220),
            switchInCurve: YfMotion.spring,
            transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
            child: Icon(on ? PhFill.heart : Ph.heart, key: ValueKey(on), size: 19, color: on ? p.accentText : p.ink),
          ),
        ),
      ),
    );
  }
}
