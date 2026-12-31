import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/bridge/api/own.dart' as rust;
import '../core/errors.dart';
import '../core/files/import.dart';
import '../core/log.dart';
import '../core/look/extras.dart';
import '../core/looks.dart';
import '../core/own_cameras.dart';
import '../core/recipe.dart';
import '../core/rust.dart';

/// Takes a look out of files. A test puts another one in.
typedef TakeLook = Future<rust.Stolen> Function(List<String> paths);
final takeLookProvider = Provider<TakeLook>(
  (ref) => (paths) async {
    await Rust.ready();
    return rust.stealLook(paths: paths);
  },
);

/// What a photo can have besides its colours, by the numbers of a camera.
enum Trait {
  grain('Grain', ['grain', 'gs']),
  glow('Glow', ['glow', 'halo']),
  edges('Dark corners', ['vig']);

  const Trait(this.label, this.keys);
  final String label;
  final List<String> keys;
}

/// A look on its way out of one to six photos.
@immutable
class Theft {
  const Theft({
    this.photos = const [],
    this.look,
    this.numbers = const {},
    this.colours = const [],
    this.contrast = 0,
    this.warmth = 0,
    this.colour = 0,
    this.ms = 0,
    this.off = const {},
    this.strength = 1,
    this.moving = false,
    this.busy = false,
    this.trouble,
  });

  final List<File> photos;

  /// Colours and tone, as they stand in a recipe. Null while nothing was taken.
  final Part? look;

  /// Grain, glow and edges as they were measured.
  final Part numbers;

  /// The main colours, written `#rrggbb`, dark to light.
  final List<String> colours;

  /// From -1 to 1.
  final double contrast;
  final double warmth;
  final double colour;
  final int ms;
  final Set<Trait> off;
  final double strength;
  final bool moving;
  final bool busy;
  final Trouble? trouble;

  /// How much of a trait there is, 0 to 100.
  double much(Trait t) => t.keys.map(numbers.number).reduce((a, b) => t == Trait.grain ? a : (a > b ? a : b));

  /// The numbers of the camera that comes out of it.
  Part get p => {
    for (final t in Trait.values)
      if (!off.contains(t) && much(t) > 0)
        for (final k in t.keys)
          if (numbers.number(k) > 0) k: numbers.number(k),
  };

  Map<String, Object?> camera({String name = 'Stolen', List<Object>? body}) => {
    'name': name,
    'note': photos.length == 1 ? 'Its look comes from a photo.' : 'Its look comes from ${photos.length} photos.',
    'body': body ?? Own.usualBody,
    'p': p,
    'look': ?look,
    if (strength != 1) 'strength': strength,
  };

  Recipe? get recipe => look == null ? null : recipeFor(Own('own', camera()).camera, const {}, seed: 7);

  Theft copyWith({Set<Trait>? off, double? strength, bool? moving}) => Theft(
    photos: photos,
    look: look,
    numbers: numbers,
    colours: colours,
    contrast: contrast,
    warmth: warmth,
    colour: colour,
    ms: ms,
    off: off ?? this.off,
    strength: strength ?? this.strength,
    moving: moving ?? this.moving,
    busy: busy,
    trouble: trouble,
  );
}

class Thief extends Notifier<Theft> {
  static const most = 6;

  @override
  Theft build() => const Theft();

  int _run = 0;

  Future<void> add(List<File> files) => _take([...state.photos, ...files].take(most).toList());
  Future<void> remove(File f) => _take([
    for (final o in state.photos)
      if (o != f) o,
  ]);

  Future<void> _take(List<File> photos) async {
    final run = ++_run;
    if (photos.isEmpty) {
      state = const Theft();
      return;
    }
    final was = state;
    state = Theft(
      photos: photos,
      look: was.look,
      numbers: was.numbers,
      colours: was.colours,
      contrast: was.contrast,
      warmth: was.warmth,
      colour: was.colour,
      off: was.off,
      strength: was.strength,
      busy: true,
    );
    try {
      final s = await ref.read(takeLookProvider)([for (final f in photos) f.path]);
      if (run != _run || !ref.mounted) return;
      state = Theft(
        photos: photos,
        look: jsonDecode(s.look) as Part,
        numbers: {
          for (final e in (jsonDecode(s.traits) as Part).entries)
            if (e.value case final num n when n > 0) e.key: (n * 10).round() / 10,
        },
        colours: [
          for (var i = 0; i + 2 < s.colours.length; i += 3)
            '#${[for (var k = 0; k < 3; k++) s.colours[i + k].toRadixString(16).padLeft(2, '0')].join()}',
        ],
        contrast: s.contrast,
        warmth: s.warmth,
        colour: s.strength,
        ms: s.ms,
        off: was.off,
        strength: was.strength,
      );
      Log.say('steal', '${photos.length} in ${s.ms} ms');
    } on Object catch (e) {
      Log.say('steal', e);
      if (run == _run && ref.mounted) state = const Theft(trouble: Trouble.openFailed);
    }
  }

  void strength(double v) => state = state.copyWith(strength: v, moving: true);
  void rest() => state = state.copyWith(moving: false);
  void turn(Trait t, bool on) => state = state.copyWith(off: on ? ({...state.off}..remove(t)) : {...state.off, t});
}

final thiefProvider = NotifierProvider.autoDispose<Thief, Theft>(Thief.new);

/// Where photos to steal from can come from, for the page.
Future<List<File>> pickFor(WidgetRef ref, PhotoSource from, {required int most}) =>
    ref.read(pickPhotosProvider)(from, most: most);
