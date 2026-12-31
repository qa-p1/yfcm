import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cameras.dart';
import 'settings.dart';
import 'shots.dart';

// Games for people who miss the wait. All are off at first, and every wait can be ended at once. A shot and its finished
// picture are on the disk from the first moment, only the showing waits.

/// How many shots a roll has before it is developed. 0 is no limit.
const filmSetting = Setting<num>('film', 0);

/// When photos appear: `off`, `hour`, `tonight` or `tomorrow`.
const waitSetting = Setting('wait', 'off');

/// Photos of instant cameras fade in.
const fadeSetting = Setting('fade', false);

/// What a shot waits for.
@immutable
class Wait {
  const Wait({this.until, this.film, this.of = 0});
  static Wait? read(Shot s) => switch (s.rest['waits']) {
    final Map<String, Object?> j => Wait(
      until: j['until'] is String ? DateTime.tryParse(j['until']! as String) : null,
      film: j['film'] as String?,
      of: ((j['of'] as num?) ?? 0).toInt(),
    ),
    _ => null,
  };

  final DateTime? until;

  /// The roll it is on, and how many shots that has.
  final String? film;
  final int of;

  Map<String, Object?> write() => {'until': ?until?.toIso8601String(), if (film != null) 'film': film, 'of': of};
}

/// The roll of film that a shot was on, kept after the roll was developed, so that its photos stay together.
@immutable
class FilmRoll {
  const FilmRoll(this.id, this.of);
  static FilmRoll? read(Shot s) => switch (s.rest['roll']) {
    {'id': final String id, 'of': final num of} => FilmRoll(id, of.toInt()),
    _ => null,
  };

  /// When its first photo was taken.
  final String id;

  /// How many photos it has room for.
  final int of;

  DateTime? get began => DateTime.tryParse(id);
  Map<String, Object?> write() => {'id': id, 'of': of};

  @override
  bool operator ==(Object other) => other is FilmRoll && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

/// When a photo of now appears, or null for at once.
DateTime? dueAt(String how, DateTime now) {
  final day = DateTime(now.year, now.month, now.day);
  return switch (how) {
    'hour' => now.add(const Duration(hours: 1)),
    // Late in the evening, tonight is midnight.
    'tonight' => now.hour < 21 ? day.copyWith(hour: 21) : DateTime(now.year, now.month, now.day + 1),
    'tomorrow' => DateTime(now.year, now.month, now.day + 1, 9),
    _ => null,
  };
}

/// What goes into the file of a new shot, or nothing when no game is on.
Map<String, Object?> waitsFor(Map<String, Object?> settings, List<Shot> shots, DateTime now) {
  final of = settings.pick(filmSetting).toInt();
  final until = dueAt(settings.pick(waitSetting), now);
  if (of <= 0 && until == null) return const {};
  String? film;
  if (of > 0) {
    film = filmOf(shots, of) ?? now.toIso8601String();
  }
  return {'waits': Wait(until: until, film: film, of: of).write()};
}

/// The roll of [of] shots that has room left.
String? filmOf(List<Shot> shots, int of) {
  for (final s in shots) {
    final w = Wait.read(s);
    if (w?.film == null || w!.of != of) continue;
    return onFilm(shots, w.film!) < of ? w.film : null;
  }
  return null;
}

/// How many shots are on a roll.
int onFilm(List<Shot> shots, String film) => shots.where((s) => Wait.read(s)?.film == film).length;

/// Takes the shots off their roll that need it no longer: those on a full one, which stays developed also when a photo of it
/// is deleted, and those on one that never gets full, because the person now takes rolls of another size or none at all.
/// When they also wait for a time, they go on waiting for that.
Future<void> endRolls(Shots shots, List<Shot> all, int of) async {
  final on = _counts(all);
  for (final s in all) {
    final w = Wait.read(s);
    if (w?.film == null || (w!.of == of && on[w.film]! < w.of)) continue;
    await shots.change(
      s.id,
      (x) => x.copyWith(
        rest: {
          for (final e in x.rest.entries)
            if (e.key != 'waits') e.key: e.value,
          if (w.until != null) 'waits': Wait(until: w.until).write(),
          'roll': FilmRoll(w.film!, w.of).write(),
        },
      ),
    );
  }
}

/// How many shots are on each roll.
Map<String, int> _counts(List<Shot> shots) {
  final on = <String, int>{};
  for (final s in shots) {
    if (Wait.read(s)?.film case final f?) on[f] = (on[f] ?? 0) + 1;
  }
  return on;
}

/// The shots that are not shown yet. It looks again when the next one is due.
final waitsProvider = Provider<Set<String>>((ref) {
  final all = ref.watch(shotsProvider), now = DateTime.now();
  final some = [
    for (final s in all)
      if (s.rest.containsKey('waits')) s,
  ];
  if (some.isEmpty) return const {};
  final on = _counts(some);
  final waits = {
    for (final s in some)
      if (Wait.read(s) case final w?)
        if ((w.until?.isAfter(now) ?? false) || (w.film != null && on[w.film]! < w.of)) s.id,
  };
  final next = [
    for (final s in some)
      if (Wait.read(s)?.until case final u? when u.isAfter(now)) u,
  ]..sort();
  if (next.isNotEmpty) {
    // A timer can sleep with the device, so it looks at least every minute.
    final left = next.first.difference(now) + const Duration(milliseconds: 50);
    final t = Timer(left < const Duration(minutes: 1) ? left : const Duration(minutes: 1), ref.invalidateSelf);
    ref.onDispose(t.cancel);
  }
  return waits;
});

/// Whether the newest photo is one that waits. Then its place on the camera page shows how long, and not an older photo.
final newestWaitsProvider = Provider<bool>((ref) {
  final waits = ref.watch(waitsProvider);
  if (waits.isEmpty) return false;
  return waits.contains(ref.watch(shotsProvider.select((l) => l.where((s) => s.gone == null).firstOrNull?.id)));
});

/// Ends the wait of these shots now.
Future<void> developNow(Shots shots, Iterable<Shot> which) async {
  for (final s in which) {
    await shots.change(
      s.id,
      (x) => x.copyWith(
        rest: {
          for (final e in x.rest.entries)
            if (e.key != 'waits') e.key: e.value,
          if (Wait.read(x) case Wait(:final film?, :final of)) 'roll': FilmRoll(film, of).write(),
        },
      ),
    );
  }
}

/// `in 40 minutes`, `at 21:00`, `tomorrow at 9:00`.
String dueWords(DateTime due, DateTime now) {
  final left = due.difference(now);
  if (left.inMinutes < 1) return 'in a moment';
  if (left.inMinutes < 60) return left.inMinutes == 1 ? 'in a minute' : 'in ${left.inMinutes} minutes';
  final time = '${due.hour}:${'${due.minute}'.padLeft(2, '0')}';
  if (due.hour == 0 && due.minute == 0) return 'at midnight';
  return DateTime(due.year, due.month, due.day) == DateTime(now.year, now.month, now.day)
      ? 'at $time'
      : 'tomorrow at $time';
}

/// A photo of an instant camera while its picture comes: how far it is, 0 to 1.
class Fading extends Notifier<Map<String, double>> {
  Timer? _clock;

  /// Seconds from grey to finished when nobody shakes.
  static const seconds = 80.0;
  static const _beat = Duration(milliseconds: 100);

  @override
  Map<String, double> build() {
    ref.onDispose(() => _clock?.cancel());
    return const {};
  }

  void begin(String id) {
    state = {...state, id: 0};
    _clock ??= Timer.periodic(_beat, (_) => _on(_beat.inMilliseconds / 1000 / seconds));
  }

  void _on(double by) {
    state = {
      for (final e in state.entries)
        if (e.value < 1) e.key: (e.value + by).clamp(0, 1),
    };
    if (state.isEmpty) {
      _clock?.cancel();
      _clock = null;
    }
  }

  /// One shake, 0 to 1 strong. A dozen good ones and it is there.
  void shake(double much) {
    if (state.isNotEmpty) _on(0.03 + 0.07 * much.clamp(0, 1));
  }

  void atOnce(String id) => state = {
    for (final e in state.entries)
      if (e.key != id) e.key: e.value,
  };
}

final fadingProvider = NotifierProvider<Fading, Map<String, double>>(Fading.new);

/// Whether a photo of this camera fades in.
bool fades(Camera c, Map<String, Object?> settings) =>
    settings.pick(fadeSetting) && (c.group == 'instant' || (c.frame?.startsWith('instant') ?? false));
