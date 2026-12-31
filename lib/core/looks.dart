import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cameras.dart';
import 'closet.dart';
import 'look/extras.dart';
import 'recipe.dart';
import 'settings.dart';

export 'closet.dart' show favourites;

const _chosen = Setting('camera', 'marigold');

/// What the person changed on each camera: its id, and names with numbers.
const tweaks = Setting<Map<String, Object?>>('tweaks', {});

/// Another camera on the same shot: its id in `camera`, and how much of it in `mix`.
const secondSetting = Setting<Map<String, Object?>>('second', {});

/// Another camera for each shot, picked by chance.
const luckSetting = Setting('luck', false);

/// The camera in use.
class Chosen extends Notifier<Camera?> {
  @override
  Camera? build() {
    final all = ref.watch(everyCameraProvider);
    if (all.isEmpty) return null;
    final id = ref.watch(settingsProvider.select((s) => s.pick(_chosen)));
    final it = all.where((c) => c.id == id).firstOrNull;
    // One that was found is read a moment later. Until then nothing stands in for it.
    final comes = it == null && ref.read(settingsProvider).pick(foundSetting).contains(id.split('~').first);
    return comes && ref.watch(secretCamerasProvider).isLoading ? null : it ?? all.first;
  }

  /// Which way the last change went: 1 to the next one, -1 back. The new look runs over the picture from there.
  int way = 1;

  void use(Camera c, {int? way}) {
    if (way != null) {
      this.way = way;
    } else {
      final hearts = ref.read(heartsProvider);
      final (from, to) = (hearts.indexWhere((h) => h.id == state?.id), hearts.indexWhere((h) => h.id == c.id));
      this.way = from >= 0 && to >= 0 && to < from ? -1 : 1;
    }
    ref.read(settingsProvider.notifier).set(_chosen, c.id);
  }

  final _drawn = <String>[];

  /// Picks one by chance, and none of the last few again.
  Camera? luck([Random? dice]) {
    final all = ref.read(shownCamerasProvider);
    _drawn.add(state?.id ?? '');
    while (_drawn.length > min(12, all.length ~/ 2)) {
      _drawn.removeAt(0);
    }
    final left = [
      for (final c in all)
        if (!_drawn.contains(c.id) && c.id != state?.id) c,
    ];
    if (left.isEmpty) return null;
    final c = left[(dice ?? Random()).nextInt(left.length)];
    use(c, way: 1);
    return c;
  }

  /// The favourite before or after this one.
  void step(int by) {
    final hearts = ref.read(heartsProvider);
    if (hearts.isEmpty || state == null) return;
    final i = hearts.indexWhere((c) => c.id == state!.id);
    use(hearts[i < 0 ? 0 : (i + by) % hearts.length], way: by);
  }
}

final chosenProvider = NotifierProvider<Chosen, Camera?>(Chosen.new);

final heartsProvider = Provider<List<Camera>>((ref) {
  final all = ref.watch(cameraByIdProvider);
  return [for (final id in ref.watch(settingsProvider.select((s) => s.pick(favourites)))) ?all[id]];
});

/// The second camera of the next shot and how much of it, or null.
final secondProvider = Provider<({Camera camera, double mix})?>((ref) {
  final said = ref.watch(settingsProvider.select((s) => s.pick(secondSetting)));
  final c = ref.watch(cameraByIdProvider)[said['camera']];
  if (c == null || c.id == ref.watch(chosenProvider)?.id) return null;
  return (camera: c, mix: ((said['mix'] as num?) ?? 0.5).toDouble().clamp(0, 1));
});

/// Own settings of one camera. 1 is as it came, 0 is without, up to 2 is more. `light` goes both ways from 1.
@immutable
class Tweak {
  const Tweak([this.values = const {}]);
  factory Tweak.of(Map<String, Object?> settings, String camera) => Tweak._read(
    (settings.pick(tweaks)[camera] as Map<String, Object?>?) ??
        Version.all(settings).where((v) => v.id == camera).firstOrNull?.tweak,
  );
  factory Tweak._read(Map<String, Object?>? said) => Tweak({
    for (final e in (said ?? const <String, Object?>{}).entries)
      if (e.value is num) e.key: (e.value! as num).toDouble(),
  });

  /// `strength` for all of it, then parts of the look by their names in `docs/cameras.md`, with how much the first of them
  /// gets at 2 on top. So a camera without grain can have some as well.
  static const names = <String, (List<String>, double)>{
    'strength': ([], 0),
    'light': (['ev'], 2),
    'colour': (['sat'], 60),
    'softness': (['soft'], 60),
    'grain': (['grain', 'cn'], 60),
    'glow': (['glow', 'halo', 'mist'], 80),
    'edges': (['vig'], 60),
    'dust': (['dust', 'scr'], 50),
    'leaks': (['leak'], 80),
  };

  final Map<String, double> values;
  double at(String name) => values[name] ?? 1;
  bool get isPlain => values.values.every((v) => v == 1);

  /// Whether a camera has some of this by itself, so that there can be less of it.
  static bool has(Camera c, String name) =>
      const {'strength', 'light', 'colour'}.contains(name) || names[name]!.$1.any((k) => ((c.p[k] as num?) ?? 0) != 0);

  Map<String, dynamic> on(Map<String, dynamic> p) {
    if (values.isEmpty) return p;
    final out = {...p};
    for (final MapEntry(key: name, value: (keys, more)) in names.entries) {
      final v = at(name);
      if (v == 1) continue;
      for (final key in keys) {
        final was = ((out[key] as num?) ?? (key == 'sat' ? 100 : 0)).toDouble();
        if (key == 'ev') {
          out[key] = was + (v - 1) * more;
        } else if (v <= 1) {
          if (was != 0) out[key] = lerpDouble(0, was, v);
        } else if (key == keys.first) {
          out[key] = was + (v - 1) * max(more, was);
        } else if (was != 0) {
          out[key] = was * v;
        }
      }
    }
    return out;
  }
}

/// How the next shot is developed. The live picture shows exactly this.
Recipe recipeFor(
  Camera c,
  Map<String, Object?> settings, {
  required int seed,
  DateTime? now,
  bool flashes = false,
  ({Camera camera, double mix})? second,
}) {
  final t = Tweak.of(settings, c.id);
  final r = Recipe.of(c, seed: seed);
  return r.copyWith(
    p: t.on(c.p),
    strength: t.at('strength').clamp(0, 1).toDouble(),
    rest: {
      ...r.rest,
      ...Extras.of(settings).recipe(c, now: now ?? DateTime.now(), flashes: flashes),
      if (second != null) 'second': secondPart(second.camera, settings, second.mix),
    },
  );
}

/// A second camera as it stands in a recipe, with its own settings.
Map<String, Object?> secondPart(Camera c, Map<String, Object?> settings, double mix) {
  final t = Tweak.of(settings, c.id);
  return {
    'camera': c.id,
    'p': t.on(c.p),
    if (t.at('strength') < 1) 'strength': t.at('strength'),
    'mix': (mix * 100).round() / 100,
  };
}
