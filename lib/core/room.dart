import 'dart:io';
import 'dart:isolate';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'files/places.dart';
import 'log.dart';
import 'shots.dart';

/// Kinds of things that take room.
enum RoomFor {
  photos('Originals of photos'),
  raw('RAW files'),
  films('Films'),
  views('Pictures for the screen'),
  hidden('Private album'),
  bin('Bin'),
  looks('Looks, frames and settings'),
  again('What can be made again');

  const RoomFor(this.words);
  final String words;
}

const _films = {'.mov', '.mp4', '.mkv', '.webm', '.avi'};

/// Counts all files. `gone` are the folders of photos in the bin. For another thread, so it knows only plain things.
Map<RoomFor, int> countRoom(String data, String cache, Set<String> gone) {
  final out = {for (final k in RoomFor.values) k: 0};
  void add(RoomFor k, int n) => out[k] = out[k]! + n;
  void walk(Directory d, void Function(String path, int size) each) {
    if (!d.existsSync()) return;
    // A folder that vanishes in the middle of this is no reason to stop.
    for (final e in d.listSync(followLinks: false)) {
      try {
        if (e is Directory) {
          walk(e, each);
        } else if (e is File) {
          each(e.path, e.lengthSync());
        }
      } on FileSystemException {
        continue;
      }
    }
  }

  final shots = p.join(data, 'shots');
  walk(Directory(data), (path, size) {
    if (p.isWithin(cache, path)) return;
    if (p.isWithin(p.join(data, 'private'), path)) return add(RoomFor.hidden, size);
    if (!p.isWithin(shots, path)) {
      // On a computer with a folder of its own, finished photos lie beside.
      if (!p.isWithin(p.join(data, 'pictures'), path)) add(RoomFor.looks, size);
      return;
    }
    if (gone.contains(p.dirname(path)) || gone.contains(p.dirname(p.dirname(path)))) return add(RoomFor.bin, size);
    final end = p.extension(path).toLowerCase();
    add(
      p.basename(path).startsWith('view.')
          ? RoomFor.views
          : _films.contains(end)
          ? RoomFor.films
          : end == '.dng'
          ? RoomFor.raw
          : RoomFor.photos,
      size,
    );
  });
  walk(Directory(cache), (path, size) => add(RoomFor.again, size));
  return out;
}

/// How much room each kind takes. Count again with `ref.invalidate`.
final roomProvider = FutureProvider.autoDispose<Map<RoomFor, int>>((ref) {
  final places = ref.watch(placesProvider);
  final gone = {
    for (final s in ref.read(shotsProvider))
      if (s.gone != null) s.folder,
  };
  final (data, cache) = (places.data.path, places.cache.path);
  return Isolate.run(() => countRoom(data, cache, gone));
});

/// Deletes what yfcm can make again: finished copies, samples, small pictures. Nothing that a person made is in there.
/// What was written in the last minutes may still be on its way to another app and stays.
Future<int> freeRoom(Places places, {DateTime? now}) async {
  final old = (now ?? DateTime.now()).subtract(const Duration(minutes: 10));
  var bytes = 0;
  Future<void> sweep(Directory d) async {
    await for (final e in d.list(followLinks: false)) {
      try {
        if (e is Directory) {
          await sweep(e);
          if (await e.list().isEmpty) await e.delete();
        } else if (e is File) {
          // The list of what was seen in photos took hours to make.
          if (p.basename(e.path) == 'seen.json' && p.equals(d.path, places.cache.path)) continue;
          final s = await e.stat();
          if (s.modified.isAfter(old)) continue;
          await e.delete();
          bytes += s.size;
        }
      } on FileSystemException catch (err) {
        Log.say('room', err);
      }
    }
  }

  if (places.cache.existsSync()) await sweep(places.cache);
  PaintingBinding.instance.imageCache.clear();
  return bytes;
}
