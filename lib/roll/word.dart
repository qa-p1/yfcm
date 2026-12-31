import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/settings.dart';
import '../core/shots.dart';

/// Whether there is a word for a photo each day. Off until the person turns it on, and never a message.
const wordSetting = Setting('dayWord', false);

final wordsProvider = FutureProvider<List<String>>(
  (ref) async => (await rootBundle.loadString('assets/words.txt', cache: false)).trim().split('\n'),
);

/// The word of a day, the same for everybody. After a year they begin again.
String wordOf(DateTime day, List<String> words) =>
    words[DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(2026)).inDays % words.length];

extension Worded on Shot {
  /// The word that this photo was chosen for.
  String? get word => rest['word'] as String?;
}

bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Photos that were chosen for a word, the newest first.
final wordShotsProvider = Provider<List<Shot>>(
  (ref) => [
    for (final s in ref.watch(rollProvider))
      if (s.word != null) s,
  ],
);

/// Lets one photo stand for the word of its day. The one before gives it up.
Future<void> chooseFor(Shots shots, List<Shot> all, Shot chosen, String word) async {
  for (final s in all) {
    if (s.id != chosen.id && s.word != null && sameDay(s.taken, chosen.taken)) {
      await shots.change(s.id, (x) => x.copyWith(rest: {...x.rest}..remove('word')));
    }
  }
  await shots.change(chosen.id, (x) => x.copyWith(rest: {...x.rest, 'word': word}));
}
