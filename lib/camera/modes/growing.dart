import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/look/extras.dart';
import '../../core/looks.dart';
import '../../core/many.dart';
import '../../core/modes.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/shots.dart';

/// Pictures of one double exposure, and how they are mixed.
const doubleCount = Setting<num>('doubleCount', 2);
const doubleWay = Setting('doubleWay', 'film');
const cloneCount = Setting<num>('cloneCount', 3);

/// Pictures side by side in a grid, and how many seconds all of them take.
const fourAcross = Setting<num>('fourAcross', 2);
const fourSeconds = Setting<num>('fourSeconds', 1);

/// Five ways to mix, with their words.
const ways = {'film': 'Film', 'screen': 'Screen', 'lighten': 'Lighten', 'darken': 'Darken', 'average': 'Average'};

/// The shot that is growing: a double exposure, a clone, a pair, or many in one. Null when none was begun.
class Growing extends Notifier<Shot?> {
  Future<void> _turn = Future.value();
  bool _stop = false;

  @override
  Shot? build() => null;

  ManyShots get _many => ManyShots(ref);
  ModeRuns get _run => ref.read(runProvider.notifier);
  Map<String, Object?> get _settings => ref.read(settingsProvider);

  /// Presses wait for each other, so a quick finger loses none.
  Future<void> _inTurn(Future<void> Function() what) => _turn = _turn
      .then((_) => what())
      .onError((e, _) => ref.read(shooterProvider.notifier).say(e, Trouble.photoFailed));

  /// One more exposure on the picture. The first ones are seen through the next.
  Future<void> press(Layers layers, {required int want, Map<String, dynamic> more = const {}, bool through = true}) =>
      _inTurn(() async {
        final now = state;
        if (now == null) {
          final first = await _many.begin(layers, more: more);
          if (first == null) return;
          state = first;
          _run.put(ModeRun(have: 1, want: want));
          if (through) await _many.under(first);
          return;
        }
        final have = ref.read(runProvider).have;
        final next = await _many.take(now, have + 1);
        if (next == null) return;
        final last = have + 1 >= want;
        final grown = await _many.add(now, [next], last: last);
        if (last) return _end();
        state = grown;
        _run.put(ModeRun(have: have + 1, want: want));
        if (through) await _many.under(grown);
      });

  /// The other way of mixing, also for what is there already.
  void way(String way) {
    ref.read(settingsProvider.notifier).set(doubleWay, way);
    if (state == null) return;
    unawaited(
      _inTurn(() async {
        final now = state;
        if (now == null) return;
        state = await _many.grow(now, (l) => {...l, 'way': way}, last: false);
        await _many.under(state);
      }),
    );
  }

  /// A photo of the roll is the first exposure.
  Future<void> beginWith(Shot old) => _inTurn(() async {
    if (state != null) await _finish();
    final c = ref.read(chosenProvider);
    final plan = ref.read(shooterProvider.notifier).recipeNow(at: DateTime.now());
    if (c == null || plan == null) return;
    final r = await old.recipe();
    final shot = await ManyShots(ref).copyOf(
      old,
      plan
          .copyWith(
            rest: {
              for (final e in plan.rest.entries)
                if (e.key != 'cut' && e.key != 'mirror') e.key: e.value,
              if (r.rest['cut'] != null) 'cut': r.rest['cut'],
              if (r.rest['mirror'] == true) 'mirror': true,
            },
          )
          .withLayers({'kind': 'mix', 'way': _settings.pick(doubleWay), 'pictures': <Layers>[]}),
    );
    state = shot;
    _run.put(ModeRun(have: 1, want: _settings.pick(doubleCount).toInt()));
    await _many.under(shot);
  });

  /// Takes several by itself, spread over some seconds.
  Future<void> row(
    Layers layers, {
    required int want,
    required double seconds,
    Map<String, dynamic> more = const {},
  }) async {
    if (ref.read(runProvider).busy) {
      _stop = true;
      return;
    }
    _stop = false;
    final began = DateTime.now();
    _run.put(ModeRun(busy: true, want: want));
    try {
      final first = _many.begin(layers, more: more);
      _run.put(ModeRun(busy: true, have: 1, want: want));
      final shot = await first;
      if (shot == null) return;
      state = shot;
      final all = <Future<Layers?>>[];
      for (var i = 1; i < want && !_stop && ref.mounted; i++) {
        final due = Duration(milliseconds: (seconds * 1000 * i / (want - 1)).round());
        final wait = due - DateTime.now().difference(began);
        if (wait > Duration.zero) await Future<void>.delayed(wait);
        if (_stop || !ref.mounted) break;
        all.add(_many.take(shot, i + 1));
        _run.put(ModeRun(busy: true, have: i + 1, want: want));
      }
      final pictures = await all.wait;
      await _many.add(shot, [...pictures.nonNulls], last: true);
    } finally {
      state = null;
      if (ref.mounted) _run.end();
    }
  }

  Future<void> _end() async {
    state = null;
    _run.end();
    await _many.under(null);
  }

  Future<void> _finish() async {
    final now = state;
    if (now == null) return;
    await _many.grow(now, (l) => l, last: true);
    await _end();
  }

  /// Enough: what is there is the picture.
  Future<void> finish() {
    _stop = true;
    if (ref.read(runProvider).busy) return Future.value();
    return _inTurn(_finish);
  }

  /// Not this one: it goes into the bin.
  Future<void> drop() => _inTurn(() async {
    final now = state;
    if (now == null) return;
    await ref.read(shotsProvider.notifier).change(now.id, (s) => s.copyWith(gone: DateTime.now));
    await _end();
  });
}

final growingProvider = NotifierProvider<Growing, Shot?>(Growing.new);

/// The paper for several pictures, or the one of the camera when that has room for them.
Map<String, dynamic> paperFor(Ref ref, String kind, {int across = 2}) {
  final c = ref.read(chosenProvider);
  final now = c == null ? null : Extras.of(ref.read(settingsProvider)).recipe(c, now: DateTime.now())['frame'];
  final own = now is Part && now['kind'] == kind ? now : <String, Object?>{'kind': kind};
  return {
    'frame': {...own, if (across != 2) 'across': across},
  };
}

Future<void> pressDouble(Ref ref) {
  final s = ref.read(settingsProvider);
  return ref.read(growingProvider.notifier).press({
    'kind': 'mix',
    'way': s.pick(doubleWay),
  }, want: s.pick(doubleCount).toInt());
}

Future<void> pressClone(Ref ref) => ref.read(growingProvider.notifier).press({
  'kind': 'clone',
}, want: ref.read(settingsProvider).pick(cloneCount).toInt());

Future<void> pressHalf(Ref ref) =>
    ref.read(growingProvider.notifier).press({'kind': 'places'}, want: 2, more: paperFor(ref, 'half'), through: false);

Future<void> pressFour(Ref ref) {
  final s = ref.read(settingsProvider);
  final across = s.pick(fourAcross).toInt();
  return ref
      .read(growingProvider.notifier)
      .row(
        {'kind': 'places'},
        want: across * across,
        seconds: s.pick(fourSeconds).toDouble(),
        more: paperFor(ref, 'grid', across: across),
      );
}

void leaveGrowing(Ref ref) => unawaited(ref.read(growingProvider.notifier).finish());
