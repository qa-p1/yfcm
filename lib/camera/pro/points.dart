import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/capture/capture.dart';
import '../../core/pro/by_hand.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';

/// The two places that a finger can take along.
enum Point { square, circle }

/// What lies under a finger, the nearer one first. Each is as large as a finger.
Point? pointUnder(Offset at, Size size, Shooting s) {
  double far((double, double)? p) =>
      p == null ? double.infinity : (Offset(p.$1 * size.width, p.$2 * size.height) - at).distance;
  final square = far(s.at), circle = far(s.lightAt);
  if (circle <= square && circle < 40) return Point.circle;
  return square < 40 ? Point.square : null;
}

/// Where the circle appears first: beside the square, towards the middle, so that both can be taken.
(double, double) besideOf((double, double) at) => (at.$1 < 0.5 ? at.$1 + 0.3 : at.$1 - 0.3, at.$2);

/// Where the light is measured: a circle with a sun, when it is not where the focus is.
class LightCircle extends ConsumerWidget {
  const LightCircle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(shooterProvider.select((s) => (at: s.at, light: s.lightAt)));
    final meter = ref.watch(askProvider.select((a) => a.meter));
    // A spot is shown also where the camera measures it by itself.
    final spot = meter == Meter.spot || meter == Meter.centre;
    final at = s.light ?? (spot ? (meter == Meter.centre ? (0.5, 0.5) : s.at ?? (0.5, 0.5)) : null);
    if (at == null) return const SizedBox();
    final size = meter == Meter.centre && s.light == null ? 150.0 : 58.0;
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          children: [
            Positioned(
              left: at.$1 * box.maxWidth - size / 2,
              top: at.$2 * box.maxHeight - size / 2,
              child: Semantics(
                label: 'The light is measured here',
                child: Container(
                  width: size,
                  height: size,
                  alignment: Alignment.topCenter,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: CameraColours.lamp, width: 1.4),
                    boxShadow: const [BoxShadow(color: CameraColours.shade, blurRadius: 3, blurStyle: BlurStyle.outer)],
                  ),
                  child: s.light == null
                      ? null
                      : const Center(child: Icon(Ph.sun, size: 20, color: CameraColours.lamp)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Says that focus and light are held. A tap lets go of them.
class LockWords extends ConsumerWidget {
  const LockWords({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(shooterProvider.select((s) => s.locked))) return const SizedBox();
    return Align(
      alignment: Alignment.topCenter,
      child: Tap(
        label: 'Focus and light held. Let go',
        round: 8,
        tip: false,
        onTap: () {
          HapticFeedback.selectionClick();
          ref.read(shooterProvider.notifier).letGo();
        },
        child: DecoratedBox(
          decoration: BoxDecoration(color: CameraColours.lamp, borderRadius: BorderRadius.circular(6)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            child: Text('Focus and light held', style: YfType.small.copyWith(color: CameraColours.ground)),
          ),
        ),
      ),
    );
  }
}
