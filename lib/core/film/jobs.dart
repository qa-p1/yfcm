import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bridge/api/cutting.dart' as rust;
import '../errors.dart';
import '../files/whole.dart' show isFull;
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
    this.film,
    this.trouble,
    this.bytes = 0,
    this.wide = 0,
    this.high = 0,
  });
  final int id;

  /// What it is, for a person: "Film", "GIF".
  final String name;
  final File file;

  /// The film of a live photo, where the system wants the two as two files.
  final File? film;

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

  FilmJob copyWith({
    File? file,
    File? film,
    double? done,
    bool? over,
    Trouble? trouble,
    int? bytes,
    int? wide,
    int? high,
  }) => FilmJob(
    id: id,
    name: name,
    file: file ?? this.file,
    film: film ?? this.film,
    quiet: quiet,
    done: done ?? this.done,
    over: over ?? this.over,
    trouble: trouble ?? this.trouble,
    bytes: bytes ?? this.bytes,
    wide: wide ?? this.wide,
    high: high ?? this.high,
  );
}

/// What is still to be done with a film that was written, before it is ready: the file, and the film beside it if there are
/// two.
typedef Finish = Future<(File, File?)> Function(File film);

/// Films that are being written. They go on whatever page is open. The engine works by itself, and this only looks how far
/// it is.
class FilmJobs extends Notifier<List<FilmJob>> {
  Timer? _watch;
  final _waiting = <int, Completer<FilmJob?>>{};
  final _finish = <int, Finish>{};

  /// Written, and not finished yet.
  final _ending = <int>{};

  @override
  List<FilmJob> build() {
    ref.onDispose(() => _watch?.cancel());
    return const [];
  }

  /// `begin` starts the engine and gives its number. A film that could not be begun is an error at once.
  Future<FilmJob> start(
    String name,
    File to,
    Future<int> Function(String to) begin, {
    bool quiet = false,
    Finish? finish,
  }) async {
    try {
      await Rust.ready();
      await to.parent.create(recursive: true);
      final job = FilmJob(id: await begin(to.path), name: name, file: to, quiet: quiet);
      if (finish != null) _finish[job.id] = finish;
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
    _finish.remove(id);
    _waiting.remove(id)?.complete(null);
  }

  Future<void> _last(FilmJob job, Finish how) async {
    var to = job;
    try {
      final (file, film) = await how(job.file);
      to = job.copyWith(file: file, film: film, bytes: await file.length() + (await film?.length() ?? 0));
    } on Object catch (e) {
      Log.say('film', e);
      to = job.copyWith(trouble: isFull(e) ? Trouble.diskFull : Trouble.exportFailed);
    }
    if (!ref.mounted || of(job.id) == null) return;
    state = [for (final j in state) j.id == job.id ? to : j];
    _waiting.remove(job.id)?.complete(to);
  }

  void _look() {
    if (!ref.mounted) return;
    var busy = false;
    final now = <FilmJob>[];
    final over = <FilmJob>[];
    for (final j in state) {
      if (j.over || _finish.containsKey(j.id) && j.done >= 1 && _ending.contains(j.id)) {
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
        if (_finish[j.id] case final how? when to.trouble == null) {
          _ending.add(j.id);
          final last = to;
          now.add(j.copyWith(done: 1, bytes: to.bytes, wide: to.wide, high: to.high));
          unawaited(_last(last, how));
          continue;
        }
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
