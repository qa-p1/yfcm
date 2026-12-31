import 'package:flutter/foundation.dart';

import '../cameras.dart';
import '../settings.dart';

/// A part of a recipe as it stands in the file: its words are in `docs/engine.md`.
typedef Part = Map<String, Object?>;

/// The parts that a person can put on a shot, by their names in the recipe.
enum Extra {
  flash,
  glass,
  texture,
  stamp,
  frame;

  /// Said for a part that the person took away although the camera has it.
  static const without = 'none';
}

/// What the person chose for the next shots. A part that is not in here is the one of the camera in use.
const extrasSetting = Setting<Part>('extras', {});

/// What a camera puts on a shot by itself: the date, paper and glass that belong to it.
@immutable
class Usual {
  const Usual._();

  static Part? of(Camera c, Extra e) => switch (c.more[e.name]) {
    final Part own => own,
    _ => _of(c, e),
  };

  static Part? _of(Camera c, Extra e) => switch (e) {
    Extra.texture => null,
    Extra.flash => c.flash == 'none' ? null : {'kind': c.flash == 'colour' ? 'hard' : c.flash, 'much': 0.7},
    Extra.stamp => c.stamp == null ? null : {'style': c.stamp},
    Extra.glass => switch (c.lens) {
      'prism' => {
        'prism': {'kind': 'double', 'x': 0.45, 'y': 0.5, 'angle': 20.0, 'much': 0.6},
      },
      'star' => {
        'star': {'rays': 4, 'long': 0.4, 'angle': 45.0, 'much': 0.6},
        'sparkle': 0.4,
      },
      'mirrors' => {
        'mirrors': {'count': 6, 'x': 0.42, 'y': 0.46, 'angle': 12.0},
      },
      _ => null,
    },
    Extra.frame => switch (c.frame) {
      null => null,
      'instant square' => {'kind': 'square'},
      'instant mini' => {'kind': 'mini'},
      'instant wide' => {'kind': 'wide'},
      'instant classic' => {'kind': 'classic'},
      'instant black' => {'kind': 'square', 'paper': '#17161a'},
      'film holes' => {'kind': 'holes'},
      'deckle' => {'kind': 'print', 'edge': 'deckle'},
      'rounded gate' => {'kind': 'gate'},
      'grid 4' => {'kind': 'grid'},
      // The words of the others are the same in both files.
      final same => {'kind': same},
    },
  };
}

/// The shape of a picture that belongs to a frame, lying down where it has two sides: width to height.
const frameShapes = <String, double>{
  'square': 1, 'classic': 1, 'medium': 1, 'circle': 1, 'grid': 1, //
  'mini': 3 / 4, 'half': 3 / 4, 'wide': 8 / 5, 'peel': 4 / 5, 'plate': 4 / 5,
  'film': 3 / 2, 'slide': 3 / 2, 'contact': 3 / 2, 'holes': 16 / 9,
};

/// Everything that goes onto the next shot, with what the camera brings along.
@immutable
class Extras {
  const Extras(this.own);
  Extras.of(Map<String, Object?> settings) : own = settings.pick(extrasSetting);

  final Part own;

  /// Whether the person said anything about a part.
  bool says(Extra e) => own.containsKey(e.name);

  /// The part as it is now with a camera, or null when there is none.
  Part? on(Camera c, Extra e) {
    final said = own[e.name];
    if (said is Part) return said.isEmpty ? null : said;
    return said == null ? Usual.of(c, e) : null;
  }

  /// `null` goes back to the camera.
  Extras put(Extra e, Object? value) => Extras({
    for (final o in own.entries)
      if (o.key != e.name) o.key: o.value,
    e.name: ?value,
  });

  /// Shape of the picture that the frame asks for, or null.
  double? shape(Camera c) {
    final f = on(c, Extra.frame);
    if (f == null || !says(Extra.frame)) return null;
    return (f['hole'] as num?)?.toDouble() ?? frameShapes[f['kind']];
  }

  /// How much a front lens pressed the picture together. 1 is none.
  double stretch(Camera c) => ((on(c, Extra.glass)?['unsqueeze'] as num?) ?? 1).toDouble().clamp(1, 2.5);

  /// The words for a recipe. `flashes` says that the lamp of the device lights this shot: then the flash of the camera
  /// falls off as it did. One that the person chose is always there.
  Map<String, Object?> recipe(Camera c, {required DateTime now, bool flashes = false}) {
    final out = <String, Object?>{};
    for (final e in Extra.values) {
      final part = on(c, e);
      if (part == null) continue;
      if (e == Extra.flash && !says(e) && !flashes) continue;
      out[e.name] = switch (e) {
        Extra.stamp => dated(part, taken: now, camera: c.name),
        Extra.frame => framed(part, taken: now, camera: c.name),
        _ => part,
      };
    }
    return out;
  }

  static String when(DateTime t) => t.toIso8601String().substring(0, 16);

  /// The date part as the engine reads it. `off` takes the date away and leaves the words at the edge.
  static Part dated(Part s, {required DateTime taken, required String camera}) => {
    for (final e in s.entries)
      if (e.key != 'date' && e.key != 'line') e.key: e.value,
    if (s['off'] != true) 'date': s['date'] ?? when(taken),
    if (s['line'] case final Part l)
      'line': {
        ...l,
        'text': [
          if ((l['words'] as String? ?? '').trim() case final w when w.isNotEmpty) w,
          if (l['camera'] == true) camera,
        ].join('  '),
      },
  };

  /// The frame as the engine reads it, with the date and the data of the shot.
  static Part framed(Part f, {required DateTime taken, required String camera}) {
    final data = f['data'];
    return {
      ...f,
      if (f['date'] == true) 'date': when(taken),
      if (data is Part)
        'data': {...data, 'name': data['name'] ?? camera, 'under': data['under'] ?? _said(taken), 'facts': true},
    };
  }

  static const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October', //
    'November', 'December',
  ];
  static String _said(DateTime t) =>
      '${t.day} ${months[t.month - 1]} ${t.year}, ${t.hour}:${'${t.minute}'.padLeft(2, '0')}';
}

/// Small changes to a part, so that editors stay short.
extension PartWords on Part {
  double number(String key, [double usual = 0]) => ((this[key] as num?) ?? usual).toDouble();

  Part? inner(String key) => this[key] as Part?;

  /// The same with `key` set, or without it when the value is null.
  Part with_(String key, Object? value) => {
    for (final e in entries)
      if (e.key != key) e.key: e.value,
    key: ?value,
  };
}
