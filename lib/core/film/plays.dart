import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bridge/api/live.dart' show LiveShape;
import '../bridge/api/play.dart' as rust;
import '../errors.dart';
import '../live.dart';
import '../log.dart';
import '../recipe.dart';
import '../rust.dart';
import '../shots.dart';

/// The seconds of a film that are shown `times` slower.
typedef Slow = ({double from, double to, double times});

rust.FilmRamp? _ramp(Slow? s) => s == null ? null : rust.FilmRamp(from: s.from, to: s.to, times: s.times);

/// Where a film stands. `seconds` is how long it takes to look at all of it.
typedef Playing = ({bool on, double at, double seconds});

/// One film that is open. Each system has its own, and films of our own kind are played by the engine.
abstract class FilmPlayer {
  /// The picture. It fills its box, so give it the shape of the film.
  Widget get view;
  Future<Playing> now();
  Future<void> play({required bool on});
  Future<void> seek(double to);
  Future<void> loud({required bool on});

  /// Another part of it is slow from now on.
  Future<void> slow(Slow? part);
  Future<void> close();
}

/// Plays films that yfcm packed by itself, on systems without a player.
class EnginePlayer implements FilmPlayer {
  EnginePlayer._(this._live);
  final LivePicture _live;

  static Future<FilmPlayer> open(String path, Slow? slow) async {
    await Rust.ready();
    final facts = await rust.filmFacts(path: path);
    if (facts.codec != 'jpeg') throw YfTrouble(Trouble.filmUnknown, facts.codec);
    final shape = LiveShape(wide: 16, high: 16, quarters: 0, mirror: false, zoom: 1, seed: 0, fps: 0, film: false);
    // Only its place on the screen is used. The pictures come out of the file as they are.
    final live = await LivePicture.open(shape, Recipe.read('{"version":1,"camera":"plain","p":{},"seed":1}'));
    try {
      await rust.playOpen(live: live.id, path: path, ramp: _ramp(slow));
      await _speaker(on: true);
    } on Object {
      await live.close();
      rethrow;
    }
    return EnginePlayer._(live);
  }

  static Future<void> _speaker({required bool on}) async {
    try {
      await const MethodChannel('yfcm/film').invokeMethod<void>('speaker', on);
    } on MissingPluginException {
      // Then it plays without sound.
    } on PlatformException catch (e) {
      Log.say('speaker', e);
    }
  }

  @override
  Widget get view => LiveView(_live);
  @override
  Future<Playing> now() async {
    final n = rust.playNow(live: _live.id);
    return (on: n?.on_ ?? false, at: n?.at ?? 0, seconds: n?.seconds ?? 0);
  }

  @override
  Future<void> play({required bool on}) async => rust.playGo(live: _live.id, on_: on);
  @override
  Future<void> seek(double to) async => rust.playSeek(live: _live.id, to: to);
  @override
  Future<void> loud({required bool on}) async => rust.playLoud(live: _live.id, on_: on);
  @override
  Future<void> slow(Slow? part) async => rust.playRamp(live: _live.id, ramp: _ramp(part));
  @override
  Future<void> close() async {
    rust.playClose(live: _live.id);
    await _speaker(on: false);
    await _live.close();
  }
}

/// The player of the system: AVPlayer, MediaPlayer or Media Foundation, behind `yfcm/player`.
class SystemPlayer implements FilmPlayer {
  SystemPlayer._(this._id);
  static const _door = MethodChannel('yfcm/player');

  /// The number of its texture, which names the player too.
  final int _id;

  static Future<FilmPlayer> open(String path, Slow? slow) async {
    try {
      final id = await _door.invokeMethod<int>('open', {'path': path});
      final me = SystemPlayer._(id!);
      if (slow != null) await me.slow(slow);
      return me;
    } on PlatformException catch (e) {
      throw YfTrouble(Trouble.filmUnknown, e);
    }
  }

  Future<T?> _ask<T>(String what, [Map<String, Object?> with_ = const {}]) async {
    try {
      return await _door.invokeMethod<T>(what, {'id': _id, ...with_});
    } on PlatformException catch (e) {
      Log.say(what, e);
      return null;
    }
  }

  @override
  Widget get view => Texture(textureId: _id, filterQuality: FilterQuality.medium);
  @override
  Future<Playing> now() async {
    final m = await _ask<Map<Object?, Object?>>('now');
    double n(String k) => (m?[k] as num?)?.toDouble() ?? 0;
    return (on: m?['on'] == true, at: n('at'), seconds: n('seconds'));
  }

  @override
  Future<void> play({required bool on}) => _ask<void>('play', {'on': on});
  @override
  Future<void> seek(double to) => _ask<void>('seek', {'to': to});
  @override
  Future<void> loud({required bool on}) => _ask<void>('loud', {'on': on});
  @override
  Future<void> slow(Slow? part) => _ask<void>('slow', {
    if (part != null) ...{'from': part.from, 'until': part.to, 'times': part.times},
  });
  @override
  Future<void> close() => _ask<void>('close');
}

/// Writes the picture of a film at one of its seconds as a JPEG.
typedef StillOf = Future<void> Function(String film, double at, String to);

final stillOfProvider = Provider<StillOf>(
  (_) => (film, at, to) async {
    await Rust.ready();
    final facts = await rust.filmFacts(path: film);
    if (facts.codec == 'jpeg') return rust.filmStill(path: film, seconds: at, to: to);
    await const MethodChannel('yfcm/player').invokeMethod<void>('still', {'path': film, 'at': at, 'to': to});
  },
);

typedef OpenFilm = Future<FilmPlayer> Function(String path, Slow? slow);

/// Opens a film with what this system has. Tests put one here that only listens.
final openFilmProvider = Provider<OpenFilm>((_) => _open);

Future<FilmPlayer> _open(String path, Slow? slow) async {
  if (Platform.isLinux) return EnginePlayer.open(path, slow);
  try {
    return await SystemPlayer.open(path, slow);
  } on Object {
    // Single pictures are not known to every system, but to us.
    if (Platform.isWindows) return EnginePlayer.open(path, slow);
    rethrow;
  }
}

/// A film in the roll, and what somebody does with it.
extension FilmShot on Shot {
  /// It is shown by the file that was filmed. One that was cut, got another look or came from elsewhere with a look is
  /// made anew while it plays.
  bool get asFilmed =>
      isFilm && rest['cut'] == null && rest['cooked'] == null && (rest['looked'] is String || camera == 'none');

  /// The film as it is looked at: with its look when there are two.
  String get filmPath {
    if (!isFilm && film != null) return '$folder/$film';
    final looked = rest['looked'] as String?;
    return looked == null ? originalPath : (File(looked).isAbsolute ? looked : '$folder/$looked');
  }

  /// The moment around a photo, while its look is still the one that was on it.
  bool get lives => !isFilm && film != null && (rest['liveOf'] ?? camera) == camera;

  /// The second of its film that the photo shows.
  double get moment => (rest['moment'] as num?)?.toDouble() ?? 0;

  double get filmSeconds => (rest['seconds'] as num?)?.toDouble() ?? 0;

  Slow? get slow => switch (rest['slow']) {
    {'from': final num a, 'to': final num b, 'times': final num t} when t > 1 => (
      from: a.toDouble(),
      to: b.toDouble(),
      times: t.toDouble(),
    ),
    _ => null,
  };
}

@immutable
class PlayNow {
  const PlayNow({
    this.player,
    this.now = (on: false, at: 0, seconds: 0),
    this.quiet = false,
    this.trouble,
    this.busy = false,
  });
  final FilmPlayer? player;
  final Playing now;
  final bool quiet;
  final Trouble? trouble;

  /// It is being opened.
  final bool busy;

  PlayNow copyWith({FilmPlayer? player, Playing? now, bool? quiet, Trouble? Function()? trouble, bool? busy}) =>
      PlayNow(
        player: player ?? this.player,
        now: now ?? this.now,
        quiet: quiet ?? this.quiet,
        trouble: trouble == null ? this.trouble : trouble(),
        busy: busy ?? this.busy,
      );
}

/// Plays one film of the roll. It opens the file at the first press, and lets go of it when nobody looks any more.
class FilmPlay extends Notifier<PlayNow> {
  FilmPlay(this.id);
  final String id;
  Timer? _look;
  bool _gone = false;

  @override
  PlayNow build() {
    FilmPlayer? mine;
    listenSelf((_, now) => mine = now.player);
    ref.onDispose(() {
      _gone = true;
      _look?.cancel();
      unawaited(mine?.close());
    });
    return const PlayNow();
  }

  Shot? get _shot => ref.read(shotsProvider).where((s) => s.id == id).firstOrNull;

  Future<FilmPlayer?> _ready() async {
    if (state.player != null || state.busy) return state.player;
    final shot = _shot;
    if (shot == null) return null;
    state = state.copyWith(busy: true, trouble: () => null);
    try {
      final player = await ref.read(openFilmProvider)(shot.filmPath, shot.slow);
      if (_gone) {
        await player.close();
        return null;
      }
      final now = await player.now();
      if (_gone) return null;
      state = state.copyWith(player: player, now: now, busy: false);
      return player;
    } on Object catch (e) {
      if (e is! YfTrouble) Log.say('play', e);
      if (!_gone) {
        final there = File(shot.filmPath).existsSync();
        state = state.copyWith(
          busy: false,
          trouble: () => !there ? Trouble.filmAway : (e is YfTrouble ? e.trouble : Trouble.filmUnknown),
        );
      }
      return null;
    }
  }

  Future<void> toggle() async {
    final on = !state.now.on;
    final player = await _ready();
    if (player == null || _gone) return;
    await player.play(on: on);
    _set(on: on);
    _look?.cancel();
    if (on) _look = Timer.periodic(const Duration(milliseconds: 50), (_) => unawaited(_ask()));
  }

  void _set({bool? on, double? at}) {
    if (_gone) return;
    final n = state.now;
    state = state.copyWith(now: (on: on ?? n.on, at: at ?? n.at, seconds: n.seconds));
  }

  bool _asking = false;
  Future<void> _ask() async {
    final player = state.player;
    if (player == null || _asking) return;
    _asking = true;
    try {
      final now = await player.now();
      if (_gone) return;
      state = state.copyWith(now: now);
      if (!now.on) _look?.cancel();
    } finally {
      _asking = false;
    }
  }

  /// `part` goes from 0 at the start to 1 at the end.
  Future<void> seek(double part) async {
    final player = await _ready();
    if (player == null || _gone) return;
    final to = state.now.seconds * part.clamp(0, 1);
    _set(at: to);
    await player.seek(to);
  }

  Future<void> quiet({required bool on}) async {
    state = state.copyWith(quiet: on);
    await state.player?.loud(on: !on);
  }

  /// Shows a part slowly, and keeps that with the shot when the finger is up.
  Future<void> slow(Slow? part, {required bool keep}) async {
    final player = await _ready();
    await player?.slow(part);
    if (_gone) return;
    await _ask();
    if (!keep) return;
    await ref
        .read(shotsProvider.notifier)
        .change(
          id,
          (s) => s.copyWith(
            rest: {
              for (final e in s.rest.entries)
                if (e.key != 'slow') e.key: e.value,
              if (part != null) 'slow': {'from': part.from, 'to': part.to, 'times': part.times},
            },
          ),
        );
  }

  Future<void> stop() async {
    if (state.now.on) await toggle();
  }

  /// From the start to the end, once.
  Future<void> once() async {
    if (state.now.on) return;
    if (state.player != null) await seek(0);
    await toggle();
  }

  /// Goes to a second and stays there.
  Future<void> showAt(double seconds) async {
    final player = await _ready();
    if (player == null || _gone) return;
    if (state.now.on) await player.play(on: false);
    _set(on: false, at: seconds);
    await player.seek(seconds);
  }
}

final filmPlayProvider = NotifierProvider.autoDispose.family<FilmPlay, PlayNow, String>(FilmPlay.new);
