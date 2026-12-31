import 'dart:io';

import 'package:file_selector/file_selector.dart' show getDirectoryPath;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../errors.dart';
import '../log.dart';
import 'capture.dart';
import 'fake.dart';
import 'fake_hands.dart';

/// What a lens can do while it films. What is not here is not offered.
@immutable
class FilmCan {
  const FilmCan({
    this.fastest = const {480: 30, 720: 30, 1080: 30},
    this.steady = const {'off'},
    this.log = false,
    this.cinema = false,
    this.pulls = false,
    this.disk = false,
    this.listens = false,
    this.deep = const {},
  });

  factory FilmCan.read(Map<Object?, Object?> m) {
    Map<int, int> numbers(Object? of) => {
      for (final e in (of as Map<Object?, Object?>? ?? const {}).entries)
        int.parse('${e.key}'): (e.value! as num).round(),
    };
    return FilmCan(
      fastest: numbers(m['fastest']),
      steady: {'off', ...?(m['steady'] as List<Object?>?)?.cast<String>()},
      log: m['log'] == true,
      cinema: m['cinema'] == true,
      pulls: m['pulls'] == true,
      disk: m['disk'] == true,
      listens: m['listens'] == true,
      deep: {...?(m['deep'] as List<Object?>?)?.cast<String>()},
    );
  }

  /// The most pictures in a second for each size, with the look on them.
  final Map<int, int> fastest;

  final Set<String> steady;
  final bool log;
  final bool cinema;

  /// Its focus can be put to a place.
  final bool pulls;

  /// Films can go to a disk that is connected.
  final bool disk;
  final bool listens;

  /// The ways to pack a film with more than 8 bits that the system can write by itself, by the names of [FilmKind].
  final Set<String> deep;

  int get largest => fastest.isEmpty ? 1080 : fastest.keys.reduce((a, b) => a > b ? a : b);
}

/// How the feed should run for a film.
@immutable
class FeedWish {
  const FeedWish({required this.short, required this.fps, this.steady = 'off', this.log = false, this.cinema = false});
  final int short;
  final double fps;
  final String steady;
  final bool log;
  final bool cinema;

  Map<String, Object?> write() => {'short': short, 'fps': fps, 'steady': steady, 'log': log, 'cinema': cinema};

  @override
  bool operator ==(Object other) => other is FeedWish && mapEquals(other.write(), write());
  @override
  int get hashCode => Object.hash(short, fps, steady, log, cinema);
}

/// A microphone.
typedef Ear = ({String id, String name});

/// Whether the microphone may be used. `later` was not asked yet.
enum Heard { yes, refused, later, none }

/// What a camera does for films beside its feed: speed, steadiness, sound, focus that is pulled. One for each system.
abstract interface class FilmHands {
  Future<FilmCan> can(Lens lens);

  /// Sets the feed up for a film. Null is the feed of photos again.
  Future<void> ready(FeedWish? wish);

  /// Lets the camera of the other side run too, into another live picture. Null ends it.
  Future<void> both(int? live);

  Future<List<Ear>> ears();

  /// Opens the microphone. Its sound goes to the engine. Without `ask` nobody is asked for a permission.
  Future<Heard> hear(String ear, {required bool ask, required bool listen});
  Future<void> deaf();

  /// Where the focus stands, from 0 for near to 1 for far, or null.
  Future<double?> focus();
  Future<void> focusTo(double at);

  /// 0 to 100, or null where there is none.
  Future<int?> battery();

  /// Bytes that are free where a folder lies, or null.
  Future<double?> room(String folder);

  /// A short tone for a clapper.
  Future<void> beep();

  /// Lets the person choose a folder, on a disk that is connected for example.
  Future<String?> chooseDisk();

  /// Whether speech is understood on this device, without a network. Nobody is asked for a permission.
  Future<bool> understands();

  /// What is said while somebody listens: the newest sentence, again and again as it grows.
  Stream<String> words();

  /// How open the eyes in each photo are, from 0 to 1, and -1 where there is no face. Null where the system cannot tell.
  Future<List<double>?> eyes(List<String> paths);

  /// The system writes the feed straight into a file beside the one with the look, with all the depth of its colours: log,
  /// ten bits, ProRes. Only where [FilmCan.deep] is.
  Future<void> direct(
    String path, {
    required int short,
    required double fps,
    required String kind,
    required bool sound,
  });
  Future<void> directPause({required bool on});

  /// The length of the film in seconds.
  Future<double> directEnd();
}

class NativeHands implements FilmHands {
  const NativeHands();
  static const _door = MethodChannel('yfcm/film');

  Future<T?> _ask<T>(String what, [Object? with_]) async {
    try {
      return await _door.invokeMethod<T>(what, with_);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      Log.say(what, e);
      return null;
    }
  }

  @override
  Future<FilmCan> can(Lens lens) async {
    final m = await _ask<Map<Object?, Object?>>('can', {'side': lens.side.name, 'lens': lens.id});
    return m == null ? const FilmCan() : FilmCan.read(m);
  }

  @override
  Future<void> ready(FeedWish? wish) => _ask<void>('ready', wish?.write());

  @override
  Future<void> both(int? live) async {
    try {
      await _door.invokeMethod<void>('both', live);
    } on PlatformException catch (e) {
      throw YfTrouble(Trouble.cameraFailed, e);
    }
  }

  @override
  Future<List<Ear>> ears() async => [
    for (final e in await _ask<List<Object?>>('ears') ?? const <Object?>[])
      if (e case final Map<Object?, Object?> m) (id: '${m['id']}', name: '${m['name']}'),
  ];

  @override
  Future<Heard> hear(String ear, {required bool ask, required bool listen}) async {
    final said = await _ask<String>('hear', {'ear': ear, 'ask': ask, 'listen': listen});
    return Heard.values.asNameMap()[said] ?? Heard.none;
  }

  @override
  Future<void> deaf() => _ask<void>('deaf');
  @override
  Future<double?> focus() => _ask<double>('focus');
  @override
  Future<void> focusTo(double at) => _ask<void>('focusTo', at);
  @override
  Future<int?> battery() => _ask<int>('battery');
  @override
  Future<double?> room(String folder) async => (await _ask<num>('room', folder))?.toDouble();
  @override
  Future<void> beep() => _ask<void>('beep');
  @override
  Future<String?> chooseDisk() =>
      // Phones and Macs hand out a right with the folder, so their own code asks.
      Platform.isLinux || Platform.isWindows ? getDirectoryPath(confirmButtonText: 'Films go here') : _ask('disk');

  @override
  Future<bool> understands() async => await _ask<bool>('understands') ?? false;
  @override
  Stream<String> words() => const EventChannel('yfcm/words').receiveBroadcastStream().cast<String>();

  @override
  Future<List<double>?> eyes(List<String> paths) async {
    final said = await _ask<List<Object?>>('eyes', paths);
    return said == null || said.length != paths.length ? null : [for (final v in said) (v! as num).toDouble()];
  }

  @override
  Future<void> direct(
    String path, {
    required int short,
    required double fps,
    required String kind,
    required bool sound,
  }) async {
    try {
      await _door.invokeMethod<void>('direct', {
        'path': path,
        'short': short,
        'fps': fps,
        'kind': kind,
        'sound': sound,
      });
    } on PlatformException catch (e) {
      throw YfTrouble(e.code == 'full' ? Trouble.diskFull : Trouble.filmFailed, e);
    }
  }

  @override
  Future<void> directPause({required bool on}) => _ask<void>('directPause', on);

  @override
  Future<double> directEnd() async {
    try {
      return (await _door.invokeMethod<num>('directEnd') ?? 0).toDouble();
    } on PlatformException catch (e) {
      throw YfTrouble(e.code == 'full' ? Trouble.diskFull : Trouble.filmFailed, e);
    }
  }
}

final handsProvider = Provider<FilmHands>((ref) {
  if (!FakeCapture.wanted) return const NativeHands();
  // The camera for tests plays with the fake microphone. The rest of a computer is real.
  return FakeHands(disk: Platform.isLinux ? const NativeHands() : null);
});
