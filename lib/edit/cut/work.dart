import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/bridge/api/cutting.dart' as rust;
import '../../core/errors.dart';
import '../../core/files/whole.dart';
import '../../core/film/cut.dart';
import '../../core/film/room.dart';
import '../../core/log.dart';
import '../../core/recipe.dart';
import '../../core/rust.dart';
import '../../core/shots.dart';

/// One thing that was done to a film.
typedef CutStep = ({String what, Cut cut});

@immutable
class CutState {
  const CutState({
    required this.shot,
    required this.base,
    required this.films,
    required this.steps,
    required this.at,
    required this.now,
    this.moving = false,
    this.trouble,
  });
  final Shot shot;

  /// How a piece is developed that says nothing about it.
  final Recipe base;

  /// What the films in the folder say about themselves, by their names.
  final Map<String, rust.FilmSaid> films;

  /// From the film as it was filmed to the last thing that was done. Those after [at] were taken back.
  final List<CutStep> steps;
  final int at;

  /// The film right now, also while a finger is on its way.
  final Cut now;
  final bool moving;
  final Trouble? trouble;

  bool get canUndo => at > 0 || moving;
  bool get canRedo => at < steps.length - 1 && !moving;
  Recipe recipeOf(int piece) => now.pieces[piece].recipe ?? base;

  /// The last whole step. The small pictures wait for it.
  Cut get settled => steps[at].cut;

  /// Width to height of the whole film.
  double get ratio {
    if (now.ratio > 0) return now.ratio;
    final first = now.pieces.first, said = films[first.film];
    if (said == null) return shot.ratio;
    final own = said.wide / said.high;
    return first.quarters.isOdd ? 1 / own : own;
  }

  CutState copyWith({
    Map<String, rust.FilmSaid>? films,
    List<CutStep>? steps,
    int? at,
    Cut? now,
    bool? moving,
    Trouble? trouble,
  }) => CutState(
    shot: shot,
    base: base,
    films: films ?? this.films,
    steps: steps ?? this.steps,
    at: at ?? this.at,
    now: now ?? this.now,
    moving: moving ?? this.moving,
    trouble: trouble,
  );
}

/// The work on one film. `cut.json` is how it is cut now, and every step stands in `cuts.json`. The film is never touched.
class CutWork extends Notifier<CutState?> {
  CutWork(this.id);
  final String id;

  static const most = 200;

  Timer? _soon;
  String _what = '';
  String? _began;
  Future<void> _last = Future.value();

  /// Why the page shows no film.
  Trouble? failed;

  @override
  CutState? build() {
    ref.onDispose(() => _soon?.cancel());
    unawaited(_open());
    return null;
  }

  static File _file(Shot s) => File(p.join(s.folder, 'cuts.json'));

  Future<void> _open() async {
    Shot? find() => ref.read(shotsProvider).where((s) => s.id == id).firstOrNull;
    var shot = find();
    if (shot == null) {
      // Right after a start the folders are still read.
      await ref.read(shotsProvider.notifier).ready;
      if (!ref.mounted) return;
      shot = find();
    }
    if (shot == null) return;
    try {
      await Rust.ready();
      final first = await firstCut(shot);
      final cut = await cutOf(shot);
      var steps = <CutStep>[(what: 'As it was filmed', cut: first)];
      var at = 0;
      if (_file(shot).existsSync()) {
        final j = jsonDecode(await _file(shot).readAsString()) as Map<String, Object?>;
        final read = <CutStep>[
          for (final s in (j['steps']! as List).cast<Map<String, Object?>>())
            (what: s['what']! as String, cut: Cut(s['cut']! as Map<String, Object?>)),
        ];
        if (read.isNotEmpty) {
          steps = read;
          at = (j['at']! as int).clamp(0, read.length - 1);
        }
      }
      if (steps[at].cut.write() != cut.write()) {
        steps = [...steps.take(at + 1), (what: 'Cut', cut: cut)];
        at = steps.length - 1;
      }
      final films = <String, rust.FilmSaid>{
        for (final f in cut.pieces.map((e) => e.film).toSet()) f: await rust.filmSaid(path: p.join(shot.folder, f)),
      };
      final base = filmBase(await shot.recipe());
      if (!ref.mounted) return;
      _began = cut.write();
      state = CutState(shot: shot, base: base, films: films, steps: steps, at: at, now: cut);
    } on Object catch (e) {
      Log.say('cut', e);
      failed = Trouble.filmStrange;
      if (ref.mounted) ref.notifyListeners();
    }
  }

  /// Changes the film. Small moves of one thing, one after the other, become one step.
  void touch(String what, Cut to) {
    final s = state;
    if (s == null) return;
    if (s.moving && what != _what) settle();
    _what = what;
    state = state!.copyWith(now: to, moving: true);
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 600), settle);
  }

  /// One whole step at once.
  void step(String what, Cut to) {
    settle();
    touch(what, to);
    settle();
  }

  /// The finger is gone: what it did is one step now.
  void settle() {
    _soon?.cancel();
    final s = state;
    if (s == null || !s.moving) return;
    if (s.now.write() == s.settled.write()) {
      state = s.copyWith(moving: false);
      return;
    }
    var steps = [...s.steps.take(s.at + 1), (what: _what, cut: s.now)];
    if (steps.length > most) steps = [steps.first, ...steps.skip(steps.length - most + 1)];
    state = s.copyWith(steps: steps, at: steps.length - 1, moving: false);
    _keep();
  }

  void undo() => goTo((state?.at ?? 0) - 1, early: true);
  void redo() => goTo((state?.at ?? 0) + 1);

  void goTo(int i, {bool early = false}) {
    final moving = state?.moving ?? false;
    settle();
    final s = state;
    if (s == null) return;
    final to = (moving && early ? s.at - 1 : i).clamp(0, s.steps.length - 1);
    if (to == s.at) return;
    state = s.copyWith(at: to, now: s.steps[to].cut);
    _keep();
  }

  void _keep() {
    final s = state!;
    final now = utf8.encode(s.now.write());
    final all = utf8.encode(
      jsonEncode({
        'at': s.at,
        'steps': [
          for (final e in s.steps) {'what': e.what, 'cut': e.cut.all},
        ],
      }),
    );
    _last = _last
        .then((_) async {
          await writeWhole(_file(s.shot), all);
          await writeWhole(s.shot.cutFile, now);
        })
        .onError((Object e, _) {
          say(e);
        });
  }

  void say(Object e, [Trouble usual = Trouble.saveFailed]) {
    final t = e is YfTrouble ? e : YfTrouble(isFull(e) ? Trouble.diskFull : usual, e);
    if (ref.mounted) state = state?.copyWith(trouble: t.trouble);
  }

  Future<void> get kept => _last;

  /// Puts a film into the folder and at the end of the line, or after the piece `after`.
  Future<void> add(File film, {required String what, int? after, Recipe? recipe}) async {
    try {
      final name = await _beside(film, 'film');
      final said = await rust.filmSaid(path: p.join(state!.shot.folder, name));
      if (!ref.mounted || state == null) return;
      state = state!.copyWith(films: {...state!.films, name: said});
      final s = state!;
      final piece = Piece({
        'id': s.now.next,
        'film': name,
        'from': 0.0,
        'to': said.seconds,
        if (recipe != null) 'recipe': jsonDecode(recipe.write()),
      });
      step(what, s.now.withPieces([...s.now.pieces]..insert((after ?? s.now.pieces.length - 1) + 1, piece)));
    } on Object catch (e) {
      say(e, Trouble.openFailed);
    }
  }

  /// Puts music under the film, from `at` on.
  Future<void> addMusic(File from, {required double at}) async {
    try {
      final long = await rust.soundSeconds(path: from.path);
      if (long == null) throw YfTrouble(Trouble.musicStrange, from.path);
      final name = await _beside(from, 'music');
      if (!ref.mounted || state == null) return;
      final s = state!;
      step(
        'Music added',
        s.now.withMusic([
          ...s.now.music,
          Tune({
            'id': s.now.next,
            'file': name,
            'name': p.basenameWithoutExtension(from.path),
            'at': at,
            'volume': 0.8,
          }),
        ]),
      );
    } on Object catch (e) {
      say(e, Trouble.openFailed);
    }
  }

  /// A copy in the folder of the shot, so that the film stays whole when the file of the person goes away.
  Future<String> _beside(File from, String word) async {
    final folder = state!.shot.folder;
    final ending = p.extension(from.path).toLowerCase();
    var n = 2;
    while (File(p.join(folder, '$word-$n$ending')).existsSync()) {
      n++;
    }
    await copyWhole(from, File(p.join(folder, '$word-$n$ending')));
    return '$word-$n$ending';
  }

  /// The page closes or the app goes to the back: the film in the roll becomes what is seen here.
  Future<void> finish() async {
    settle();
    final s = state;
    if (s == null || s.now.write() == _began) return;
    _began = s.now.write();
    final shots = ref.read(shotsProvider.notifier), room = ref.read(filmRoomProvider);
    await _last;
    final shot = shots.now(s.shot.id) ?? s.shot;
    final same = s.now.write() == s.steps.first.cut.write();
    await shots.change(
      shot.id,
      (e) => e.copyWith(
        // What was baked into the film is still the camera that it was filmed with.
        camera: s.recipeOf(0).camera == 'none' ? null : s.recipeOf(0).camera,
        rest: {
          for (final o in e.rest.entries)
            if (o.key != 'cut') o.key: o.value,
          if (!same) 'cut': true,
          // Every new number is another film.
          'cooked': (((e.rest['cooked'] as num?) ?? 0) + 1).toInt(),
        },
      ),
    );
    await room.view(shot.id);
  }
}

final cutWorkProvider = NotifierProvider.autoDispose.family<CutWork, CutState?, String>(CutWork.new);
