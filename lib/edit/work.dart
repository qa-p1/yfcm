import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/files/whole.dart';
import '../core/log.dart';
import '../core/recipe.dart';
import '../core/shots.dart';

/// One thing that was done to a photo.
@immutable
class EditStep {
  const EditStep(this.what, this.recipe);
  final String what;
  final Recipe recipe;
}

@immutable
class WorkState {
  const WorkState({
    required this.shot,
    required this.steps,
    required this.at,
    required this.now,
    this.moving = false,
    this.trouble,
  });
  final Shot shot;

  /// From the photo as it was taken to the last thing that was done. Those after [at] were taken back.
  final List<EditStep> steps;
  final int at;

  /// How the photo is developed right now, also while a finger is on its way.
  final Recipe now;
  final bool moving;

  /// The last step could not be kept on the disk.
  final YfTrouble? trouble;

  bool get canUndo => at > 0 || moving;
  bool get canRedo => at < steps.length - 1 && !moving;

  WorkState copyWith({List<EditStep>? steps, int? at, Recipe? now, bool? moving, YfTrouble? trouble}) => WorkState(
    shot: shot,
    steps: steps ?? this.steps,
    at: at ?? this.at,
    now: now ?? this.now,
    moving: moving ?? this.moving,
    trouble: trouble,
  );
}

/// The work on one photo. Every step stands in `history.json` beside the original, so it can be taken back years later.
class Work extends Notifier<WorkState?> {
  Work(this.id);
  final String id;

  /// More than anybody goes back. The first step, the photo as it was taken, always stays.
  static const most = 200;

  Timer? _soon;
  String _what = '';
  Recipe? _began;
  Future<void> _last = Future.value();

  @override
  WorkState? build() {
    ref.onDispose(() => _soon?.cancel());
    unawaited(_open());
    return null;
  }

  File _file(Shot s) => File(p.join(s.folder, 'history.json'));

  Future<void> _open() async {
    final shot = ref.read(shotsProvider).where((s) => s.id == id).firstOrNull;
    if (shot == null) return;
    final recipe = await shot.recipe();
    var steps = [EditStep('As it was taken', recipe)];
    var at = 0;
    try {
      final f = _file(shot);
      if (f.existsSync()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, Object?>;
        final read = [
          for (final s in (j['steps']! as List).cast<Map<String, Object?>>())
            EditStep(s['what']! as String, Recipe.read(jsonEncode(s['recipe']))),
        ];
        if (read.isNotEmpty) {
          steps = read;
          at = (j['at']! as int).clamp(0, read.length - 1);
          // Somebody else changed it since, with a paste onto many.
          if (steps[at].recipe.write() != recipe.write()) {
            steps = [...steps.take(at + 1), EditStep('Pasted', recipe)];
            at = steps.length - 1;
          }
        }
      }
    } on Object catch (e) {
      Log.say('history', e);
    }
    if (!ref.mounted) return;
    _began = recipe;
    state = WorkState(shot: shot, steps: steps, at: at, now: steps[at].recipe);
  }

  /// Changes the photo. Small moves of one thing, one after the other, become one step.
  void touch(String what, Recipe to) {
    final s = state;
    if (s == null) return;
    if (s.moving && what != _what) settle();
    _what = what;
    state = state!.copyWith(now: to, moving: true);
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 600), settle);
  }

  /// One whole step at once.
  void step(String what, Recipe to) {
    settle();
    touch(what, to);
    settle();
  }

  /// The finger is gone: what it did is one step now.
  void settle() {
    _soon?.cancel();
    final s = state;
    if (s == null || !s.moving) return;
    if (s.now.write() == s.steps[s.at].recipe.write()) {
      state = s.copyWith(moving: false);
      return;
    }
    var steps = [...s.steps.take(s.at + 1), EditStep(_what, s.now)];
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
    // What was just being moved is taken back first.
    final to = (moving && early ? s.at - 1 : i).clamp(0, s.steps.length - 1);
    if (to == s.at) return;
    state = s.copyWith(at: to, now: s.steps[to].recipe);
    _keep();
  }

  void _keep() {
    final s = state!;
    final bytes = utf8.encode(
      jsonEncode({
        'at': s.at,
        'steps': [
          for (final e in s.steps) {'what': e.what, 'recipe': jsonDecode(e.recipe.write())},
        ],
      }),
    );
    // The recipe follows at once, so that nothing is lost when the app ends here. The finished picture waits for the end.
    _last = _last
        .then((_) async {
          await writeWhole(_file(s.shot), bytes);
          await writeWhole(s.shot.recipeFile, utf8.encode(s.now.write()));
        })
        .onError((Object e, _) {
          _failed(e);
        });
  }

  void _failed(Object e) {
    final t = e is YfTrouble ? e : YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.saveFailed, e);
    if (ref.mounted) state = state?.copyWith(trouble: t);
  }

  /// Everything is on the disk.
  Future<void> get kept => _last;

  /// The page closes or the app goes to the back: the photo in the roll becomes what is seen here.
  Future<void> finish() async {
    settle();
    final s = state;
    if (s == null || s.now.write() == _began?.write()) return;
    _began = s.now;
    // The page may be gone before the disk is done.
    final shots = ref.read(shotsProvider.notifier);
    final room = ref.read(darkroomProvider.notifier);
    await _last;
    final shot = shots.now(s.shot.id) ?? s.shot;
    try {
      await shots.cook(shot, s.now);
      room.develop(shot.id);
    } on Object catch (e) {
      _failed(e);
    }
  }
}

final workProvider = NotifierProvider.autoDispose.family<Work, WorkState?, String>(Work.new);
