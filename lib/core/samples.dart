import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/photo.dart' as rust;
import 'cameras.dart';
import 'closet.dart';
import 'darkroom.dart';
import 'files/places.dart';
import 'files/whole.dart';
import 'log.dart';
import 'looks.dart';
import 'recipe.dart';
import 'rust.dart';
import 'shooter.dart';
import 'shots.dart';

/// What a camera is tried on: one of the pictures in `assets/samples`, or a photo of the person.
typedef Subject = String;

/// The last photo of the person, as a subject.
const lastPhoto = 'last photo';

/// The pictures that come with yfcm, with words for people who do not see them.
const subjects = <Subject, String>{
  'canal': 'A canal between old houses',
  'lane': 'A yellow house by day',
  'house': 'A brick house by the water',
  'sunset': 'The sun over the sea',
  'beach': 'An empty beach',
  'meadow': 'A golden tree in a meadow',
  'morning': 'Morning light on grass',
  'night': 'Lit windows at night',
  'hall': 'A bright hall in the evening',
  'bridge': 'A bridge at sunset',
  'coffee': 'A cup of coffee',
  'cat': 'A cat',
};

/// A sample on its way: which recipe on which picture, and how large.
class SampleOrder {
  SampleOrder({required this.subject, required this.recipe, required this.shape, this.longest = 640});

  final Subject subject;
  final Recipe recipe;
  final double shape;
  final int longest;

  /// Another number, setting or size is another file. FNV, because the hash of a string changes with each start.
  late final String name = () {
    var h = 0xcbf29ce484222325;
    for (final b in utf8.encode('$subject $shape $longest ${recipe.write()}')) {
      h = (h ^ b) * 0x100000001b3;
    }
    return '${recipe.camera.replaceAll('~', '_')}-${h.toUnsigned(64).toRadixString(36)}.jpg';
  }();
}

/// Makes pictures for a shelf: what a page asked for last comes first, from its top down, one after the other, and never while a photo is taken or
/// developed. A finished one stays in the cache until the system needs the room.
class Samples {
  Samples(this._ref);
  final Ref _ref;

  final _asked = <String, (SampleOrder, Completer<File?>, List<bool Function()>)>{};

  /// Which page or part of a list asked: everything from one frame belongs together.
  final _turns = <String, int>{};
  int _turn = 0;
  bool _same = false;
  bool _busy = false;
  bool _over = false;

  /// How many were really made.
  int made = 0;

  Directory get _folder => Directory(p.join(_ref.read(placesProvider).cache.path, 'samples'));
  File fileOf(SampleOrder o) => File(p.join(_folder.path, o.name));

  /// The picture when it is there already.
  File? ready(SampleOrder o) {
    final f = fileOf(o);
    return f.existsSync() ? f : null;
  }

  /// The picture as soon as it is made. Null when nobody [wants] it any more, or when it cannot be made.
  Future<File?> make(SampleOrder o, {bool Function()? wants}) {
    final there = ready(o);
    if (there != null) return Future.value(there);
    if (!_same) {
      _same = true;
      _turn++;
      scheduleMicrotask(() => _same = false);
    }
    _turns[o.name] = _turn;
    // Asked again, it stands with the newest.
    final old = _asked.remove(o.name);
    final entry = old ?? (o, Completer<File?>(), <bool Function()>[]);
    entry.$3.add(wants ?? () => true);
    _asked[o.name] = entry;
    if (!_busy) unawaited(_work());
    return entry.$2.future;
  }

  void end() {
    _over = true;
    for (final e in _asked.values) {
      e.$2.complete(null);
    }
    _asked.clear();
  }

  /// A photo always goes first.
  bool get _wait => _ref.read(darkroomProvider).waiting > 0 || (_ref.read(shooterProvider).taking > 0);

  Future<void> _work() async {
    _busy = true;
    try {
      // The page that asks shall stand before the card starts to draw.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      while (!_over && _asked.isNotEmpty) {
        if (_wait) {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          continue;
        }
        final newest = _asked.keys.map((n) => _turns[n]!).reduce(max);
        final name = _asked.keys.firstWhere((n) => _turns[n] == newest);
        final (o, done, wants) = _asked[name]!;
        if (!wants.any((w) => w())) {
          _forget(name);
          done.complete(null);
          continue;
        }
        File? file;
        try {
          file = await _one(o);
        } on Object catch (e) {
          Log.say('sample', e);
        }
        if (_over) return;
        _forget(name);
        done.complete(file);
        // A breath for the live picture.
        await Future<void>.delayed(const Duration(milliseconds: 12));
      }
    } finally {
      _busy = false;
    }
  }

  void _forget(String name) {
    _asked.remove(name);
    _turns.remove(name);
  }

  Future<File?> _one(SampleOrder o) async {
    final from = await source(o.subject);
    if (from == null) return null;
    await Rust.ready();
    await _folder.create(recursive: true);
    final to = fileOf(o), part = '${to.path}.part';
    await rust.develop(
      d: rust.Develop(
        from: from.path,
        recipe: o.recipe.write(),
        shape: o.shape,
        mirror: false,
        zoom: 1,
        longest: o.longest,
      ),
      to: part,
      quality: 86,
    );
    made++;
    return File(part).rename(to.path);
  }

  /// The picture itself as a file: one of ours is copied out of the app once, a photo is its original.
  Future<File?> source(Subject s) async {
    if (s == lastPhoto) {
      final last = _ref.read(lastShotProvider);
      return last == null ? null : File(last.originalPath);
    }
    if (s.startsWith('/') || s.contains(':')) return File(s);
    final f = File(p.join(_folder.path, 'from', '$s.jpg'));
    if (!f.existsSync()) {
      final data = await rootBundle.load('assets/samples/$s.jpg');
      await writeWhole(f, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    }
    return f;
  }
}

final samplesProvider = Provider<Samples>((ref) {
  final s = Samples(ref);
  ref.onDispose(s.end);
  return s;
});

/// The newest photo of the person that is not hidden, for a sample of their own.
final lastShotProvider = Provider<Shot?>(
  (ref) => ref.watch(rollProvider.select((r) => r.where((s) => s.seen > 0 && !s.isFilm).firstOrNull)),
);

/// A camera on a subject, just as it would take it: with its own paper, date and flash, and with the settings that the
/// person gave this camera, but without the frame or glass that they chose for the next shot.
SampleOrder sampleOf(
  Camera c,
  Subject subject,
  Map<String, Object?> settings, {
  int longest = 640,
  bool lying = true,
  bool paper = true,
}) {
  final only = {
    for (final k in [tweaks.name, versionsSetting.name])
      if (settings[k] != null) k: settings[k],
  };
  final own = c.shape ?? 4 / 3;
  final dark = const {'night', 'hall'}.contains(subject);
  var r = recipeFor(
    c,
    only,
    // Fixed, so that a sample stays the same, and another one for each camera.
    seed: 1 + c.id.codeUnits.fold(7, (v, u) => (v * 31 + u) & 0x3FFFFFF),
    now: DateTime(c.year, 8, 14, 18, 30),
    flashes: dark,
  );
  if (!paper && r.rest.containsKey('frame')) {
    r = r.copyWith(
      rest: {
        for (final e in r.rest.entries)
          if (e.key != 'frame') e.key: e.value,
      },
    );
  }
  return SampleOrder(
    subject: subject,
    recipe: r,
    // Half frames stand upright in every camera.
    shape: own < 1 || lying ? own : 1 / own,
    longest: longest,
  );
}
