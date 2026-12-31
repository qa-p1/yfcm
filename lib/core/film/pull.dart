import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/hands.dart';
import '../settings.dart';
import 'choices.dart';

/// Two places of the focus, and where it stands.
@immutable
class PullNow {
  const PullNow({this.marks = const [null, null], this.at = -1, this.moves = false});
  final List<double?> marks;

  /// The mark that it stands at or goes to, or -1.
  final int at;
  final bool moves;

  bool get ready => marks.every((m) => m != null);

  PullNow copyWith({List<double?>? marks, int? at, bool? moves}) =>
      PullNow(marks: marks ?? this.marks, at: at ?? this.at, moves: moves ?? this.moves);
}

/// Pulls the focus from one mark to the other in a chosen time, as an assistant beside a film camera does.
class FocusPull extends Notifier<PullNow> {
  Timer? _timer;

  @override
  PullNow build() {
    ref.onDispose(() => _timer?.cancel());
    return const PullNow();
  }

  FilmHands get _hands => ref.read(handsProvider);

  /// Remembers where the focus is now. Tap on the thing first, then set the mark.
  Future<void> mark(int i) async {
    final now = await _hands.focus();
    if (now == null || !ref.mounted) return;
    state = state.copyWith(marks: [for (var m = 0; m < 2; m++) m == i ? now : state.marks[m]], at: i);
  }

  void clear() {
    _timer?.cancel();
    state = const PullNow();
  }

  /// To the other mark. A second call on the way turns around.
  Future<void> pull() => to(state.at == 0 ? 1 : 0);

  Future<void> to(int i) async {
    final goal = state.marks[i];
    if (goal == null) return;
    final from = await _hands.focus();
    if (!ref.mounted) return;
    _timer?.cancel();
    final seconds = ref.read(settingsProvider).pick(pullSeconds).toDouble();
    state = state.copyWith(at: i, moves: true);
    if (from == null || seconds <= 0 || (from - goal).abs() < 0.001) {
      await _hands.focusTo(goal);
      if (ref.mounted) state = state.copyWith(moves: false);
      return;
    }
    final clock = Stopwatch()..start();
    var busy = false;
    _timer = Timer.periodic(const Duration(milliseconds: 20), (t) async {
      final x = (clock.elapsedMilliseconds / 1000 / seconds).clamp(0.0, 1.0);
      if (x == 1) {
        t.cancel();
        await _hands.focusTo(goal);
        if (ref.mounted) state = state.copyWith(moves: false);
        return;
      }
      // A slow lens gets the newest place and never a queue of old ones.
      if (busy) return;
      busy = true;
      await _hands.focusTo(from + (goal - from) * x * x * (3 - 2 * x));
      busy = false;
    });
  }
}

final focusPullProvider = NotifierProvider<FocusPull, PullNow>(FocusPull.new);
