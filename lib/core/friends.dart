import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'log.dart';
import 'place.dart';

/// Other apps of the yf series that can do something with a shot.
enum Friend {
  /// Plays films.
  yfvp,

  /// Shows places.
  yfgo,

  /// Keeps notes.
  yfme,
}

/// Finds the other yf apps on this device and hands them things. yfcm needs none of them.
class Friends {
  const Friends({this.applications});
  static const _door = MethodChannel('yfcm/friends');

  /// Where Linux keeps what is installed. For a test.
  final List<String>? applications;

  /// Those that are here. An iPhone tells only of yfgo; films and notes go through its own sheet there.
  Future<Set<Friend>> there() async {
    if (Platform.isLinux) {
      return {
        for (final f in Friend.values)
          if (_entry(f) != null) f,
      };
    }
    try {
      final said = await _door.invokeListMethod<String>('there') ?? const [];
      return {for (final s in said) ?Friend.values.asNameMap()[s]};
    } on Object catch (e) {
      Log.say('friends', e);
      return const {};
    }
  }

  /// A file for yfvp and yfme, a place for yfgo. False when the app did not take it.
  Future<bool> give(Friend to, {String? path, Spot? at}) async {
    try {
      if (!Platform.isLinux) {
        return await _door.invokeMethod<bool>('give', {
              'to': to.name,
              'path': ?path,
              'north': ?at?.north,
              'east': ?at?.east,
            }) ??
            false;
      }
      final entry = _entry(to), what = at == null ? path : geo(at);
      if (entry == null || what == null) return false;
      try {
        await Process.start('gtk-launch', [p.basenameWithoutExtension(entry), what], mode: ProcessStartMode.detached);
      } on ProcessException {
        // Not every desktop has the one, and GIO comes with the library that yfcm needs itself.
        await Process.start('gio', ['launch', entry, what], mode: ProcessStartMode.detached);
      }
      return true;
    } on Object catch (e) {
      Log.say('friends', e);
      return false;
    }
  }

  static String geo(Spot at) => 'geo:${at.north.toStringAsFixed(6)},${at.east.toStringAsFixed(6)}';

  String? _entry(Friend f) {
    final env = Platform.environment;
    final dirs =
        applications ??
        [
          for (final d in [
            env['XDG_DATA_HOME'] ?? p.join(env['HOME'] ?? '/', '.local', 'share'),
            ...(env['XDG_DATA_DIRS'] ?? '/usr/local/share:/usr/share').split(':'),
          ])
            if (d.isNotEmpty) p.join(d, 'applications'),
        ];
    for (final d in dirs) {
      final file = File(p.join(d, 'io.github.qap1.${f.name}.desktop'));
      if (file.existsSync()) return file.path;
    }
    return null;
  }
}

final friendsProvider = Provider<Friends>((ref) => const Friends());

/// Which of them are here. Asked again when a person comes back to yfcm.
final friendsThereProvider = FutureProvider<Set<Friend>>((ref) => ref.watch(friendsProvider).there());
