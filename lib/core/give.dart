import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/photo.dart' as rust;
import 'bridge/api/sight.dart' show photoSay;
import 'darkroom.dart';
import 'errors.dart';
import 'export.dart';
import 'files/import.dart';
import 'files/places.dart';
import 'files/share.dart';
import 'files/whole.dart';
import 'moving.dart';
import 'originals.dart';
import 'rust.dart';
import 'seen.dart';
import 'settings.dart';
import 'shots.dart';

/// How photos leave yfcm.
@immutable
class GiveWish {
  const GiveWish({
    this.original = false,
    this.data = true,
    this.place = false,
    this.small = false,
    this.shape = 0,
    this.rim = 0,
    this.around = 'blur',
  });

  /// What the person chose last. The original and the place are asked for each time, so nothing goes out by habit.
  factory GiveWish.read(Map<String, Object?> j) => GiveWish(
    data: j['data'] != false,
    small: j['small'] == true,
    shape: ((j['shape'] as num?) ?? 0).toDouble(),
    rim: ((j['rim'] as num?) ?? 0).toDouble(),
    around: (j['around'] as String?) ?? 'blur',
  );
  Map<String, Object?> write() => {'data': data, 'small': small, 'shape': shape, 'rim': rim, 'around': around};

  /// What the lens saw, without the look.
  final bool original;

  /// Light, lens and time.
  final bool data;
  final bool place;

  /// Not larger than a screen needs.
  final bool small;

  /// Width to height of a shape that the whole photo is put into. 0 is none.
  final double shape;
  final double rim;

  /// `blur` or a colour.
  final String around;

  /// As good as new on every screen, and small enough to send.
  static const smallSide = 2048;

  /// The longest side of a photo with this shape, so that the whole file is no larger than [smallSide]. 0 is all of it.
  int sideOf(double ratio) {
    if (!small) return 0;
    if (shape == 0) return smallSide;
    final wide = shape < 1 ? smallSide * shape : smallSide.toDouble(), high = wide / shape;
    final w = min(wide, high * ratio);
    return max(w, w / ratio).round();
  }

  GiveWish copyWith({
    bool? original,
    bool? data,
    bool? place,
    bool? small,
    double? shape,
    double? rim,
    String? around,
  }) => GiveWish(
    original: original ?? this.original,
    data: data ?? this.data,
    place: place ?? this.place,
    small: small ?? this.small,
    shape: shape ?? this.shape,
    rim: rim ?? this.rim,
    around: around ?? this.around,
  );
}

const giveSetting = Setting<Map<String, Object?>>('give', {});

/// Shapes that other apps show, by what they are for and not by whose they are.
final giveShapes = <double, String>{
  0: 'As it is',
  1: 'Square',
  0.8: 'Post 4:5',
  0.75: '3:4',
  0.5625: 'Story 9:16',
  16 / 9: 'Wide 16:9',
};

/// Makes the files that go to another app or device, in a folder of the cache.
class PhotoGiver {
  PhotoGiver(this._ref);
  final Ref _ref;

  Directory get _folder => Directory(p.join(_ref.read(placesProvider).cache.path, 'give'));

  /// Whether there is an original to give: a page was laid here, and some originals were let go.
  static bool hasOriginal(Shot s) => !s.isPage && !s.isFlat && !s.isFilm;

  /// One file for each. `goOn` hears how many are done, and false stops it. Then nothing comes back.
  Future<List<File>> files(List<Shot> shots, GiveWish w, {bool Function(int done)? goOn}) async {
    await _drop();
    final to = Directory(p.join(_folder.path, '${DateTime.now().microsecondsSinceEpoch}'));
    await to.create(recursive: true);
    final names = <String>{}, out = <File>[];
    try {
      for (final (i, s) in shots.indexed) {
        if (!(goOn?.call(i) ?? true)) return const [];
        final made = await _one(s, w, p.join(to.path, 'making'));
        // The usual name tells the second in which a photo was taken.
        final name = w.data ? p.basenameWithoutExtension(nameOf(s)) : 'yfcm-${s.isFilm ? 'film' : 'photo'}';
        final end = p.extension(made.path);
        var free = '$name$end';
        for (var n = 2; !names.add(free); n++) {
          free = '$name-$n$end';
        }
        out.add(await made.rename(p.join(to.path, free)));
      }
      return out;
    } on Object catch (e) {
      if (e is YfTrouble) rethrow;
      throw YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.shareFailed, e);
    }
  }

  Future<File> _one(Shot s, GiveWish w, String to) async {
    // They go as they are.
    if (s.isFilm || s.moves) {
      final f = await _ref.read(darkroomProvider.notifier).finished(s);
      return f.copy('$to${p.extension(f.path)}');
    }
    final spot = w.place ? _ref.read(spotOfProvider)(s) : null;
    final place = spot == null ? null : Float64List.fromList(spot.write());
    final original = w.original && hasOriginal(s);
    if (original) {
      final end = p.extension(s.original).toLowerCase(), out = File('$to$end');
      await Rust.loaded();
      if (await photoSay(from: s.originalPath, to: out.path, data: w.data, place: place)) return out;
      // Only a JPEG can be told to say less. Another kind goes as it is when nothing in it was held back.
      final said = await rust.facts(path: s.originalPath);
      final tells = said == null ? null : (jsonDecode(said) as Map<String, Object?>)['place'];
      if (w.data && (w.place || tells == null)) return File(s.originalPath).copy(out.path);
    }
    final out = File('$to.jpg');
    if (original || w.shape > 0 || w.small) {
      final made = await _ref
          .read(exporterProvider)
          .make(
            s,
            original ? Importer.plain(1) : await s.recipe(),
            ExportWish(
              longest: original ? 0 : w.sideOf(s.ratio),
              data: w.data,
              shape: original ? 0 : w.shape,
              rim: original || w.shape == 0 ? 0 : w.rim,
              around: w.around,
            ),
          );
      await made.rename(out.path);
      if (place != null) await photoSay(from: out.path, to: out.path, data: w.data, place: place);
      return out;
    }
    final f = await _ref.read(darkroomProvider.notifier).finished(s);
    await Rust.loaded();
    if (await photoSay(from: f.path, to: out.path, data: w.data, place: place)) return out;
    throw YfTrouble(Trouble.shareFailed, 'the finished photo is no JPEG');
  }

  /// Mail and the like read a file long after it was handed over, so it stays for a day.
  Future<void> _drop() async {
    final old = DateTime.now().subtract(const Duration(days: 1)).microsecondsSinceEpoch;
    try {
      if (!_folder.existsSync()) return;
      await for (final f in _folder.list()) {
        if ((int.tryParse(p.basename(f.path)) ?? 0) < old) await f.delete(recursive: true);
      }
    } on FileSystemException {
      // Another app still holds one. The next time.
    }
  }
}

final photoGiverProvider = Provider<PhotoGiver>(PhotoGiver.new);

/// Hands files to the system. A test hears of it here.
final sharerProvider = Provider<Future<void> Function(List<String> paths)>((ref) => shareFiles);
