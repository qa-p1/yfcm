import 'dart:math';

import 'package:flutter/foundation.dart';

import '../core/moving.dart';
import '../core/seen.dart';
import '../core/shots.dart';
import 'word.dart';

// What a year looked like and how somebody takes photos. Counted when the page is opened, and written down nowhere.

/// Taken here: not brought in from elsewhere and not laid out of others.
bool _taken(Shot s) => !s.rest.containsKey('from') && !s.isPage;

/// The numbers of one person.
@immutable
class Mine {
  const Mine({
    this.photos = 0,
    this.films = 0,
    this.hearts = 0,
    this.days = 0,
    this.since,
    this.cameras = const [],
    this.hours = const [],
    this.best,
    this.light = (0, 0, 0),
  });

  factory Mine.of(List<Shot> all, Map<String, Seen> seen) {
    final shots = all.where(_taken).toList();
    if (shots.isEmpty) return const Mine();
    final cameras = <String, int>{}, days = <DateTime, int>{};
    final hours = List.filled(24, 0);
    var films = 0, hearts = 0, bright = 0, middle = 0, dark = 0;
    for (final s in shots) {
      if (s.isFilm) films++;
      if (s.heart) hearts++;
      if (s.camera != 'none') {
        // A version of a camera is still that camera.
        final id = s.camera.split('~').first;
        cameras[id] = (cameras[id] ?? 0) + 1;
      }
      hours[s.taken.hour]++;
      final day = DateTime(s.taken.year, s.taken.month, s.taken.day);
      days[day] = (days[day] ?? 0) + 1;
      // How much the sensor had to help says how much light there was, whatever a look did to the photo later.
      switch (seen[s.id]?.iso) {
        case null:
          break;
        case < 200:
          bright++;
        case < 800:
          middle++;
        default:
          dark++;
      }
    }
    final best = days.entries.reduce((a, b) => b.value > a.value ? b : a);
    return Mine(
      photos: shots.length - films,
      films: films,
      hearts: hearts,
      days: days.length,
      since: shots.map((s) => s.taken).reduce((a, b) => a.isBefore(b) ? a : b),
      cameras: [for (final e in cameras.entries) (e.key, e.value)]..sort((a, b) => b.$2.compareTo(a.$2)),
      hours: hours,
      best: best.value > 1 ? (best.key, best.value) : null,
      light: (bright, middle, dark),
    );
  }

  final int photos;
  final int films;
  final int hearts;

  /// Days with a photo.
  final int days;
  final DateTime? since;

  /// Ids with how often, the most used one first.
  final List<(String, int)> cameras;

  /// How many in each hour of the day.
  final List<int> hours;

  /// The day with the most photos.
  final (DateTime, int)? best;

  /// Taken in bright light, indoors or in shade, and in little light, as far as the photos say.
  final (int, int, int) light;

  /// The hour around which most photos were taken. Neighbours count too, so one lucky minute does not decide.
  int? get hour {
    if (hours.isEmpty) return null;
    int around(int h) => hours[(h + 23) % 24] + 2 * hours[h] + hours[(h + 1) % 24];
    return List.generate(24, (h) => h).reduce((a, b) => around(b) > around(a) ? b : a);
  }
}

/// The years that have photos, the newest first.
List<int> yearsOf(List<Shot> shots) => {for (final s in shots) s.taken.year}.toList()..sort((a, b) => b.compareTo(a));

@immutable
class Month {
  const Month(this.month, this.count, this.picks);
  final int month;
  final int count;

  /// Those that are shown, the oldest first.
  final List<Shot> picks;
}

/// One year in pictures.
@immutable
class YearOf {
  const YearOf(this.year, this.months, this.cover, this.shots);

  factory YearOf.of(
    int year,
    List<Shot> all,
    Map<String, Seen> seen, {
    int most = 6,
    double blurred = double.infinity,
    bool wide = false,
  }) {
    final shots = [
      for (final s in all)
        if (s.taken.year == year && s.seen > 0) s,
    ];
    double worth(Shot s) {
      final e = seen[s.id];
      return (s.heart ? 10 : 0) +
          (s.word != null ? 2 : 0) +
          (s.isPage ? 1 : 0) +
          // Colour and people make a photo that one likes to see again. Blur does the opposite.
          (e == null ? 0 : min(e.chroma, 0.3) * 3 + ((e.faces ?? 0) > 0 ? 1 : 0) - (e.edge > blurred ? 6 : 0));
    }

    Shot? cover;
    final months = <Month>[];
    for (var m = 1; m <= 12; m++) {
      final here = shots.where((s) => s.taken.month == m).toList();
      if (here.isEmpty) continue;
      final picks = <Shot>[];
      final order = {for (final (i, s) in here.indexed) s.id: i};
      here.sort((a, b) {
        final w = worth(b).compareTo(worth(a));
        return w == 0 ? order[a.id]!.compareTo(order[b.id]!) : w;
      });
      // First one of each day, then more of the same days, and never two of one minute.
      for (final apart in [const Duration(hours: 20), const Duration(minutes: 1)]) {
        for (final s in here) {
          if (picks.length >= most) break;
          if (picks.every((x) => x.taken.difference(s.taken).abs() > apart)) picks.add(s);
        }
      }
      // The cover lies on a wide page and stands on a phone.
      double fits(Shot s) => worth(s) + ((s.ratio > 1) == wide ? 4 : 0);
      for (final s in picks) {
        if (cover == null || fits(s) > fits(cover)) cover = s;
      }
      months.add(Month(m, here.length, picks..sort((a, b) => a.taken.compareTo(b.taken))));
    }
    return YearOf(year, months, cover, shots);
  }

  final int year;
  final List<Month> months;
  final Shot? cover;
  final List<Shot> shots;

  List<Shot> get picks => [for (final m in months) ...m.picks];

  /// The best of each month, for one page: the cover, then those with a heart, then the others, as the year went.
  List<Shot> best(int n) {
    final all = <Shot>{?cover};
    for (var i = 0; all.length < n && months.any((m) => i < m.picks.length); i++) {
      for (final m in months) {
        final hearts = [...m.picks.where((s) => s.heart), ...m.picks.where((s) => !s.heart)];
        if (i < hearts.length && all.length < n) all.add(hearts[i]);
      }
    }
    return all.toList()..sort((a, b) => a.taken.compareTo(b.taken));
  }
}

/// Puts photos into rows of the same width without cutting any: each row is as high as its photos need.
List<(double, List<T>)> rowsOf<T>(
  List<T> all,
  double Function(T) ratio,
  double wide, {
  double high = 200,
  double gap = 4,
  double most = 1.7,
}) {
  final out = <(double, List<T>)>[];
  var row = <T>[], sum = 0.0;
  void end() {
    // A row that is not full does not become a giant.
    out.add((min((wide - gap * (row.length - 1)) / sum, high * most), row));
    row = [];
    sum = 0;
  }

  for (final x in all) {
    row.add(x);
    sum += ratio(x);
    if ((wide - gap * (row.length - 1)) / sum <= high * 1.15) end();
  }
  if (row.isNotEmpty) end();
  return out;
}
