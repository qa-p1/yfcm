import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bridge/api/cutting.dart' as rust;
import '../errors.dart';
import '../log.dart';
import '../rust.dart';

/// A film that is being written, or was a moment ago.
@immutable
class FilmJob {
  const FilmJob({
    required this.id,
    required this.name,
    required this.file,
    this.done = 0,
    this.over = false,
    this.quiet = false,
    this.trouble,
    this.bytes = 0,
    this.wide = 0,
    this.high = 0,
  });
  final int id;

  /// What it is, for a person: "Film", "GIF".
  final String name;
  final File file;

  /// 0 to 1.
  final double done;
  final bool over;

  /// Something else waits for it and says what becomes of it, so nothing offers the file.
  final bool quiet;
  final Trouble? trouble;
  final int bytes;
  final int wide;
  final int high;

  bool get ready => over && trouble == null;

  FilmJob copyWith({double? done, bool? over, Trouble? trouble, int? bytes, int? wide, int? high}) => FilmJob(
    id: id,
    name: name,
    file: file,
    quiet: quiet,
    done: done ?? this.done,
    over: over ?? this.over,
    trouble: trouble ?? this.trouble,
    bytes: bytes ?? this.bytes,
    wide: wide ?? this.wide,
    high: high ?? this.high,
  );
}

/// Films that are being written. They go on whatever page is open. The engine works by itself, and this only looks how far
/// it is.
class FilmJobs extends Notifier<List<FilmJob>> {
  Timer? _watch;
  final _waiting = <int, Completer<FilmJob?>>{};

  @override
  List<FilmJob> build() {
    ref.onDispose(() => _watch?.cancel());
    return const [];
  }

  /// `begin` starts the engine and gives its number. A film that could not be begun is an error at once.
  Future<FilmJob> start(String name, File to, Future<int> Function(String to) begin, {bool quiet = false}) async {
    try {
      await Rust.ready();
      await to.parent.create(recursive: true);
      final job = FilmJob(id: await begin(to.path), name: name, file: to, quiet: quiet);
      state = [...state, job];
      _watch ??= Timer.periodic(const Duration(milliseconds: 150), (_) => _look());
      return job;
    } on YfTrouble {
      rethrow;
    } on Object catch (e) {
      throw YfTrouble(Trouble.exportFailed, e);
    }
  }

  /// The job when it is over, or null when it was stopped.
  Future<FilmJob?> wait(int id) {
    final now = of(id);
    if (now == null || now.over) return Future.value(now);
    return (_waiting[id] ??= Completer()).future;
  }

  FilmJob? of(int id) => state.where((j) => j.id == id).firstOrNull;

  void stop(int id) {
    rust.exportStop(id: id);
    _drop(id);
  }

  /// The person saw that it is ready.
  void forget(int id) => _drop(id);

  void _drop(int id) {
    if (!ref.mounted) return;
    state = [
      for (final j in state)
        if (j.id != id) j,
    ];
    _waiting.remove(id)?.complete(null);
  }

  void _look() {
    if (!ref.mounted) return;
    var busy = false;
    final now = <FilmJob>[];
    final over = <FilmJob>[];
    for (final j in state) {
      if (j.over) {
        now.add(j);
        continue;
      }
      final n = rust.exportNow(id: j.id);
      final to = n == null
          ? j.copyWith(over: true, trouble: Trouble.exportFailed)
          : j.copyWith(
              done: n.done,
              over: n.over,
              bytes: n.bytes.toInt(),
              wide: n.wide,
              high: n.high,
              trouble: n.trouble == null ? null : _why(n.trouble!),
            );
      if (to.over) {
        rust.exportEnd(id: j.id);
        over.add(to);
        // Nobody would ever take it away.
        if (to.quiet) continue;
      } else {
        busy = true;
      }
      now.add(to);
    }
    state = now;
    for (final j in over) {
      _waiting.remove(j.id)?.complete(j);
    }
    if (!busy) {
      _watch?.cancel();
      _watch = null;
    }
  }

  static Trouble _why(String said) {
    Log.say('film', said);
    return switch (said) {
      'full' => Trouble.diskFull,
      'strange' => Trouble.filmStrange,
      _ => Trouble.exportFailed,
    };
  }
}

final filmJobsProvider = NotifierProvider<FilmJobs, List<FilmJob>>(FilmJobs.new);
