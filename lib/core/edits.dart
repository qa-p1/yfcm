import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cameras.dart';
import 'darkroom.dart';
import 'look/extras.dart';
import 'recipe.dart';
import 'shots.dart';

/// The parts of a recipe that can be copied by themselves, in the words of the screen.
enum EditPart {
  camera('Camera'),
  light('Light', edit: ['light']),
  colour('Colour', edit: ['colour']),
  curves('Curves', edit: ['curves']),
  colours('Eight colours', edit: ['colours']),
  tones('Tones', edit: ['wheels']),
  detail('Detail', edit: ['detail']),
  lens('Lens repair', edit: ['lens']),
  glass('Glass', rest: ['glass']),
  texture('Texture', rest: ['texture']),
  date('Date', rest: ['stamp']),
  frame('Frame and words', rest: ['frame']),
  // These belong to one picture, so they are offered and not ticked.
  crop('Crop', edit: ['crop'], own: true),
  local('Places', edit: ['local'], own: true),
  heal('Healing', edit: ['heal'], own: true);

  const EditPart(this.label, {this.edit = const [], this.rest = const [], this.own = false});
  final String label;

  /// Words inside of `edit`, and words of the recipe itself.
  final List<String> edit;
  final List<String> rest;
  final bool own;
}

/// What the numbers of a camera are in a recipe.
const _camera = ['look', 'table', 'flash'];

extension Edited on Recipe {
  Part get edit => (rest['edit'] as Part?) ?? const {};

  Recipe withRest(String key, Object? value) => copyWith(
    rest: {
      for (final e in rest.entries)
        if (e.key != key) e.key: e.value,
      key: ?value,
    },
  );

  /// The same with one word of `edit` changed. An empty edit is none at all.
  Recipe withEdit(String key, Object? value) {
    final to = edit.with_(key, (value is Map && value.isEmpty) || (value is List && value.isEmpty) ? null : value);
    return withRest('edit', to.isEmpty ? null : to);
  }

  /// Another camera in the same negative. What was chosen on top of it stays, and what the old camera brought along goes.
  Recipe withCamera(Camera to, {Camera? from, required DateTime taken}) {
    final fresh = Recipe.of(to, seed: seed);
    Object? brought(Camera c, Extra e) {
      final part = Usual.of(c, e);
      if (part == null) return null;
      return switch (e) {
        Extra.stamp => Extras.dated(part, taken: taken, camera: c.name),
        Extra.frame => Extras.framed(part, taken: taken, camera: c.name),
        // Nobody knows afterwards whether its flash would have fired.
        Extra.flash => null,
        _ => part,
      };
    }

    final out = {
      for (final e in rest.entries)
        if (!_camera.contains(e.key)) e.key: e.value,
      'flash': to.flash,
      for (final k in Recipe.ownParts)
        if (k != 'edit') k: ?fresh.rest[k],
    };
    for (final e in Extra.values) {
      if (e == Extra.flash) continue;
      final old = from == null ? null : brought(from, e);
      if (out[e.name] == null || (old != null && '${out[e.name]}' == '$old')) {
        out.remove(e.name);
        if (brought(to, e) case final part?) out[e.name] = part;
      }
    }
    final own = fresh.rest['edit'];
    if (own is Part) out['edit'] = {...own, ...edit};
    return Recipe(camera: to.id, p: fresh.p, seed: seed, strength: fresh.strength, rest: out);
  }

  /// The numbers of [from] in this recipe, only for [parts].
  Recipe pasted(Recipe from, Set<EditPart> parts) {
    var r = this;
    if (parts.contains(EditPart.camera)) {
      r = Recipe(
        camera: from.camera,
        p: from.p,
        seed: seed,
        strength: from.strength,
        rest: {
          for (final e in r.rest.entries)
            if (!_camera.contains(e.key)) e.key: e.value,
          for (final k in _camera) k: ?from.rest[k],
        },
      );
    }
    for (final part in parts) {
      for (final k in part.edit) {
        r = r.withEdit(k, part == EditPart.local ? _placesFor(from.edit[k]) : from.edit[k]);
      }
      for (final k in part.rest) {
        r = r.withRest(k, from.rest[k]);
      }
    }
    return r;
  }

  /// Where the sky or a person is was found in one photo and is wrong in every other.
  static Object? _placesFor(Object? places) {
    if (places is! List) return null;
    final out = [
      for (final p in places)
        if (p is! Map || p['file'] == null) p,
    ];
    return out.isEmpty ? null : out;
  }

  /// The parts that say anything here.
  Set<EditPart> get filled => {
    EditPart.camera,
    for (final p in EditPart.values)
      if (p.edit.any((k) => edit[k] != null) || p.rest.any((k) => rest[k] != null)) p,
  };
}

/// What was copied: a recipe and the parts of it that are wanted.
@immutable
class Copied {
  const Copied(this.recipe, this.parts);
  final Recipe recipe;
  final Set<EditPart> parts;
}

class EditCopy extends Notifier<Copied?> {
  @override
  Copied? build() => null;

  void take(Recipe r, Set<EditPart> parts) => state = Copied(r, parts);

  /// Puts it onto shots, one or a hundred, and hands back what they were, to undo it.
  Future<Map<Shot, Recipe>> paste(List<Shot> onto, {ValueChanged<int>? done}) async {
    final c = state;
    if (c == null) return const {};
    final was = <Shot, Recipe>{};
    final shots = ref.read(shotsProvider.notifier);
    final room = ref.read(darkroomProvider.notifier);
    for (final s in onto) {
      if (s.isFilm) continue;
      final old = await s.recipe();
      was[s] = old;
      var to = old.pasted(c.recipe, c.parts);
      if (c.parts.contains(EditPart.date)) to = _dated(to, s);
      await shots.cook(s, to);
      room.develop(s.id);
      done?.call(was.length);
    }
    return was;
  }

  /// Every photo keeps its own day.
  Recipe _dated(Recipe r, Shot s) {
    final stamp = r.rest['stamp'];
    if (stamp is! Part || stamp['date'] == null) return r;
    return r.withRest('stamp', {...stamp, 'date': Extras.when(s.taken)});
  }

  Future<void> putBack(Map<Shot, Recipe> was) async {
    for (final e in was.entries) {
      await ref.read(shotsProvider.notifier).cook(e.key, e.value);
      ref.read(darkroomProvider.notifier).develop(e.key.id);
    }
  }
}

final editCopyProvider = NotifierProvider<EditCopy, Copied?>(EditCopy.new);
