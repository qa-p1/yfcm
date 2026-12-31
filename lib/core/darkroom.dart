import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/photo.dart' as rust;
import 'bridge/api/play.dart' as play;
import 'bridge/api/sight.dart' show photoSay;
import 'depth.dart';
import 'errors.dart';
import 'files/places.dart';
import 'files/whole.dart';
import 'film/cut.dart' show CutShot;
import 'film/plays.dart';
import 'film/room.dart';
import 'film/writer.dart';
import 'log.dart';
import 'moving.dart';
import 'place.dart';
import 'recipe.dart';
import 'rust.dart';
import 'settings.dart';
import 'shots.dart';
import 'waiting.dart';

/// Finished photos go into the photos of the system, or on a computer into the folder for pictures.
const saveFinished = Setting('saveFinished', true);

/// How good the JPEG is, 1 to 100.
const quality = Setting('quality', 95);

/// How the darkroom makes a picture of a shot. A film or a bridge to another tool can stand in for it in a test.
rust.Develop developOf(Shot s, Recipe r, {int longest = 0, bool? mirror}) => rust.Develop(
  from: s.originalPath,
  recipe: r.write(),
  shape: ((r.rest['shape'] as num?) ?? 0).toDouble(),
  mirror: mirror ?? (r.rest['mirror'] as bool?) ?? false,
  zoom: ((r.rest['cut'] as num?) ?? 1).toDouble(),
  longest: longest,
);

String nameOf(Shot s) => 'yfcm-${s.id}${s.isFilm ? p.extension(s.filmPath) : (s.moves ? '.gif' : '.jpg')}';

/// Hands a finished file over. On a phone it goes into the photos, on a computer into a folder.
typedef HandOver = Future<void> Function(File finished, String name);

final handOverProvider = Provider<HandOver>((ref) {
  final folder = ref.watch(placesProvider).pictures;
  if (folder != null) {
    return (file, name) async {
      await folder.create(recursive: true);
      var to = File(p.join(folder.path, name));
      for (var n = 2; to.existsSync(); n++) {
        to = File(p.join(folder.path, '${p.withoutExtension(name)}-$n${p.extension(name)}'));
      }
      await copyWhole(file, to);
    };
  }
  const door = MethodChannel('yfcm/capture');
  return (file, name) async {
    final said = await door.invokeMethod<String>('addToPhotos', {'path': file.path, 'name': name});
    if (said == 'refused') throw YfTrouble(Trouble.photosRefused);
    if (said != 'ok') throw YfTrouble(Trouble.saveFailed, said);
  };
});

/// Hands over a photo with the film of its moment, tied together the way the system knows it.
typedef HandLive = Future<void> Function(File photo, String name, Shot shot);

final handLiveProvider = Provider<HandLive>((ref) {
  final over = ref.watch(handOverProvider);
  return (photo, name, shot) async {
    final film = File(shot.filmPath);
    if (Platform.isIOS) {
      final said = await const MethodChannel('yfcm/film')
          .invokeMethod<String>('addLive', {'photo': photo.path, 'film': film.path, 'mark': shot.rest['mark']});
      if (said == 'ok') return;
      if (said == 'refused') throw YfTrouble(Trouble.photosRefused);
      // Then at least the photo.
      return over(photo, name);
    }
    if (p.extension(film.path) == '.mp4') {
      await Rust.ready();
      final both = File('${photo.path}.both');
      try {
        await play.motionPhoto(photo: photo.path, film: film.path, to: both.path, moment: shot.moment);
        await over(both, '${p.withoutExtension(name)}_MP.jpg');
      } finally {
        if (both.existsSync()) await both.delete();
      }
      return;
    }
    // A computer has no word for it. The two lie side by side and have one name.
    await over(photo, name);
    await over(film, '${p.withoutExtension(name)}${p.extension(film.path)}');
  };
});

/// What the darkroom is busy with, and the last thing that went wrong.
class DarkroomState {
  const DarkroomState({this.waiting = 0, this.trouble});
  final int waiting;
  final Trouble? trouble;
}

/// Develops shots one after the other, in the background: first a small picture of each for the screen, then the full
/// ones. What was not done when the app ended is done after the next start.
class Darkroom extends Notifier<DarkroomState> {
  final _small = <String>[];
  final _full = <String>[];
  var _busy = false;
  final _tried = <String, int>{};

  @override
  DarkroomState build() {
    // What waited to be shown goes to the photos of the system when it is shown.
    ref.listen(waitsProvider, (before, now) => (before ?? const <String>{}).difference(now).forEach(finish));
    return const DarkroomState();
  }

  /// After the start: what an earlier run left undone.
  Future<void> resume() async {
    final shots = ref.read(shotsProvider.notifier);
    await shots.ready;
    // The bin keeps photos for 30 days.
    final old = DateTime.now().subtract(const Duration(days: 30));
    await shots.remove([
      for (final s in ref.read(shotsProvider))
        if (s.gone?.isBefore(old) ?? false) s,
    ]);
    // Nobody makes the film of these any more. What is whole is taken along.
    for (final s in ref.read(shotsProvider).where((s) => s.rest['living'] == true).toList()) {
      final film = ['live.mov', 'live.mp4'].where((n) => File(p.join(s.folder, n)).existsSync()).firstOrNull;
      await shots.change(s.id, (s) => s.copyWith(film: film, rest: {...s.rest}..remove('living')));
    }
    for (final s in ref.read(shotsProvider)) {
      if (s.gone == null && (s.seen == 0 || !s.saved)) develop(s.id);
    }
  }

  void develop(String id) {
    if (!_small.contains(id)) _small.add(id);
    if (!_full.contains(id)) _full.add(id);
    _tell();
    unawaited(_work());
  }

  /// Hands a finished photo to the photos of the system, when that could not be done at once.
  void finish(String id) {
    if (!_full.contains(id)) _full.add(id);
    _tell();
    unawaited(_work());
  }

  /// Nothing is waiting any more. For tests, and before the app is closed.
  Future<void> idle() async {
    while (_busy || _small.isNotEmpty || _full.isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  void _tell([Trouble? t]) {
    if (ref.mounted) state = DarkroomState(waiting: {..._small, ..._full}.length, trouble: t ?? state.trouble);
  }

  void understood() => state = DarkroomState(waiting: state.waiting);

  Future<void> _work() async {
    if (_busy) return;
    _busy = true;
    try {
      while (ref.mounted && (_small.isNotEmpty || _full.isNotEmpty)) {
        final small = _small.isNotEmpty;
        final id = (small ? _small : _full).removeAt(0);
        final shot = ref.read(shotsProvider).where((s) => s.id == id).firstOrNull;
        if (shot == null) continue;
        try {
          if (shot.isFilm) {
            await (small ? _filmView(shot) : _filmFinish(shot));
            continue;
          }
          if (small && shot.isPage && shot.seen == 0) await _glance(shot);
          await readyPage(shot);
          await readyDepth(shot, ref.read(placesProvider));
          await (small ? _view(shot) : _finish(shot));
        } on Object catch (e) {
          // It was thrown away while it was made.
          if (ref.mounted && !ref.read(shotsProvider).any((s) => s.id == id)) continue;
          final t = e is YfTrouble ? e.trouble : (isFull(e) ? Trouble.diskFull : Trouble.saveFailed);
          if (e is! YfTrouble) Log.say('develop', e);
          final tries = _tried[id] = (_tried[id] ?? 0) + 1;
          // Once more, then it waits for the next start. The original is safe.
          if (tries < 2 && t == Trouble.saveFailed) {
            _small.add(id);
            _full.add(id);
          } else {
            _tell(t);
          }
        }
        _tell();
      }
    } finally {
      _busy = false;
    }
  }

  /// The finished photo in full size, for sharing or a close look. It stays in the cache until the system needs the room.
  Future<File> finished(Shot shot) async {
    if (shot.asFilmed && shot.slow != null) return _slowed(shot);
    if (shot.isFilm) return ref.read(filmRoomProvider).finished(shot);
    if (shot.plays) return ref.read(filmRoomProvider).page(shot);
    final out = File(
      p.join(ref.read(placesProvider).cache.path, 'ready', '${shot.seen}-${shot.rest['cooked'] ?? 0}', nameOf(shot)),
    );
    if (out.existsSync()) return out;
    await out.parent.create(recursive: true);
    await Rust.ready();
    await readyPage(shot);
    await readyDepth(shot, ref.read(placesProvider));
    final part = '${out.path}.part';
    if (shot.moves) {
      await makeMoving(shot, part, longest: movingFull);
    } else {
      await rust.develop(
        d: developOf(shot, await shot.recipe()),
        to: part,
        quality: ref.read(settingsProvider).pick(quality).toInt(),
      );
    }
    return File(part).rename(out.path);
  }

  /// A film as it was filmed, with the slow part that was chosen afterwards.
  Future<File> _slowed(Shot shot) async {
    final whole = File(shot.filmPath);
    final slow = shot.slow!;
    final how = [slow.from, slow.to, slow.times].map((v) => (v * 1000).round()).join('-');
    final out = File(p.join(ref.read(placesProvider).cache.path, 'ready', how, nameOf(shot)));
    if (out.existsSync()) return out;
    await out.parent.create(recursive: true);
    await Rust.ready();
    await play.filmSlowed(
      from: whole.path,
      to: out.path,
      plan: filmPlan(
        wide: 0,
        high: 0,
        fps: ((shot.rest['fps'] as num?) ?? 30).toDouble(),
        taken: shot.taken,
        camera: shot.camera,
      ),
      ramp: play.FilmRamp(from: slow.from, to: slow.to, times: slow.times),
    );
    return out;
  }

  /// A film that nothing stands for yet gets its picture.
  Future<void> _filmView(Shot shot) async {
    if (shot.seen == 0) await ref.read(filmRoomProvider).view(shot.id);
  }

  /// A film goes to the photos of the system as it was filmed. Making a cut one takes long, so that is up to the person.
  Future<void> _filmFinish(Shot shot) async {
    if (shot.saved || shot.isCut || !ref.read(settingsProvider).pick(saveFinished)) return;
    if (ref.read(waitsProvider).contains(shot.id)) return;
    final f = await finished(shot);
    await ref.read(handOverProvider)(f, 'yfcm-${shot.id}${p.extension(f.path)}');
    if (ref.mounted) await ref.read(shotsProvider.notifier).change(shot.id, (s) => s.copyWith(saved: true));
  }

  /// A new page is seen at once, and sharp a moment later.
  Future<void> _glance(Shot shot) async {
    await sketchPage(shot, '${shot.viewPath}.part');
    await File('${shot.viewPath}.part').rename(shot.viewPath);
    if (shot.moves) return;
    if (ref.mounted) await ref.read(shotsProvider.notifier).change(shot.id, (s) => s.copyWith(seen: s.seen + 1));
  }

  Future<void> _view(Shot shot) async {
    final part = '${shot.viewPath}.part';
    await Rust.ready();
    final r = await shot.recipe();
    final made = await rust.develop(d: developOf(shot, r, longest: 1600), to: part, quality: 88);
    // The one that moves is there before the still one is shown, so nobody waits for it.
    if (shot.moves) await makeMoving(shot, shot.movingPath, longest: movingSmall);
    await File(part).rename(shot.viewPath);
    if (!ref.mounted) return;
    await ref
        .read(shotsProvider.notifier)
        .change(shot.id, (s) => s.copyWith(seen: s.seen + 1, ratio: made.wide / made.high));
  }

  Future<void> _finish(Shot shot) async {
    if (shot.plays) return _filmFinish(shot);
    if (shot.saved || !ref.read(settingsProvider).pick(saveFinished)) return;
    // The finished picture lies beside the original. Only the photos of the system would show it too early.
    if (ref.read(waitsProvider).contains(shot.id)) return;
    // The film of its moment is still being made.
    if (shot.rest['living'] == true) return;
    await Rust.ready();
    final name = nameOf(shot);
    final out = File(p.join(ref.read(placesProvider).cache.path, 'out', name));
    await out.parent.create(recursive: true);
    try {
      final r = await shot.recipe();
      final cooked = shot.rest['cooked'];
      final made = shot.moves
          ? await makeMoving(shot, out.path, longest: movingFull)
          : await rust.develop(
              d: developOf(shot, r),
              to: out.path,
              quality: ref.read(settingsProvider).pick(quality).toInt(),
            );
      // The place was written down after the photo. It goes into the copy only while places are on.
      final spot = ref.mounted ? ref.read(shotsProvider.notifier).now(shot.id)?.spot : null;
      if (spot != null && !shot.moves && ref.read(settingsProvider).pick(placeSetting)) {
        await photoSay(from: out.path, to: out.path, data: true, place: Float64List.fromList(spot.write()));
      }
      final live = shot.lives && !shot.moves && File(shot.filmPath).existsSync();
      await (live ? ref.read(handLiveProvider)(out, name, shot) : ref.read(handOverProvider)(out, name));
      // It was changed while this was made: the next one in the line makes it again.
      if (ref.mounted) {
        await ref
            .read(shotsProvider.notifier)
            .change(
              shot.id,
              (s) => s.rest['cooked'] == cooked
                  ? s.copyWith(saved: true, rest: {...s.rest, 'wide': made.wide, 'high': made.high})
                  : s,
            );
      }
    } finally {
      if (out.existsSync()) await out.delete();
    }
  }
}

final darkroomProvider = NotifierProvider<Darkroom, DarkroomState>(Darkroom.new);
