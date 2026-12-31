import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/albums.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/place.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/core/waiting.dart';
import 'package:yfcm/core/words_of_time.dart';
import 'package:yfcm/roll/sorting.dart';

import '../help/app.dart';

Shot shot(
  int i, {
  String camera = 'ruby',
  bool heart = false,
  DateTime? at,
  Map<String, Object?> rest = const {},
  List<String> albums = const [],
}) => Shot(
  id: 's$i',
  folder: '/tmp/s$i',
  taken: at ?? DateTime(2026, 5, 9 - i, 12),
  original: 'original.jpg',
  camera: camera,
  heart: heart,
  albums: albums,
  rest: rest,
);

void main() {
  final world = World.read(File('assets/world.map').readAsBytesSync());

  test('the small map knows coasts, borders and towns', () {
    expect(world.towns.length, greaterThan(7000));
    expect(world.ways[MapLine.land]!.length, greaterThan(1000));
    expect(world.ways[MapLine.land]!.every((w) => w.left >= -180.1 && w.right <= 180.1 && w.low >= -90.1), isTrue);
    expect(world.nameOf(const Spot(22.7196, 75.8577)), 'Indore, India');
    expect(world.nameOf(const Spot(32.31, 77.17)), startsWith('Near '));
    // Letters of two and three bytes came through.
    expect(world.towns.any((t) => t.name == 'São Paulo'), isTrue);
    expect(world.nameOf(const Spot(-48.9, -123.4)), '48.90 S, 123.40 W');
    expect(const Spot(22.7196, 75.8577).to(const Spot(28.6139, 77.2090)), closeTo(669, 6));
  });

  test('photos are put in order by day, camera, look, place and heart', () {
    final all = [
      shot(
        0,
        heart: true,
        rest: {
          'place': [22.72, 75.86],
        },
      ),
      shot(1, camera: 'gold'),
      shot(
        2,
        camera: 'ruby~2',
        rest: {
          'place': [22.70, 75.90, 550],
        },
      ),
      shot(3, camera: 'none'),
    ];
    List<(String, int)> by(SortBy how) => [
      for (final g in sorted(
        all,
        how,
        now: DateTime(2026, 5, 9),
        cameraName: (c) => {'ruby': 'ruby', 'gold': 'gold', 'ruby~2': 'my ruby'}[c]!,
        kindOf: (c) => {'ruby': 'compact', 'ruby~2': 'compact', 'gold': 'film'}[c],
        placeName: world.nameOf,
      ))
        (g.name, g.shots.length),
    ];
    expect(by(SortBy.day), [('Today', 1), ('Yesterday', 1), ('7 May', 1), ('6 May', 1)]);
    expect(by(SortBy.camera), [('ruby', 1), ('gold', 1), ('my ruby', 1), ('Without a camera', 1)]);
    expect(by(SortBy.look), [('Compact cameras', 2), ('Film', 1), ('As they were', 1)]);
    expect(by(SortBy.place), [('Indore, India', 2), ('Without a place', 2)]);
    expect(by(SortBy.heart), [('With a heart', 1), ('The others', 3)]);
  });

  test('days and sizes are said in plain words', () {
    final now = DateTime(2026, 5, 9);
    expect(spanWords(DateTime(2026, 5, 3), DateTime(2026, 5, 5, 23), now: now), '3 to 5 May');
    expect(spanWords(DateTime(2024, 5, 2), DateTime(2024, 4, 30), now: now), '30 April to 2 May 2024');
    expect(spanWords(DateTime(2025, 12, 30), DateTime(2026, 1, 2), now: now), '30 December 2025 to 2 January');
    expect((counted(1, 'photo'), counted(3, 'photo')), ('1 photo', '3 photos'));
    expect((sizeWords(1), sizeWords(5 << 20), sizeWords(3 << 30)), ('1 KB', '5.0 MB', '3.0 GB'));
  });

  group('albums', () {
    late Places places;
    late ProviderContainer c;

    Future<void> open(List<Shot> shots) async {
      places = tempPlaces();
      final index = <String, Object?>{};
      for (final s in shots) {
        final f = Directory('${places.shots.path}/2026/05/${s.id}')..createSync(recursive: true);
        File('${f.path}/original.jpg').writeAsBytesSync(tinyJpeg);
        File('${f.path}/shot.json').writeAsStringSync(jsonEncode(s.write()));
        index['2026/05/${s.id}'] = s.write();
      }
      places.file('index.json').writeAsStringSync(jsonEncode(index));
      c = ProviderContainer(overrides: [placesProvider.overrideWithValue(places)]);
      addTearDown(c.dispose);
      await c.read(shotsProvider.notifier).ready;
    }

    test('have a cover, can be trips, get other names, and leave their photos behind', () async {
      await open([
        shot(0, albums: ['Goa']),
        shot(1, albums: ['Goa', 'Family']),
        shot(2),
      ]);
      List<(String, int, bool, String?)> now() => [
        for (final a in c.read(albumsProvider)) (a.name, a.shots.length, a.trip, a.cover?.id),
      ];
      expect(now(), [('Goa', 2, false, 's0'), ('Family', 1, false, 's1')]);
      final how = c.read(albumsDoer);
      how.make('Hampta Pass', trip: true);
      how.cover('Goa', c.read(shotsProvider)[1]);
      c.read(albumProvider.notifier).open('Goa');
      expect(now(), [('Goa', 2, false, 's1'), ('Family', 1, false, 's1'), ('Hampta Pass', 0, true, null)]);
      await how.rename('Goa', 'Family');
      expect(now().first, ('Family', 2, false, 's1'));
      expect(c.read(albumProvider)!.name, 'Family');
      await how.dissolve('Family');
      expect(now(), [('Hampta Pass', 0, true, null)]);
      expect(c.read(albumProvider), isNull);
      expect(c.read(rollProvider).length, 3);
    });

    test('a developed roll of film stays together', () async {
      final film = DateTime(2026, 5, 7).toIso8601String();
      await open([
        for (var i = 0; i < 2; i++) shot(i, rest: {'waits': Wait(film: film, of: 2).write()}),
        shot(4),
      ]);
      await endRolls(c.read(shotsProvider.notifier), c.read(shotsProvider), 2);
      final roll = c.read(filmRollsProvider).single;
      expect(
        (roll.name, roll.shots.length, roll.cover!.id, roll.roll!.began),
        ('Roll of 2', 2, 's1', DateTime(2026, 5, 7)),
      );
      expect(c.read(waitsProvider), isEmpty);
    });
  });
}
