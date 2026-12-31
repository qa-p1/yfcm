import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/film/films.dart';
import '../../core/shooter.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';
import '../shutter.dart';

const _empty = SizedBox.square(dimension: 48);

/// Stops the film for a while, or goes on in the same one.
class FilmPause extends ConsumerWidget {
  const FilmPause({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(filmsProvider.select((f) => (paused: f.paused, closing: f.closing)));
    if (now.closing || ref.watch(heldProvider).how == Held.films) return _empty;
    return GlassButton(
      icon: now.paused ? Ph.play : Ph.pause,
      label: now.paused ? 'Go on' : 'Pause',
      quarters: ref.watch(shooterProvider.select((s) => s.capture.turned)),
      onTap: ref.read(filmsProvider.notifier).pause,
    );
  }
}

/// Where the finger slides to, so that the film goes on without it.
class FilmLock extends ConsumerWidget {
  const FilmLock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final held = ref.watch(heldProvider);
    if (held.how != Held.films) return _empty;
    return _Lock(way: held.way, quarters: ref.watch(shooterProvider.select((s) => s.capture.turned)));
  }
}

class _Lock extends StatelessWidget {
  const _Lock({required this.way, required this.quarters});
  final double way;
  final int quarters;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: 1 + way * 0.15,
    duration: const Duration(milliseconds: 80),
    child: SizedBox.square(
      dimension: 48,
      child: Glass(
        radius: 24,
        tint: way == 1 ? CameraColours.record : null,
        child: Center(
          child: Turned(
            quarters: quarters,
            child: Icon(way == 1 ? Ph.lockSimple : Ph.lockSimpleOpen, size: 21, color: CameraColours.ink),
          ),
        ),
      ),
    ),
  );
}

/// A small white shutter: a photo of the moment, while the film goes on.
class FilmPhoto extends ConsumerWidget {
  const FilmPhoto({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(heldProvider).how == Held.films || ref.watch(filmsProvider.select((f) => f.closing))) return _empty;
    return Tap(
      label: 'Take a photo',
      onTap: () {
        unawaited(HapticFeedback.mediumImpact());
        unawaited(ref.read(filmsProvider.notifier).photo());
      },
      child: Container(
        width: 48,
        height: 48,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: CameraColours.ink, width: 3),
        ),
        child: const DecoratedBox(
          decoration: BoxDecoration(color: CameraColours.ink, shape: BoxShape.circle),
        ),
      ),
    );
  }
}
