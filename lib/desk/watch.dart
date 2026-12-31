import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/files/places.dart';
import '../core/files/whole.dart';
import '../core/log.dart';
import 'batch.dart';
import 'door.dart';

/// Which files of a folder are photos. A test puts a simple one in.
final photoFilesProvider = Provider<bool Function(String path)>(
  (ref) =>
      (_) => false,
);

/// A folder whose new photos are developed by themselves.
@immutable
class Watched {
  const Watched({
    required this.folder,
    required this.look,
    this.known = const {},
    this.on = true,
    this.there = true,
    this.made = 0,
  });
  final String folder;
  final BatchLook look;

  /// Files that were there before or are done, with their size.
  final Map<String, int> known;
  final bool on;

  /// The folder can be read. A stick that was pulled out comes back.
  final bool there;

  /// How many came since the start.
  final int made;

  /// Finished photos go into a folder inside, which is not watched.
  String get out => look.folder ?? p.join(folder, 'yfcm');

  Watched copyWith({Map<String, int>? known, bool? on, bool? there, int? made}) => Watched(
    folder: folder,
    look: look,
    known: known ?? this.known,
    on: on ?? this.on,
    there: there ?? this.there,
    made: made ?? this.made,
  );
}

/// Looks after one folder. What came while yfcm was closed is done after the next start.
class Watcher extends Notifier<Watched?> {
  /// How often it looks, also when the system says nothing: folders on a network are silent.
  static Duration often = const Duration(seconds: 3);

  Timer? _again;
  StreamSubscription<FileSystemEvent>? _told;
  final _growing = <String, int>{};
  bool _looking = false;
  String? _mark;

  File get _file => ref.read(placesProvider).file('watch.json');

  @override
  Watched? build() {
    ref
      ..onDispose(_stop)
      // Each photo that is ready is written down, and those that are not come again after the next start.
      ..listen(batchProvider.select((s) => _open(s).length), (_, _) {
        if (state != null) unawaited(_save());
      });
    return null;
  }

  /// After the start of yfcm: what was watched before.
  Future<void> resume() async {
    try {
      if (!_file.existsSync()) return;
      final j = jsonDecode(await _file.readAsString()) as Map<String, Object?>;
      _mark = j['mark'] as String?;
      if (_mark != null) await ref.read(deskDoorProvider).enter(_mark!);
      state = Watched(
        folder: j['folder']! as String,
        look: BatchLook.read(j['look']! as Map<String, Object?>, camera: 'marigold'),
        known: (j['known']! as Map<String, Object?>).cast<String, int>(),
        on: (j['on'] as bool?) ?? true,
      );
      if (state!.on) _run();
    } on Object catch (e) {
      Log.say('watch', e);
    }
  }

  /// Photos that are in the folder now stay as they are.
  Future<void> start(String folder, BatchLook look) async {
    _stop();
    _mark = await ref.read(deskDoorProvider).remember(folder);
    final known = <String, int>{for (final (f, size) in await _photos(folder)) f: size};
    state = Watched(folder: folder, look: look, known: known);
    await _save();
    _run();
  }

  Future<void> turn({required bool on}) async {
    if (state == null) return;
    _stop();
    state = state!.copyWith(on: on);
    if (on) _run();
    await _save();
  }

  Future<void> end() async {
    _stop();
    state = null;
    await _save();
  }

  void _stop() {
    _again?.cancel();
    unawaited(_told?.cancel());
    _told = null;
    _growing.clear();
  }

  void _run() {
    _again = Timer.periodic(often, (_) => unawaited(look()));
    try {
      _told = Directory(state!.folder).watch().listen((_) => unawaited(look()), onError: (Object _) {});
    } on Object {
      // The clock looks anyway.
    }
    unawaited(look());
  }

  Future<List<(String, int)>> _photos(String folder) async {
    final yes = ref.read(photoFilesProvider);
    final out = <(String, int)>[];
    await for (final e in Directory(folder).list(followLinks: false)) {
      if (e is File && yes(e.path)) out.add((p.basename(e.path), (await e.stat()).size));
    }
    return out;
  }

  /// Looks once. A file counts when it has the same size twice, because a camera or a browser may still write it.
  Future<void> look() async {
    if (_looking || state == null || !state!.on) return;
    _looking = true;
    try {
      final now = await _photos(state!.folder);
      if (!ref.mounted || state == null) return;
      final known = state!.known;
      final fresh = <String>[], next = <String, int>{};
      for (final (name, size) in now) {
        if (known[name] == size || size == 0) continue;
        if (_growing[name] == size) {
          fresh.add(name);
        } else {
          next[name] = size;
        }
      }
      _growing
        ..clear()
        ..addAll(next);
      if (!state!.there) state = state!.copyWith(there: true);
      if (fresh.isEmpty) return;
      final sizes = {for (final (n, s) in now) n: s};
      final w = state!;
      state = w.copyWith(
        known: {
          // What was deleted is forgotten, so the list stays small.
          for (final k in known.entries)
            if (sizes.containsKey(k.key)) k.key: k.value,
          for (final f in fresh) f: sizes[f]!,
        },
        made: w.made + fresh.length,
      );
      ref.read(batchProvider.notifier)
        ..add([for (final f in fresh) p.join(w.folder, f)], look: w.look.copyWith(folder: () => w.out))
        ..startOwn();
      await _save();
    } on FileSystemException catch (e) {
      if (state?.there ?? false) {
        Log.say('watch', e);
        state = state!.copyWith(there: false);
      }
    } finally {
      _looking = false;
    }
  }

  /// The photos of the watched folder that are not made yet, by their names.
  Set<String> _open(BatchState s) => {
    for (final i in s.items)
      if (i.look != null && (i.step == BatchStep.waiting || i.step == BatchStep.working)) p.basename(i.path),
  };

  /// One after the other, so that the newest state is the one that stays.
  Future<void> _line = Future.value();
  Future<void> _save() => _line = _line.then((_) => ref.mounted ? _write() : null);

  Future<void> _write() async {
    final w = state;
    if (w == null) {
      try {
        if (_file.existsSync()) await _file.delete();
      } on Object catch (e) {
        Log.say('watch', e);
      }
      return;
    }
    final open = _open(ref.read(batchProvider));
    final j = {
      'folder': w.folder,
      'mark': ?_mark,
      'look': {...w.look.write(), 'camera': w.look.camera},
      'on': w.on,
      'known': {
        for (final k in w.known.entries)
          if (!open.contains(k.key)) k.key: k.value,
      },
    };
    try {
      await writeWhole(_file, utf8.encode(jsonEncode(j)));
    } on Object catch (e) {
      Log.say('watch', e);
    }
  }
}

final watcherProvider = NotifierProvider<Watcher, Watched?>(Watcher.new);
