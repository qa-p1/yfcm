import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cameras.dart';
import 'look/extras.dart';
import 'recipe.dart';
import 'settings.dart';

const _chosen = Setting('camera', 'marigold');

/// The hearts, in the order the person gave them.
const favourites = Setting<List<Object?>>('favourites', ['marigold', 'ruby', 'plate', 'neon', 'ink']);

/// What the person changed on each camera: its id, and names with numbers.
const tweaks = Setting<Map<String, Object?>>('tweaks', {});

/// The camera in use.
class Chosen extends Notifier<Camera?> {
  @override
  Camera? build() {
    final all = ref.watch(camerasProvider).value;
    if (all == null) return null;
    final id = ref.watch(settingsProvider.select((s) => s.pick(_chosen)));
    return all.firstWhere((c) => c.id == id, orElse: () => all.first);
  }

  void use(Camera c) => useId(c.id);
  void useId(String id) => ref.read(settingsProvider.notifier).set(_chosen, id);

  /// The favourite before or after this one.
  void step(int by) {
    final hearts = ref.read(heartsProvider);
    if (hearts.isEmpty || state == null) return;
    final i = hearts.indexWhere((c) => c.id == state!.id);
    use(hearts[i < 0 ? 0 : (i + by) % hearts.length]);
  }
}

final chosenProvider = NotifierProvider<Chosen, Camera?>(Chosen.new);

final heartsProvider = Provider<List<Camera>>((ref) {
  final all = {for (final c in ref.watch(camerasProvider).value ?? const <Camera>[]) c.id: c};
  return [for (final id in ref.watch(settingsProvider.select((s) => s.pick(favourites)))) ?all[id]];
});

/// Own settings of one camera. 1 is as it came, 0 is without, 2 is twice as much.
@immutable
class Tweak {
  const Tweak([this.values = const {}]);
  factory Tweak.of(Map<String, Object?> settings, String camera) => Tweak({
    for (final e in ((settings.pick(tweaks)[camera] as Map<String, Object?>?) ?? const <String, Object?>{}).entries)
      if (e.value is num) e.key: (e.value! as num).toDouble(),
  });

  /// `strength` for all of it, then parts of the look by their names in `docs/cameras.md`.
  static const names = <String, List<String>>{
    'strength': [],
    'grain': ['grain', 'cn'],
    'glow': ['glow', 'halo', 'mist'],
    'edges': ['vig'],
    'dust': ['dust', 'scr'],
    'leaks': ['leak'],
    'colour': ['sat'],
    'softness': ['soft'],
  };

  final Map<String, double> values;
  double at(String name) => values[name] ?? 1;

  Map<String, dynamic> on(Map<String, dynamic> p) {
    if (values.isEmpty) return p;
    final out = {...p};
    for (final e in names.entries) {
      final v = at(e.key);
      if (v == 1) continue;
      for (final key in e.value) {
        final was = out[key];
        // Colour is a number around 100, all others start at nothing.
        final zero = key == 'sat' ? 100 : 0;
        if (was is num || key == 'sat') out[key] = lerpDouble(zero, (was as num?) ?? 100, v);
      }
    }
    return out;
  }
}

/// How the next shot is developed. The live picture shows exactly this.
Recipe recipeFor(Camera c, Map<String, Object?> settings, {required int seed, DateTime? now, bool flashes = false}) {
  final t = Tweak.of(settings, c.id);
  final r = Recipe.of(c, seed: seed);
  return r.copyWith(
    p: t.on(c.p),
    strength: (r.strength * t.at('strength')).clamp(0, 1).toDouble(),
    rest: {
      ...r.rest,
      ...Extras.of(settings).recipe(c, now: now ?? DateTime.now(), flashes: flashes),
    },
  );
}
