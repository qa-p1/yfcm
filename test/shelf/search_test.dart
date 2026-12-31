import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/closet.dart';
import 'package:yfcm/core/samples.dart';
import 'package:yfcm/shelf/search.dart';
import 'package:yfcm/shelf/traits.dart';

void main() {
  final all = readCameras(File('assets/cameras.jsonl').readAsStringSync());
  final hidden = readCameras(File('assets/hidden.jsonl').readAsStringSync());
  List<String> ids(String typed) => [for (final c in search(all, typed)) c.id];

  test('nothing typed is everything, in the order of the file', () {
    expect(ids('  '), [for (final c in all) c.id]);
  });

  test('a name comes first, also while it is typed', () {
    expect(ids('ruby').first, 'ruby');
    expect(ids('mari').first, 'marigold');
    expect(ids('snap m').first, 'mini');
  });

  test('years, beginnings of years and decades', () {
    expect(search(all, '1986').map((c) => c.year).toSet(), {1986});
    expect(search(all, '198').every((c) => c.year ~/ 10 == 198), isTrue);
    expect(search(all, '90s').every((c) => c.year ~/ 10 == 199), isTrue);
    expect(search(all, '2010s').map((c) => c.id), contains('ruby'));
    expect(search(all, '1860').single.id, 'plate');
  });

  test('what people look for: moods, things, colours, kinds', () {
    expect(ids('night'), containsAll(['neon', 'skyline', 'noir', 'party']));
    expect(ids('food'), containsAll(['biscuit', 'fern', 'honey']));
    expect(ids('Café'), containsAll(['honey', 'biscuit']));
    expect(ids('film').length, greaterThan(30));
    expect(ids('pink'), containsAll(['lilac', 'clip']));
    expect(ids('black and white').toSet(), containsAll(['press', 'noir', 'slate', 'ink']));
    // Two words narrow it down.
    expect(ids('night film').length, lessThan(ids('night').length));
    expect(ids('zebra'), isEmpty);
  });

  test('each camera has words and five different samples that exist', () {
    for (final c in [...all, ...hidden]) {
      expect(c.words, isNotEmpty, reason: c.id);
      expect(c.seen.toSet().length, 5, reason: c.id);
      for (final s in c.seen) {
        expect(File('assets/samples/$s.jpg').existsSync(), isTrue, reason: s);
        expect(subjects.keys, contains(s));
      }
      expect(traits(c), isNotEmpty, reason: c.id);
      expect(kinds.keys, contains(c.group));
    }
  });

  test('the hidden ones are apart from the 88', () {
    expect(all.length, 88);
    expect(hidden.length, 3);
    expect({for (final c in all) c.id}.intersection({for (final c in hidden) c.id}), isEmpty);
  });

  test('another camera each day, and all of them before one comes again', () {
    final from = DateTime(2026, 12, 30);
    // A round begins on a day of its own.
    var day = from;
    while (DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay % 88 != 0) {
      day = day.add(const Duration(days: 1));
    }
    final seen = {
      for (var i = 0; i < 88; i++) cameraOfDay(all, DateTime(day.year, day.month, day.day + i, i % 24))!.id,
    };
    expect(seen.length, 88);
    expect(cameraOfDay(all, DateTime(2027, 1, 1, 0, 5)), cameraOfDay(all, DateTime(2027, 1, 1, 23)));
    // Putting others away does not change the one of today, and putting this one away gives another.
    final now = DateTime(2027), today = cameraOfDay(all, now)!, tomorrow = cameraOfDay(all, DateTime(2027, 1, 2))!;
    expect(cameraOfDay(all, now, away: [tomorrow.id]), today);
    expect(cameraOfDay(all, now, away: [today.id]), tomorrow);
  });
}
