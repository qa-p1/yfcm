import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/cameras.dart';
import '../core/look/extras.dart';
import '../core/looks.dart';
import '../core/own_cameras.dart';
import '../core/recipe.dart';

/// A camera on the bench, with every step since it was put there.
@immutable
class BenchState {
  const BenchState(this.steps, this.at, this.json, {this.moving = false, this.own});
  final List<Map<String, Object?>> steps;
  final int at;

  /// The camera as it is right now.
  final Map<String, Object?> json;
  final bool moving;

  /// The camera that is changed, or null for a new one.
  final Own? own;

  bool get canUndo => at > 0;
  bool get canRedo => at < steps.length - 1;
  bool get changed => json != steps.first;

  Part get p => (json['p'] as Part?) ?? const {};
  Camera get camera => Own(own?.id ?? 'own', json).camera;
  Recipe get recipe => recipeFor(camera, const {}, seed: 7);
}

/// Builds a camera out of numbers. The key is the id of an own camera, or empty for a new one.
class Bench extends Notifier<BenchState> {
  Bench(this.id);
  final String id;

  static const nothing = <String, Object?>{
    'name': 'My camera',
    'note': 'Built by hand.',
    'body': Own.usualBody,
    'p': <String, Object?>{},
  };

  @override
  BenchState build() {
    final own = ref.read(ownCamerasProvider).where((o) => o.id == id).firstOrNull;
    final first = own?.json ?? nothing;
    return BenchState([first], 0, first, own: own);
  }

  /// On the way of a finger. [settle] makes a step of it.
  void touch(Map<String, Object?> to) => state = BenchState(state.steps, state.at, to, moving: true, own: state.own);

  void settle() {
    if (!state.moving) return;
    final steps = [...state.steps.take(state.at + 1), state.json];
    state = BenchState(steps, steps.length - 1, state.json, own: state.own);
  }

  void step(Map<String, Object?> to) {
    settle();
    touch(to);
    settle();
  }

  /// Another word of the camera. Null takes it away.
  void put(String key, Object? value, {bool whole = false}) {
    final to = {
      for (final e in state.json.entries)
        if (e.key != key) e.key: e.value,
      key: ?value,
    };
    whole ? step(to) : touch(to);
  }

  /// One number of the look. What does nothing leaves no trace.
  void number(String key, Object? value) => put('p', state.p.with_(key, value));

  /// Begins with everything another camera has. Its body stays when one was chosen already.
  void startFrom(Camera? c) => step(c == null ? nothing : Own.from(c));

  void go(int by) {
    settle();
    final at = (state.at + by).clamp(0, state.steps.length - 1);
    state = BenchState(state.steps, at, state.steps[at], own: state.own);
  }

  /// Keeps it, as a new camera or in the place of the old one.
  Future<Own> keep(Map<String, Object?> said) async {
    settle();
    final all = ref.read(ownCamerasProvider.notifier);
    final json = {...state.json, ...said};
    if (state.own case final own?) {
      final o = Own(own.id, {...json, 'made': ?own.json['made']});
      await all.put(o);
      return o;
    }
    return all.add(json);
  }
}

final benchProvider = NotifierProvider.autoDispose.family<Bench, BenchState, String>(Bench.new);
