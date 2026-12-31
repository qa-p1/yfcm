import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/film/writer.dart';

/// Writes a small film of the sample pictures: `seconds` long, 10 pictures in a second, with a quiet tone.
Future<File> smallFilm(String to, {double seconds = 3, int wide = 160, int high = 120, bool sound = true}) async {
  final w = await FilmWriter.begin(
    to,
    filmPlan(wide: wide, high: high, fps: 10, kind: FilmKind.jpeg, rate: sound ? 8000 : 0),
  );
  const names = ['canal', 'coffee', 'meadow', 'night'];
  for (var i = 0; i < seconds * 10; i++) {
    await w.picture(p.absolute('assets/samples/${names[(i ~/ 5) % names.length]}.jpg'), i / 10);
    if (sound) await w.sound([for (var n = 0; n < 800; n++) (n % 20 - 10) / 60]);
  }
  await w.end();
  return File(to);
}

/// A roll with one film in it.
Future<String> filmInRoll(Places places, {double seconds = 3, String recipe = ''}) async {
  const id = '20240504-120000-000';
  final f = await Directory('${places.shots.path}/2024/05/$id').create(recursive: true);
  await smallFilm('${f.path}/original.mov', seconds: seconds);
  await File('${f.path}/recipe.json')
      .writeAsString(recipe.isEmpty ? '{"version":4,"camera":"none","p":{},"strength":0,"seed":1}' : recipe);
  final said = {
    'taken': '2024-05-04T12:00:00.000',
    'original': 'original.mov',
    'camera': 'none',
    'ratio': 4 / 3,
    'seen': 0,
    'saved': true,
  };
  await File('${f.path}/shot.json').writeAsString(jsonEncode(said));
  await places.file('index.json').writeAsString(jsonEncode({'2024/05/$id': said}));
  return id;
}
