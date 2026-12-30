import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/bridge/api/desk.dart' as rust;
import '../core/files/places.dart';
import '../core/files/whole.dart';
import '../core/log.dart';
import '../core/rust.dart';
import '../core/settings.dart';
import '../core/shots.dart';

enum BackupDoing { nothing, saving, bringing }

@immutable
class BackupState {
  const BackupState({
    this.doing = BackupDoing.nothing,
    this.part = 0,
    this.checking = false,
    this.words,
    this.wrong = false,
  });
  final BackupDoing doing;

  /// 0 to 1.
  final double part;
  final bool checking;

  /// What came of the last one.
  final String? words;
  final bool wrong;
}

String _photos(int n) => n == 1 ? 'one file' : '$n files';

/// Everything in one file, and back.
class Backup extends Notifier<BackupState> {
  @override
  BackupState build() => const BackupState();

  static String name([DateTime? now]) {
    final t = now ?? DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    return 'yfcm-backup-${t.year}-${two(t.month)}-${two(t.day)}.zip';
  }

  Future<rust.BackupStep?> _run(BackupDoing doing, Stream<rust.BackupStep> steps) async {
    rust.BackupStep? last;
    await for (final s in steps) {
      last = s;
      if (!ref.mounted) break;
      final all = s.all.toInt();
      state = BackupState(doing: doing, part: all == 0 ? 0 : (s.done.toInt() / all).clamp(0, 1), checking: s.checking);
    }
    if (last?.trouble != null) Log.say('backup', '${last!.trouble} ${last.why}');
    return last;
  }

  static String? _trouble(rust.BackupStep? s, {required bool saving}) => switch (s?.trouble) {
    null when s != null => null,
    'stopped' =>
      saving
          ? 'Stopped. Choose the same file again, and it goes on where it was.'
          : 'Stopped. What came back so far is there.',
    'full' => 'There is no room left there. Free some, then try again. It goes on where it was.',
    'damaged' when !saving => 'This file is damaged, or it is no backup of yfcm. What came back so far is there.',
    'damaged' => 'The file was written and does not read back right. Try another disk.',
    _ => saving ? 'It could not be saved there. Try another folder.' : 'It could not be read. Try again.',
  };

  /// Writes all shots, looks and settings into `to`.
  Future<bool> save(String to) async {
    if (state.doing != BackupDoing.nothing) return false;
    state = const BackupState(doing: BackupDoing.saving);
    // What is only in memory goes onto the disk first.
    await ref.read(settingsProvider.notifier).save();
    await Rust.ready();
    final end = await _run(BackupDoing.saving, rust.backupWrite(home: ref.read(placesProvider).data.path, to: to));
    final wrong = _trouble(end, saving: true);
    if (ref.mounted) {
      state = BackupState(words: wrong ?? 'Saved and checked: ${_photos(end!.files)}.', wrong: wrong != null, part: 1);
    }
    return wrong == null;
  }

  /// Brings back what is missing. Nothing that is here is deleted or changed.
  Future<bool> bring(String from) async {
    if (state.doing != BackupDoing.nothing) return false;
    state = const BackupState(doing: BackupDoing.bringing);
    await Rust.ready();
    final places = ref.read(placesProvider);
    final end = await _run(BackupDoing.bringing, rust.backupRead(from: from, home: places.data.path));
    final wrong = _trouble(end, saving: false);
    if (wrong == null || end?.trouble == 'stopped') await ref.read(shotsProvider.notifier).again();
    if (wrong == null) await _settings(from, places);
    if (!ref.mounted) return false;
    final kept = end?.kept ?? 0;
    state = BackupState(
      words:
          wrong ??
          [
            end!.new_ == 0 ? 'Everything was here already.' : 'Brought back ${_photos(end.new_)}.',
            if (kept > 0)
              '${_photos(kept)[0].toUpperCase()}${_photos(kept).substring(1)} differ here and stayed as they are.',
          ].join(' '),
      wrong: wrong != null,
      part: 1,
    );
    return wrong == null;
  }

  /// The settings of the backup come in place of those of now, which stay beside them in a file.
  Future<void> _settings(String from, Places places) async {
    try {
      final text = await rust.backupSettings(from: from);
      if (text == null) return;
      final now = places.file('settings.json');
      if (now.existsSync()) {
        final t = DateTime.now().millisecondsSinceEpoch;
        await copyWhole(now, File(p.join(places.data.path, 'before', 'settings-$t.json')));
      }
      ref.read(settingsProvider.notifier).putAll(jsonDecode(text) as Map<String, Object?>);
    } on Object catch (e) {
      Log.say('settings of a backup', e);
    }
  }

  void stop() => rust.backupStop();
}

final backupProvider = NotifierProvider<Backup, BackupState>(Backup.new);
