import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'own_cameras.dart';

/// How a camera looks from outside.
class BodyLook {
  const BodyLook(this.shape, this.material, this.main, this.second, this.special);
  factory BodyLook.read(List<dynamic> l) =>
      BodyLook(l[0] as String, l[1] as String, _hex(l[2] as String), _hex(l[3] as String), l[4] as String);

  final String shape;
  final String material;

  /// Two colours, as 0xFFRRGGBB.
  final int main;
  final int second;

  /// What must be recognisable.
  final String special;

  static int _hex(String s) => 0xFF000000 | int.parse(s.substring(1), radix: 16);
  static String _name(int v) => '#${(v & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
  List<Object> write() => [shape, material, _name(main), _name(second), special];
}

/// One camera: a line of `assets/cameras.jsonl`, or one that the person made.
class Camera {
  const Camera({
    required this.id,
    required this.name,
    required this.group,
    required this.year,
    required this.note,
    this.words = '',
    this.seen = const [],
    this.of,
    required this.body,
    this.p = const {},
    this.flash = 'none',
    this.stamp,
    this.frame,
    this.aspect,
    this.lens,
    this.mode,
    this.fps,
    this.reel = const {},
    this.more = const {},
  });

  factory Camera.read(Map<String, dynamic> j) => Camera(
    id: j['id'] as String,
    name: j['name'] as String,
    group: j['group'] as String,
    year: j['year'] as int,
    note: j['note'] as String,
    words: (j['words'] as String?) ?? '',
    seen: [...?(j['seen'] as List<dynamic>?)?.cast<String>()],
    body: BodyLook.read(j['body'] as List<dynamic>),
    p: (j['p'] as Map<String, dynamic>?) ?? const {},
    flash: (j['flash'] as String?) ?? 'none',
    stamp: j['stamp'] as String?,
    frame: j['frame'] as String?,
    aspect: j['aspect'] as String?,
    lens: j['lens'] as String?,
    mode: j['mode'] as String?,
    fps: (j['fps'] as num?)?.toDouble(),
    reel: (j['reel'] as Map<String, dynamic>?) ?? const {},
  );

  final String id;
  final String name;
  final String group;
  final int year;
  final String note;

  /// What else a person may look for: moods, places, colours, things to photograph.
  final String words;

  /// The five sample pictures that suit it, by their names in `assets/samples`, the best one first.
  final List<String> seen;

  /// The camera that this one is a version of.
  final String? of;
  final BodyLook body;

  /// The look, as in `docs/cameras.md`. The engine reads it.
  final Map<String, dynamic> p;
  final String flash;
  final String? stamp;
  final String? frame;
  final String? aspect;
  final String? lens;
  final String? mode;
  final double? fps;

  /// What moves when it films: `reel` in `docs/engine.md`.
  final Map<String, dynamic> reel;

  /// The same camera under a name that the person gave.
  Camera version({required String id, required String name}) => Camera(
    id: id,
    name: name,
    group: group,
    year: year,
    note: note,
    words: '$words ${this.name}',
    seen: seen,
    of: this.id,
    body: body,
    p: p,
    flash: flash,
    stamp: stamp,
    frame: frame,
    aspect: aspect,
    lens: lens,
    mode: mode,
    fps: fps,
    reel: reel,
    more: more,
  );

  /// What a camera of the person has on top: parts of a recipe by their names. Empty for those that come with yfcm.
  final Map<String, Object?> more;

  /// Made, stolen or received by the person.
  bool get own => group == ownGroup;
  static const ownGroup = 'own';

  bool get films => group == 'video';

  /// Width to height of one picture lying down, or null when it takes any shape.
  double? get shape {
    final a = aspect?.split('x ').last;
    if (a == null) return null;
    final parts = a.split(':').map(double.parse).toList();
    return parts.length == 1 ? parts[0] : parts[0] / parts[1];
  }
}

List<Camera> readCameras(String lines) => [
  for (final l in const LineSplitter().convert(lines))
    if (l.trim().isNotEmpty) Camera.read(jsonDecode(l) as Map<String, dynamic>),
];

final _broughtProvider = FutureProvider<List<Camera>>(
  (ref) async => readCameras(await rootBundle.loadString('assets/cameras.jsonl')),
);

/// The cameras that come with yfcm, in their order, and behind them those that the person made.
final camerasProvider = FutureProvider<List<Camera>>((ref) async {
  final own = ref.watch(ownCamerasProvider);
  return [...await ref.watch(_broughtProvider.future), for (final o in own) o.camera];
});
