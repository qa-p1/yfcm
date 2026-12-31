import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yfcm/core/film/writer.dart';
import 'package:yfcm/core/moving.dart';

import '../help/app.dart';

void main() {
  test('finished pictures become a film that is whole or not there', () async {
    final places = tempPlaces();
    final folder = places.cache.path;
    final one = p.join(folder, '1.jpg');
    // One of the samples, large enough to be a picture of a film.
    await File('assets/samples/coffee.jpg').copy(one);
    final film = await writeFilm([one, one, one], pace: 8, to: p.join(folder, 'films', 'a.mp4'));
    expect(film.existsSync(), isTrue);
    expect(p.extension(film.path), '.${await FilmWriter.ending()}');
    expect(film.parent.listSync(), hasLength(1));

    final w = await FilmWriter.begin(p.join(folder, 'b.mov'), filmPlan(wide: 64, high: 48, rate: 48000));
    await w.picture(one, 0);
    await w.sound(List.filled(4800, 0.1));
    expect(File(w.path).existsSync(), isFalse);
    final made = await w.end();
    expect(made.frames, 1);
    expect(File(w.path).lengthSync(), made.bytes.toInt());
  });

  test('what was thrown away can still be made whole, and nonsense cannot', () async {
    final folder = tempPlaces().cache.path;
    final photo = p.absolute('assets/samples/coffee.jpg');
    final w = await FilmWriter.begin(p.join(folder, 'a.mov'), filmPlan(wide: 64, high: 48, kind: FilmKind.jpeg));
    for (var i = 0; i < 70; i++) {
      await w.picture(photo, i / 30);
    }
    await w.drop();
    final made = await FilmWriter.settle(w.path);
    expect(made.frames, greaterThan(30));
    expect(File(w.path).existsSync(), isTrue);
    await File('$folder/c.mov.part').writeAsString('a letter');
    await expectLater(FilmWriter.settle('$folder/c.mov'), throwsA(anything));
  });

  test('a film says its time with the zone', () {
    final t = filmTime(DateTime(2026, 12, 30, 20, 15));
    expect(t, matches(r'^2026-12-30T20:15:00[+-]\d\d:\d\d$'));
  });
}
