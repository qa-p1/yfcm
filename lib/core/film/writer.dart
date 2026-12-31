import 'dart:typed_data';

import '../bridge/api/film.dart' as rust;
import '../rust.dart';

export '../bridge/api/film.dart' show FilmMade, FilmPlan;

/// The ways to pack a film, by the names that Rust knows. What a system does not have is not in [FilmWriter.kinds].
abstract final class FilmKind {
  static const usual = 'usual', jpeg = 'jpeg', avc = 'avc', hevc = 'hevc', hevc10 = 'hevc10', proRes = 'prores';
}

/// `2026-12-30T20:15:00+05:30`, the way films say when they were taken.
String filmTime(DateTime t) {
  final by = t.timeZoneOffset;
  String two(int n) => '${n.abs()}'.padLeft(2, '0');
  return '${t.toIso8601String().substring(0, 19)}'
      '${by.isNegative ? '-' : '+'}${two(by.inHours)}:${two(by.inMinutes.remainder(60))}';
}

/// What a film is before its first picture. `kind` is one of [FilmKind], `rate` 0 is a film without sound.
rust.FilmPlan filmPlan({
  required int wide,
  required int high,
  double fps = 30,
  String kind = FilmKind.usual,
  double mbit = 0,
  int rate = 0,
  int channels = 1,
  int quarters = 0,
  DateTime? taken,
  (double, double)? place,
  String camera = '',
  String? liveId,
  double liveStill = 0,
  int? timecode,
}) => rust.FilmPlan(
  wide: wide,
  high: high,
  fps: fps,
  kind: kind,
  mbit: mbit,
  rate: rate,
  channels: channels,
  quarters: quarters,
  taken: filmTime(taken ?? DateTime.now()),
  place: place == null ? null : Float64List.fromList([place.$1, place.$2]),
  camera: camera,
  liveId: liveId,
  liveStill: liveStill,
  timecode: timecode,
);

/// A film on its way to the disk, made out of finished pictures and sound. Until [end] its file is called `name.part`, so a
/// film with its right name is always whole. Rust code that has its pictures in memory uses `film::open_writer`.
class FilmWriter {
  FilmWriter._(this._id, this.path);
  final int _id;
  final String path;

  /// What this system can write, the usual one first. Every system has [FilmKind.jpeg].
  static Future<List<String>> kinds() async {
    await Rust.ready();
    return rust.filmKinds();
  }

  /// How the name of such a film must end, without the dot: `mov` or `mp4`.
  static Future<String> ending([String kind = FilmKind.usual]) async {
    await Rust.ready();
    return rust.filmEnding(kind: kind);
  }

  /// Millions of bits in a second that suit a film.
  static Future<double> mbit(rust.FilmPlan plan) async {
    await Rust.ready();
    return rust.filmMbit(plan: plan);
  }

  static Future<FilmWriter> begin(String path, rust.FilmPlan plan) async {
    await Rust.ready();
    return FilmWriter._(await rust.filmBegin(path: path, plan: plan), path);
  }

  /// Adds a JPEG or PNG, `seconds` after the first one. Larger ones are cut to the film from their middle.
  Future<void> picture(String file, double seconds) => rust.filmPicture(id: _id, file: file, time: seconds);

  /// Adds the next sound, from -1 to 1, channels beside each other.
  Future<void> sound(List<double> samples) => rust.filmSound(id: _id, samples: samples);

  Future<rust.FilmMade> end() => rust.filmEnd(id: _id);

  /// Nobody wants it any more.
  Future<void> drop() => rust.filmDrop(id: _id);

  /// Makes a whole film of one that was interrupted. `path` is its right name, and only `path.part` is there.
  static Future<rust.FilmMade> settle(String path) async {
    await Rust.ready();
    return rust.filmSettle(path: path);
  }
}
