import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/sight.dart' as rust;
import 'darkroom.dart';
import 'files/import.dart';
import 'files/places.dart';
import 'files/whole.dart';
import 'log.dart';
import 'many.dart';
import 'moving.dart';
import 'recipe.dart';
import 'rust.dart';
import 'settings.dart';
import 'shots.dart';

/// Which originals stay.
enum KeepOriginals {
  all('Keep all', 'Every look can be changed, also years later.'),
  hearts('Keep those with a heart', 'Photos without a heart keep only the finished picture after a week.'),
  month('Keep all for 30 days', 'After that only the finished picture stays, with a heart or without.');

  const KeepOriginals(this.words, this.says);
  final String words;
  final String says;

  static KeepOriginals of(Map<String, Object?> settings) => values.asNameMap()[settings.pick(originalsSetting)] ?? all;
}

const originalsSetting = Setting('originals', 'all');

/// A photo whose original was let go. Its finished picture stands for the original now.
extension Flat on Shot {
  bool get isFlat => rest['flat'] == true;
}

/// Whether the original of a photo may go now.
bool mayGo(Shot s, KeepOriginals keep, DateTime now) {
  // A film is its own original, a page is made of others, and what waits is not finished for the person.
  if (keep == KeepOriginals.all || s.isFlat || s.isFilm || s.film != null || s.isPage || s.moves || s.seen == 0)
    return false;
  if (s.gone != null || s.rest.containsKey('waits') || s.camera == 'none') return false;
  final days = now.difference(s.taken).inDays;
  return switch (keep) {
    KeepOriginals.all => false,
    KeepOriginals.hearts => !s.heart && days >= 7,
    KeepOriginals.month => days >= 30,
  };
}

/// Puts the finished picture in the place of an original, one photo after the other, and never without looking first
/// whether it is whole. What breaks off in the middle is finished after the next start.
class Originals extends Notifier<int> {
  var _busy = false;

  @override
  int build() => 0;

  File get _note => ref.read(placesProvider).file('letting-go.json');

  /// How many originals would go and how much room they take.
  Future<(int, int)> would(KeepOriginals keep, {DateTime? now}) async {
    var n = 0, bytes = 0;
    for (final s in ref.read(shotsProvider)) {
      if (!mayGo(s, keep, now ?? DateTime.now())) continue;
      n++;
      for (final f in [s.originalPath, ?s.rawPath]) {
        bytes += await File(f).length().onError((_, _) => 0);
      }
      bytes -= await File(s.viewPath).length().onError((_, _) => 0) * 3;
    }
    return (n, bytes < 0 ? 0 : bytes);
  }

  /// Lets go of those that may go. The state counts those that are left to do.
  Future<int> letGo({DateTime? now}) async {
    if (_busy) return 0;
    _busy = true;
    var done = 0;
    try {
      await ref.read(shotsProvider.notifier).ready;
      await _goOn();
      final keep = KeepOriginals.of(ref.read(settingsProvider));
      final still = [
        for (final s in ref.read(shotsProvider))
          if (mayGo(s, keep, now ?? DateTime.now())) s,
      ];
      for (final (i, s) in still.indexed) {
        if (!ref.mounted || KeepOriginals.of(ref.read(settingsProvider)) != keep) break;
        state = still.length - i;
        while (ref.mounted && ref.read(darkroomProvider).waiting > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        if (!ref.mounted) break;
        try {
          if (await _flatten(ref.read(shotsProvider.notifier).now(s.id))) done++;
        } on Object catch (e) {
          // The original stays, and the next start tries again.
          Log.say('original', e);
        }
      }
    } finally {
      _busy = false;
      if (ref.mounted) state = 0;
    }
    return done;
  }

  Future<bool> _flatten(Shot? shot) async {
    if (shot == null) return false;
    final was = await shot.recipe();
    // Several originals under one recipe.
    if (was.joins != null) return false;
    final made = await ref.read(darkroomProvider.notifier).finished(shot);
    final to = File(p.join(shot.folder, 'finished.jpg'));
    await copyWhole(made, to);
    await Rust.loaded();
    if (!await rust.photoWhole(path: to.path)) {
      await to.delete();
      return false;
    }
    // From here on everything that is needed lies on the disk, and the rest can be done again.
    await writeWhole(_note, utf8.encode(jsonEncode({'id': shot.id})));
    await _goOn();
    return true;
  }

  /// Finishes what was begun.
  Future<void> _goOn() async {
    final note = _note;
    if (!note.existsSync()) return;
    final shots = ref.read(shotsProvider.notifier);
    try {
      final shot = shots.now((jsonDecode(await note.readAsString()) as Map)['id'] as String);
      if (shot != null && File(p.join(shot.folder, 'finished.jpg')).existsSync()) {
        final was = await shot.recipe();
        if (was.camera != 'none') {
          // How it was made stays readable, though it cannot be made again.
          await writeWhole(File(p.join(shot.folder, 'recipe-before.json')), utf8.encode(was.write()));
          final Recipe plain = Importer.plain(was.seed);
          await shots.noteDown(Directory(shot.folder), plain);
        }
        await shots.change(
          shot.id,
          (s) => s.copyWith(
            original: 'finished.jpg',
            raw: () => null,
            rest: {...s.rest, 'flat': true, 'cooked': (((s.rest['cooked'] as num?) ?? 0) + 1).toInt()},
          ),
        );
        // The next start would find what is left of an original and take it for one.
        await for (final f in Directory(shot.folder).list()) {
          final name = p.basename(f.path);
          if (name.startsWith('original.') || const {'depth.png', 'history.json'}.contains(name)) await f.delete();
        }
      }
      await note.delete();
    } on Object catch (e) {
      Log.say('original', e);
    }
  }
}

final originalsProvider = NotifierProvider<Originals, int>(Originals.new);
