import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../awake.dart';
import '../modes.dart';
import '../settings.dart';
import '../shooter.dart';
import '../shots.dart';

/// Seconds between two photos.
const intervalEvery = Setting<num>('intervalEvery', 10);

/// How many photos, 0 goes on until somebody stops it.
const intervalCount = Setting<num>('intervalCount', 0);

/// Minutes after midnight when it begins, or -1 for at once.
const intervalStart = Setting<num>('intervalStart', -1);

/// The screen goes dark while it runs.
const intervalDim = Setting('intervalDim', true);

/// The next time that a clock shows these minutes after midnight.
DateTime nextClock(int minutes, DateTime now) {
  final today = DateTime(now.year, now.month, now.day, minutes ~/ 60, minutes % 60);
  return today.isAfter(now) ? today : DateTime(now.year, now.month, now.day + 1, minutes ~/ 60, minutes % 60);
}

/// The photo after `last`, on the beat that began with `first`. What was missed is left out and not caught up on.
DateTime nextBeat(DateTime first, Duration every, DateTime now) {
  if (now.isBefore(first)) return first;
  final n = now.difference(first).inMicroseconds ~/ every.inMicroseconds + 1;
  return first.add(every * n);
}

@immutable
class IntervalNow {
  const IntervalNow({this.next, this.have = 0, this.dark = false, this.began});

  /// When the next photo comes. Null when it does not run.
  final DateTime? next;
  final int have;

  /// The screen is dark now. A tap makes it light for a moment.
  final bool dark;
  final DateTime? began;
  bool get on => next != null;
}

/// Takes a photo again and again. It goes by the clock, so a slow photo or a moment without the camera moves nothing.
class IntervalRun extends Notifier<IntervalNow> {
  Timer? _tick;
  DateTime? _first;
  DateTime _touched = DateTime(0);
  bool _asleep = false;
  bool _busy = false;

  /// Long waits are spent without the camera, because it costs the battery and makes the phone warm.
  static const _long = Duration(seconds: 30);
  static const _early = Duration(seconds: 5);

  @override
  IntervalNow build() {
    ref.onDispose(() => _tick?.cancel());
    return const IntervalNow();
  }

  Map<String, Object?> get _settings => ref.read(settingsProvider);
  Duration get _every => Duration(milliseconds: (_settings.pick(intervalEvery) * 1000).round().clamp(1000, 3600000));

  /// With `ticks` false nothing but [beat] moves it, for tests.
  void begin({DateTime? at, bool ticks = true}) {
    final now = at ?? DateTime.now();
    final start = _settings.pick(intervalStart).toInt();
    final first = _first = start < 0 ? now : nextClock(start, now);
    _touched = now;
    state = IntervalNow(next: first, began: first);
    unawaited(stayAwake(on: true));
    _tick?.cancel();
    if (ticks) _tick = Timer.periodic(const Duration(milliseconds: 200), (_) => beat(DateTime.now()));
    _show(now);
    beat(now);
  }

  void end() {
    if (!state.on) return;
    _tick?.cancel();
    _tick = null;
    state = const IntervalNow();
    unawaited(stayAwake(on: false));
    if (_asleep) unawaited(ref.read(shooterProvider.notifier).open());
    _asleep = false;
    ref.read(runProvider.notifier).end();
  }

  /// Somebody touched the dark screen.
  void wake() {
    _touched = DateTime.now();
    _put(dark: false);
  }

  void _put({DateTime? next, int? have, bool? dark}) => state = IntervalNow(
    next: next ?? state.next,
    have: have ?? state.have,
    dark: dark ?? state.dark,
    began: state.began,
  );

  bool get _front => const {
    null,
    AppLifecycleState.resumed,
    AppLifecycleState.inactive,
  }.contains(WidgetsBinding.instance.lifecycleState);

  /// Called five times a second.
  void beat(DateTime now) {
    final next = state.next, first = _first;
    if (next == null || first == null) return;
    final shooter = ref.read(shooterProvider.notifier);
    if (_front && _asleep && now.isAfter(next.subtract(_early))) {
      _asleep = false;
      unawaited(shooter.open());
    }
    if (!now.isBefore(next) && !_busy) {
      final runs = ref.read(shooterProvider).capture.runs;
      _put(next: nextBeat(first, _every, now));
      if (runs) unawaited(_take());
    }
    final dark = _settings.pick(intervalDim) && now.difference(_touched) > const Duration(seconds: 8);
    if (dark != state.dark) _put(dark: dark);
    final wait = state.next!.difference(now);
    if (_front && dark && !_asleep && !_busy && wait > _long && ref.read(shooterProvider).taking == 0) {
      _asleep = true;
      unawaited(shooter.close());
    }
    _show(now);
  }

  Future<void> _take() async {
    _busy = true;
    try {
      final shot = await ref.read(shooterProvider.notifier).shoot();
      if (shot == null || !ref.mounted || !state.on) return;
      final from = state.began ?? shot.taken;
      String two(int n) => '$n'.padLeft(2, '0');
      final album = 'Row ${from.year}-${two(from.month)}-${two(from.day)} ${two(from.hour)}.${two(from.minute)}';
      await ref.read(shotsProvider.notifier).change(shot.id, (s) => s.copyWith(albums: {...s.albums, album}.toList()));
      if (!ref.mounted || !state.on) return;
      _put(have: state.have + 1);
      final want = _settings.pick(intervalCount).toInt();
      if (want > 0 && state.have >= want) end();
    } finally {
      _busy = false;
    }
  }

  /// The ring of the shutter: photos of a known number, or the way to the next one.
  void _show(DateTime now) {
    final next = state.next;
    if (next == null) return;
    final want = _settings.pick(intervalCount).toInt();
    final part = 1 - next.difference(now).inMilliseconds / _every.inMilliseconds;
    ref
        .read(runProvider.notifier)
        .put(
          ModeRun(
            busy: true,
            have: state.have,
            want: want > 60 ? 0 : want,
            done: want > 60 ? state.have / want : (part * 50).round() / 50,
          ),
        );
  }
}

final intervalProvider = NotifierProvider<IntervalRun, IntervalNow>(IntervalRun.new);

Future<void> pressInterval(Ref ref) async {
  final run = ref.read(intervalProvider.notifier);
  ref.read(intervalProvider).on ? run.end() : run.begin();
}

/// Another mode ends it. When only the app went to the back, it goes on by its clock as soon as the app is back.
void leaveInterval(Ref ref) {
  final life = WidgetsBinding.instance.lifecycleState;
  if (life == null || life == AppLifecycleState.resumed) ref.read(intervalProvider.notifier).end();
}
