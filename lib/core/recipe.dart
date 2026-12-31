import 'dart:convert';

import 'cameras.dart';

/// What was done to a shot, as the engine reads it. `rust/core/src/recipe.rs` has the same and knows all versions.
class Recipe {
  const Recipe({required this.camera, required this.p, required this.seed, this.strength = 1, this.rest = const {}});

  factory Recipe.of(Camera c, {int seed = 1}) => Recipe(
    camera: c.id,
    p: c.p,
    seed: seed,
    strength: ((c.more['strength'] as num?) ?? 1).toDouble(),
    rest: {'flash': c.flash, for (final k in ownParts) k: ?c.more[k]},
  );

  /// What an own camera brings into a recipe beside its numbers. The other parts come through `Extras`.
  static const ownParts = ['look', 'table', 'edit'];

  factory Recipe.read(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    return Recipe(
      camera: j['camera'] as String,
      p: (j['p'] as Map<String, dynamic>?) ?? const {},
      seed: j['seed'] as int,
      strength: ((j['strength'] as num?) ?? 1).toDouble(),
      rest: {
        for (final e in j.entries)
          if (!const {'version', 'camera', 'p', 'seed', 'strength'}.contains(e.key)) e.key: e.value,
      },
    );
  }

  static const version = 3;

  final String camera;
  final Map<String, dynamic> p;

  /// Grain, dust and light leaks come from this number, so they are the same each time.
  final int seed;
  final double strength;

  /// All else, kept as it is.
  final Map<String, dynamic> rest;

  Recipe copyWith({Map<String, dynamic>? p, int? seed, double? strength, Map<String, dynamic>? rest}) => Recipe(
    camera: camera,
    p: p ?? this.p,
    seed: seed ?? this.seed,
    strength: strength ?? this.strength,
    rest: rest ?? this.rest,
  );

  String write() => jsonEncode({
    'version': version,
    'camera': camera,
    'p': p,
    'seed': seed,
    if (strength != 1) 'strength': strength,
    ...rest,
  });
}
