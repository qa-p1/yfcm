import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/vault.dart' as rust;
import 'darkroom.dart';
import 'errors.dart';
import 'files/places.dart';
import 'files/whole.dart';
import 'log.dart';
import 'rust.dart';
import 'seen.dart';
import 'settings.dart';
import 'shots.dart';

// The private album. Its photos are packed by Rust, `rust/bridge/src/vault.rs`, and the key never reaches Dart. Nothing of
// them stands in the index, in the cache, in the log or in the photos of the system. A backup holds them packed.

/// What a photo in the private album is. The folder has names that say nothing.
@immutable
class PrivateShot {
  const PrivateShot(this.folder, this.shot, this.files);
  final String folder;

  /// As it was in the roll. Its paths lead nowhere.
  final Shot shot;

  /// Names of its files with the names of the packed ones.
  final Map<String, String> files;

  String? packed(String name) => files[name] == null ? null : p.join(folder, files[name]);
}

/// How the device itself knows the person.
enum DeviceKey { face, finger, either }

/// The key store of the system, and the curtain before other eyes.
class PrivateDoor {
  const PrivateDoor();
  static const _door = MethodChannel('yfcm/private');

  Future<T?> _ask<T>(String what, [Object? with_]) async {
    if (Platform.isLinux) return null;
    try {
      return await _door.invokeMethod<T>(what, with_);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      Log.say('private', e.code);
      return null;
    }
  }

  /// Null when this device has no face or finger to ask for.
  Future<DeviceKey?> can() async => DeviceKey.values.asNameMap()[await _ask<String>('can')];

  /// Keeps the secret behind a face or a finger.
  Future<bool> keep(Uint8List secret) async => await _ask<bool>('keep', {'secret': secret}) ?? false;

  /// Asks for the face or the finger. Null when it was not the person, or they said no.
  Future<Uint8List?> give() => _ask<Uint8List>('give', {'why': 'Open your private album'});
  Future<void> drop() => _ask<void>('drop');

  /// While this is on, other apps, screenshots and the list of open apps see nothing, as far as the system allows.
  Future<void> curtain(bool on) => _ask<void>('curtain', {'on': on});

  /// Takes finished copies out of the photos of the system, by their names and the time they were taken. The system may ask.
  Future<int> forget(List<Shot> shots) async =>
      await _ask<int>('forget', {
        'names': [for (final s in shots) nameOf(s)],
        'times': [for (final s in shots) s.taken.millisecondsSinceEpoch],
      }) ??
      0;
}

final privateDoorProvider = Provider<PrivateDoor>((ref) => const PrivateDoor());

/// How it went with a code.
enum Opened { open, wrong, later, damaged }

@immutable
class PrivateState {
  const PrivateState({this.made = false, this.open = false, this.shots = const [], this.left = 0, this.lost = 0});

  /// There is one on this device.
  final bool made;
  final bool open;

  /// The newest first. Empty while it is locked.
  final List<PrivateShot> shots;

  /// Photos that are still packed or taken out.
  final int left;

  /// Folders that cannot be read. They harm nothing else and are left alone.
  final int lost;
}

/// Wrong tries, and until when no other one is taken.
const _triesSetting = Setting<Map<String, Object?>>('privateTries', {});

class PrivateAlbum extends Notifier<PrivateState> {
  static const leastCode = 4;

  Directory get _home => Directory(p.join(ref.read(placesProvider).data.path, 'private'));
  String get _book => p.join(_home.path, 'book.json');
  Directory get _open => Directory(p.join(ref.read(placesProvider).cache.path, 'private'));

  /// It was open since the start, so there is a key to forget.
  bool _was = false;

  /// Small pictures that were looked at last. They are only in memory.
  final _views = <String, Uint8List>{};

  @override
  PrivateState build() {
    ref.onDispose(_views.clear);
    // What was opened for another app and is left from an earlier run.
    if (_open.existsSync()) unawaited(_open.delete(recursive: true).then((_) {}, onError: (Object _) {}));
    return PrivateState(made: File(_book).existsSync());
  }

  /// Whether a face or a finger opens it as well.
  bool get byDevice => state.made && rust.vaultHasDevice(book: _book);

  Future<void> make(String code) async {
    await Rust.loaded();
    try {
      await rust.vaultMake(book: _book, code: code);
    } on Object catch (e) {
      throw YfTrouble(Trouble.saveFailed, e);
    }
    _was = true;
    state = const PrivateState(made: true, open: true);
  }

  // ---- opening and closing

  /// How long no code is taken after too many wrong ones.
  Duration get wait {
    final until = (ref.read(settingsProvider).pick(_triesSetting)['until'] as num?)?.toInt() ?? 0;
    final left = DateTime.fromMillisecondsSinceEpoch(until).difference(DateTime.now());
    // A clock that was set back must not lock somebody out for years.
    return left.isNegative ? Duration.zero : (left > const Duration(hours: 1) ? const Duration(hours: 1) : left);
  }

  Future<void> _tried({required bool right}) async {
    final settings = ref.read(settingsProvider.notifier);
    if (right) return settings.set(_triesSetting, const {});
    final n = ((settings.get(_triesSetting)['wrong'] as num?) ?? 0).toInt() + 1;
    const waits = [30, 60, 300, 900, 3600];
    final s = n < 5 ? 0 : waits[min(n - 5, waits.length - 1)];
    settings.set(_triesSetting, {
      'wrong': n,
      if (s > 0) 'until': DateTime.now().add(Duration(seconds: s)).millisecondsSinceEpoch,
    });
    // Closing the app is no way round it.
    await settings.save();
  }

  Future<Opened> open(String code) async {
    if (wait > Duration.zero) return Opened.later;
    try {
      await Rust.loaded();
      final right = await rust.vaultOpen(book: _book, code: code);
      await _tried(right: right);
      if (!right) return Opened.wrong;
    } on Object catch (e) {
      Log.say('private', e);
      return Opened.damaged;
    }
    await _show();
    return Opened.open;
  }

  /// With the face or the finger. False when it did not work, and then the code still does.
  Future<bool> openByDevice() async {
    if (!byDevice) return false;
    final secret = await ref.read(privateDoorProvider).give();
    if (secret == null) return false;
    try {
      await Rust.loaded();
      if (!await rust.vaultOpenDevice(book: _book, secret: secret)) return false;
    } on Object catch (e) {
      Log.say('private', e);
      return false;
    } finally {
      secret.fillRange(0, secret.length, 0);
    }
    await _tried(right: true);
    await _show();
    return true;
  }

  void lock() {
    // The app itself is going away.
    if (!ref.mounted) return _was ? rust.vaultLock() : null;
    if (!state.open) return;
    rust.vaultLock();
    _views.clear();
    // What Flutter still holds of the pictures.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    state = PrivateState(made: state.made);
  }

  Future<bool> setDevice(bool on) async {
    final door = ref.read(privateDoorProvider);
    try {
      if (on) {
        final secret = await rust.vaultDevice(book: _book);
        final kept = await door.keep(secret);
        secret.fillRange(0, secret.length, 0);
        if (kept) return true;
      }
      await rust.vaultDeviceOff(book: _book);
      await door.drop();
    } on Object catch (e) {
      Log.say('private', e);
    }
    return false;
  }

  Future<void> changeCode(String code) async {
    try {
      await rust.vaultCode(book: _book, code: code);
    } on Object catch (e) {
      throw YfTrouble(Trouble.saveFailed, e);
    }
  }

  /// Reads what is inside.
  Future<void> _show() async {
    _was = true;
    final out = <PrivateShot>[];
    var lost = 0;
    if (_home.existsSync()) {
      await for (final f in _home.list()) {
        if (f is! Directory) continue;
        if (f.path.endsWith('.new')) {
          // Packing was broken off. The photo is still in the roll.
          await f.delete(recursive: true).then((_) {}, onError: (Object _) {});
          continue;
        }
        try {
          out.add(await _read(f.path));
        } on Object {
          lost++;
        }
      }
    }
    out.sort((a, b) => b.shot.taken.compareTo(a.shot.taken));
    // The app ended after packing and before the photo left the roll. It is packed and compared, so now it leaves.
    final roll = ref.read(shotsProvider.notifier);
    final late = [for (final s in out) ?roll.now(s.shot.id)];
    await _leave(late);
    await _forget([
      for (final s in late)
        if (s.saved) s,
    ]);
    if (ref.mounted) state = PrivateState(made: true, open: rust.vaultIsOpen(), shots: out, lost: lost);
  }

  Future<PrivateShot> _read(String folder) async {
    final j = jsonDecode(utf8.decode(await rust.vaultBytes(from: p.join(folder, '0')))) as Map<String, Object?>;
    final shot = Shot.read('/${j['id']}', (j['shot']! as Map).cast<String, Object?>());
    return PrivateShot(folder, shot, (j['files']! as Map).cast<String, String>());
  }

  // ---- in and out

  static final _dice = Random.secure();
  static String _name() => [for (var i = 0; i < 16; i++) _dice.nextInt(16).toRadixString(16)].join();

  /// Takes photos out of the roll and packs them. Each is packed, read again and compared before its folder is deleted.
  Future<int> moveIn(List<Shot> shots) async {
    var done = 0;
    final copies = <Shot>[];
    for (final (i, s) in shots.indexed) {
      if (!state.open) break;
      _left(shots.length - i);
      final folder = Directory(p.join(_home.path, _name())), fresh = Directory('${folder.path}.new');
      try {
        await fresh.create(recursive: true);
        final files = <String, String>{};
        await for (final f in Directory(s.folder).list()) {
          final name = p.basename(f.path);
          if (f is! File || name.endsWith('.part')) continue;
          files[name] = '${files.length + 1}';
          await rust.vaultPut(from: f.path, to: p.join(fresh.path, files[name]));
        }
        final about = jsonEncode({'id': s.id, 'shot': s.write(), 'files': files});
        await rust.vaultPutBytes(bytes: utf8.encode(about), to: p.join(fresh.path, '0'));
        await fresh.rename(folder.path);
        final inside = await _read(folder.path);
        await _leave([s]);
        if (s.saved) copies.add(s);
        done++;
        _set([inside, ...state.shots]);
      } on Object catch (e) {
        _left(0);
        await _forget(copies);
        await fresh.delete(recursive: true).then((_) {}, onError: (Object _) {});
        throw YfTrouble('$e' == 'full' || isFull(e) ? Trouble.diskFull : Trouble.saveFailed, 'private: $e');
      }
    }
    _left(0);
    await _forget(copies);
    return done;
  }

  /// Finished copies that are still among the photos of the system, because it does not let yfcm take them out, and those
  /// that it did take out. The system keeps deleted photos for a while.
  ({int left, int gone}) copies = (left: 0, gone: 0);

  /// All at once, because the system may ask the person each time.
  Future<void> _forget(List<Shot> saved) async {
    final phone = ref.read(placesProvider).pictures == null;
    final gone = phone && saved.isNotEmpty ? await ref.read(privateDoorProvider).forget(saved) : 0;
    copies = phone ? (left: max(0, saved.length - gone), gone: gone) : (left: 0, gone: 0);
  }

  /// What yfcm and the system know of these photos goes, except what is packed.
  Future<void> _leave(List<Shot> shots) async {
    if (shots.isEmpty) return;
    final roll = ref.read(shotsProvider.notifier);
    await roll.remove(shots);
    await roll.save();
    ref.read(seenProvider.notifier).forget([for (final s in shots) s.id]);
    // Finished copies in the cache have the id in their names.
    final cache = ref.read(placesProvider).cache;
    if (cache.existsSync()) {
      final files = await cache.list(recursive: true).handleError((Object _) {}).toList();
      for (final f in files) {
        if (f is File && shots.any((s) => p.basename(f.path).contains(s.id))) {
          await f.delete().then((_) {}, onError: (Object _) {});
        }
      }
    }
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    if (ref.read(placesProvider).pictures case final folder?) {
      // On a computer the finished copy lies in the folder for pictures.
      for (final s in shots) {
        final f = File(p.join(folder.path, nameOf(s)));
        if (f.existsSync()) await f.delete().then((_) {}, onError: (Object _) {});
      }
    }
  }

  /// Back into the roll, as they were.
  Future<int> takeOut(List<PrivateShot> shots) async {
    var done = 0;
    for (final (i, s) in shots.indexed) {
      if (!state.open) break;
      _left(shots.length - i);
      Directory? folder;
      try {
        final roll = ref.read(shotsProvider.notifier);
        folder = roll.folder(at: s.shot.taken, id: p.basename(s.shot.id));
        for (final f in s.files.entries) {
          // The names were ours, but a stranger may have written this file.
          if (p.basename(f.key) != f.key || f.key == 'shot.json') continue;
          await rust.vaultGet(from: p.join(s.folder, f.value), to: p.join(folder.path, f.key));
        }
        final back = Shot.read(folder.path, {...s.shot.write(), 'saved': true, 'gone': null});
        await roll.add(back);
        await Directory(s.folder).delete(recursive: true);
        done++;
        _set([
          for (final x in state.shots)
            if (x.folder != s.folder) x,
        ]);
      } on Object catch (e) {
        _left(0);
        await folder?.delete(recursive: true).then((_) {}, onError: (Object _) {});
        throw YfTrouble('$e' == 'full' || isFull(e) ? Trouble.diskFull : Trouble.openFailed, 'private: $e');
      }
    }
    _left(0);
    return done;
  }

  /// Gone for good. There is no bin for them, because a bin would show them.
  Future<void> delete(List<PrivateShot> shots) async {
    for (final s in shots) {
      await Directory(s.folder).delete(recursive: true);
    }
    final gone = {for (final s in shots) s.folder};
    _set([
      for (final x in state.shots)
        if (!gone.contains(x.folder)) x,
    ]);
  }

  void _left(int n) =>
      state = PrivateState(made: state.made, open: state.open, shots: state.shots, left: n, lost: state.lost);
  void _set(List<PrivateShot> shots) => state = PrivateState(
    made: true,
    open: state.open,
    shots: [...shots]..sort((a, b) => b.shot.taken.compareTo(a.shot.taken)),
    left: state.left,
    lost: state.lost,
  );

  // ---- looking at them

  /// The picture for the screen, only in memory. Null when it is damaged or locked.
  Future<Uint8List?> view(PrivateShot s) async {
    if (_views.remove(s.folder) case final had?) return _views[s.folder] = had;
    final from = s.packed('view.jpg');
    if (from == null) return null;
    try {
      final bytes = await rust.vaultBytes(from: from);
      if (!state.open) return null;
      _views[s.folder] = bytes;
      while (_views.length > 60) {
        _views.remove(_views.keys.first);
      }
      return bytes;
    } on Object {
      return null;
    }
  }

  /// Opens one file for another app or for a player. It lies in the cache only as long as it has to.
  Future<File> lay(PrivateShot s, String name) async {
    final to = File(p.join(_open.path, _name(), 'yfcm-photo${p.extension(name)}'));
    await to.parent.create(recursive: true);
    try {
      await rust.vaultGet(from: s.packed(name)!, to: to.path);
      return to;
    } on Object catch (e) {
      throw YfTrouble(Trouble.openFailed, 'private: $e');
    }
  }

  /// Takes away what was opened for others.
  Future<void> clear() async {
    if (_open.existsSync()) await _open.delete(recursive: true).then((_) {}, onError: (Object _) {});
  }
}

final privateProvider = NotifierProvider<PrivateAlbum, PrivateState>(PrivateAlbum.new);
