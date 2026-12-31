import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/capture/hands.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/film/plays.dart';
import 'package:yfcm/core/film/reel.dart';
import 'package:yfcm/core/film/writer.dart';
import 'package:yfcm/core/recipe.dart';

import 'app.dart';

/// Films without an engine: it writes down what it is told, and puts small files where films would be.
class TestReel implements Reel {
  FilmStage? staged;
  Recipe? recipe;
  final orders = <ReelOrder>[];
  final saves = <({ReelOrder order, double before, double after})>[];
  final pauses = <bool>[];
  final rings = <double>[];
  double seconds = 0;
  String? trouble;
  bool on = false;

  static final _made = FilmMade(seconds: 2.5, frames: 75, bytes: BigInt.from(1000));

  @override
  Future<List<String>> kinds() async => const ['avc', 'jpeg'];
  @override
  Future<String> ending(String kind) async => 'mp4';
  @override
  Future<double> mbit(FilmPlan plan) async => 20;
  @override
  Future<void> stage(int id, FilmStage? stage, Recipe? recipe) async {
    staged = stage;
    this.recipe = recipe;
  }

  @override
  void words(int id, {String? date, int? battery}) {}
  @override
  Future<void> inset(int id, int other, List<double>? place, {bool half = false}) async => insets.add(place);
  final insets = <List<double>?>[];

  void _files(ReelOrder o) {
    for (final f in [o.looked, o.plain]) {
      if (f.isNotEmpty) File(f).writeAsStringSync('film');
    }
  }

  @override
  Future<void> begin(int id, ReelOrder order) async {
    orders.add(order);
    on = true;
    _files(order);
  }

  @override
  void pause(int id, {required bool on}) => pauses.add(on);
  @override
  ReelNow? now(int id) => !on
      ? null
      : ReelNow(seconds: seconds, frames: 1, lost: 0, paused: false, bytes: BigInt.from(100), trouble: trouble);
  @override
  Future<ReelMade> end(int id) async {
    on = false;
    return ReelMade(looked: _made, plain: orders.last.plain.isEmpty ? null : _made, lost: 0, trouble: trouble);
  }

  @override
  Future<void> ring(int id, {required double seconds, double fps = 30, int plainLongest = 1920}) async =>
      rings.add(seconds);
  @override
  double kept(int id) => 3;
  @override
  Future<RingMade> save(int id, ReelOrder order, {required double before, double after = 0}) async {
    saves.add((order: order, before: before, after: after));
    _files(order);
    return RingMade(looked: _made, plain: _made, moment: 2);
  }

  @override
  Future<void> picture(int id, {String looked = '', String plain = '', int longest = 1920}) async {
    for (final f in [looked, plain]) {
      if (f.isNotEmpty) File(f).writeAsBytesSync(photo);
    }
  }

  List<int> photo = tinyJpeg;

  @override
  void hearing({required double gain, required bool wind}) {}
  @override
  EarsNow? ears() => null;
}

/// A device that films in small steps and says yes to its microphone.
class TestHands implements FilmHands {
  TestHands({this.heard = Heard.yes, this.able});
  Heard heard;
  FilmCan? able;
  final wishes = <FeedWish?>[];
  final focused = <double>[];
  final asked = <bool>[];
  double? free;
  List<double>? open;

  @override
  Future<FilmCan> can(Lens lens) async =>
      able ?? const FilmCan(fastest: {720: 120, 1080: 60, 2160: 30}, steady: {'off', 'normal', 'strong'}, pulls: true);
  @override
  Future<void> ready(FeedWish? wish) async => wishes.add(wish);
  final sides = <int?>[];
  @override
  Future<void> both(int? live) async => sides.add(live);
  @override
  Future<List<Ear>> ears() async => const [(id: '', name: 'Usual')];
  @override
  Future<Heard> hear(String ear, {required bool ask, required bool listen}) async {
    asked.add(ask);
    return heard;
  }

  @override
  Future<void> deaf() async {}
  @override
  Future<double?> focus() async => stands;
  double stands = 0.5;
  @override
  Future<void> focusTo(double at) async => focused.add(stands = at);
  @override
  Future<int?> battery() async => 80;
  @override
  Future<double?> room(String folder) async => free;
  @override
  Future<void> beep() async {}
  @override
  Future<String?> chooseDisk() async => null;
  final voice = StreamController<String>.broadcast();
  @override
  Future<bool> understands() async => true;
  @override
  Stream<String> words() => voice.stream;
  @override
  Future<List<double>?> eyes(List<String> paths) async => open;
  @override
  Future<void> direct(
    String path, {
    required int short,
    required double fps,
    required String kind,
    required bool sound,
  }) async {
    direct_.add(kind);
    File(path).writeAsStringSync('film');
  }

  final direct_ = <String>[];
  @override
  Future<void> directPause({required bool on}) async => direct_.add('$on');
  @override
  Future<double> directEnd() async => 1;
}

/// A film that plays without pictures.
class TestPlayer implements FilmPlayer {
  final told = <String>[];
  bool on = false;
  double at = 0;
  double long = 4;
  Slow? part;

  @override
  Widget get view => const SizedBox(key: ValueKey('film plays'));
  @override
  Future<Playing> now() async => (on: on, at: at, seconds: long);
  @override
  Future<void> play({required bool on}) async {
    this.on = on;
    told.add(on ? 'play' : 'pause');
  }

  @override
  Future<void> seek(double to) async => at = to;
  @override
  Future<void> loud({required bool on}) async => told.add(on ? 'loud' : 'quiet');
  @override
  Future<void> slow(Slow? part) async => this.part = part;
  @override
  Future<void> close() async => told.add('close');
}

/// Puts a film into the roll as if it had been made.
void fillFilm(Places places, {double fps = 30, Map<String, Object?> more = const {}}) {
  final t = DateTime(2026, 12, 30, 12);
  final f = Directory('${places.shots.path}/2026/12/film')..createSync(recursive: true);
  for (final n in ['original.mov', 'film.mov']) {
    File('${f.path}/$n').writeAsStringSync('film');
  }
  File('${f.path}/view.jpg').writeAsBytesSync(tinyJpeg);
  File('${f.path}/recipe.json').writeAsStringSync('{"version":1,"camera":"ruby","p":{},"seed":1}');
  final said = {
    'taken': t.toIso8601String(),
    'original': 'original.mov',
    'camera': 'ruby',
    'ratio': 0.5625,
    'seen': 1,
    'saved': true,
    'looked': 'film.mov',
    'seconds': 4,
    'fps': fps,
    ...more,
  };
  File('${f.path}/shot.json').writeAsStringSync(jsonEncode(said));
  places.file('index.json').writeAsStringSync(jsonEncode({'2026/12/film': said}));
}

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
