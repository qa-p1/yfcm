import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../bridge/api/cutting.dart' as rust;
import '../look/extras.dart';
import '../recipe.dart';
import '../rust.dart';
import '../shots.dart';

/// How one piece goes over into the next, by the names in `rust/core/src/cut.rs`.
enum JoinKind {
  cut('Cut'),
  fade('Fade'),
  dip('Dip to black'),
  flash('Flash'),
  burn('Light from the side'),
  holes('Burnt holes'),
  flare('Flare');

  const JoinKind(this.label);
  final String label;
}

typedef Join = ({JoinKind kind, double long});

const _plainJoin = (kind: JoinKind.cut, long: 0.5);

Join _join(Object? v) {
  final j = v as Part?;
  return (kind: JoinKind.values.asNameMap()[j?['kind']] ?? JoinKind.cut, long: j?.number('long', 0.5) ?? 0.5);
}

/// A part of one film. Its words are those of `Piece` in `rust/core/src/cut.rs`, and words that this version does not know
/// stay in it.
@immutable
class Piece {
  const Piece(this.all);
  final Part all;

  int get id => all.number('id').toInt();

  /// The name of its film in the folder of the shot.
  String get film => all['film']! as String;
  double get from => all.number('from');
  double get to => all.number('to');
  double get speed => all.number('speed', 1);

  /// Where in the piece (0 to 1), and how fast. Empty when it runs evenly.
  List<(double, double)> get ramp => [
    for (final r in (all['ramp'] as List?) ?? const [])
      if (r case [final num at, final num fast]) (at.toDouble(), fast.toDouble()),
  ];
  bool get back => all['back'] == true;
  Recipe? get recipe => all['recipe'] == null ? null : Recipe.read(jsonEncode(all['recipe']));
  List<Part> get places => [...?(all['places'] as List?)?.cast<Part>()];
  bool get whole => all['whole'] == true;
  int get quarters => all.number('quarters').toInt();
  bool get mirror => all['mirror'] == true;
  double get volume => all.number('volume', 1);
  bool get mute => all['mute'] == true;
  bool get keepsVoice => all['voice'] != false;
  Join get join => _join(all['join']);

  Piece put(String key, Object? value) => Piece(all.with_(key, value));
  Piece withRecipe(Recipe? r) => put('recipe', r == null ? null : jsonDecode(r.write()));
  Piece withJoin(Join j) => put('join', j.kind == JoinKind.cut ? null : {'kind': j.kind.name, 'long': j.long});

  String write() => jsonEncode(all);
}

/// Sound from a file of the person under the film.
@immutable
class Tune {
  const Tune(this.all);
  final Part all;
  int get id => all.number('id').toInt();
  String get file => all['file']! as String;
  String get name => (all['name'] as String?) ?? file;
  double get from => all.number('from');
  double get at => all.number('at');

  /// 0 is until the film ends.
  double get long => all.number('long');
  double get volume => all.number('volume', 1);
  double get fadeIn => all.number('fade_in');
  double get fadeOut => all.number('fade_out', 1);
  bool get again => all['again'] == true;
  Tune put(String key, Object? value) => Tune(all.with_(key, value));
}

/// How a film is cut. The films themselves are never touched.
@immutable
class Cut {
  const Cut(this.all);
  factory Cut.read(String s) => Cut(jsonDecode(s) as Part);

  /// All of one film as it is.
  factory Cut.whole(String film, double seconds, {double ratio = 0, Part more = const {}}) => Cut({
    'version': 1,
    'ratio': ratio,
    'pieces': [
      {'id': 1, 'film': film, 'from': 0.0, 'to': seconds, ...more},
    ],
  });

  final Part all;

  /// Width to height. 0 is the shape of the first piece.
  double get ratio => all.number('ratio');
  List<Piece> get pieces => [for (final e in (all['pieces'] as List?) ?? const []) Piece(e as Part)];
  List<Tune> get music => [for (final e in (all['music'] as List?) ?? const []) Tune(e as Part)];
  Join get open => _join(all['open']);
  Join get close => _join(all['close']);

  /// The next number for a piece or a tune.
  int get next => [0, for (final e in pieces) e.id, for (final e in music) e.id].reduce((a, b) => a > b ? a : b) + 1;

  Cut put(String key, Object? value) => Cut(all.with_(key, value));
  Cut withPieces(List<Piece> to) => put('pieces', [for (final e in to) e.all]);
  Cut withPiece(int i, Piece Function(Piece) how) =>
      withPieces([for (final (n, e) in pieces.indexed) n == i ? how(e) : e]);
  Cut withMusic(List<Tune> to) => put('music', to.isEmpty ? null : [for (final e in to) e.all]);
  Cut withEnd({Join? open, Join? close}) {
    Object? of(Join j) => j == _plainJoin || j.kind == JoinKind.cut ? null : {'kind': j.kind.name, 'long': j.long};
    var c = this;
    if (open != null) c = c.put('open', of(open));
    if (close != null) c = c.put('close', of(close));
    return c;
  }

  /// The files beside the original that it needs.
  Set<String> get files => {for (final e in pieces) e.film, for (final m in music) m.file};

  String write() => jsonEncode(all);
}

/// Films in the roll.
extension Films on Shot {
  /// It was cut, and is seen and shared as it was cut.
  bool get isCut => isFilm && rest['cut'] != null;
  File get cutFile => File(p.join(folder, 'cut.json'));

  /// The look is on the original already, and nothing without it was kept.
  static bool isBaked(Recipe r) => r.rest['baked'] == true;
}

/// How the films of a shot are developed where a piece says nothing.
Recipe filmBase(Recipe shot) =>
    Films.isBaked(shot) ? Recipe(camera: 'none', p: const {}, seed: shot.seed, strength: 0) : shot;

/// The cut of a shot: the one that was made, or all of it as it was filmed.
Future<Cut> cutOf(Shot shot) async {
  if (shot.cutFile.existsSync()) return Cut.read(await shot.cutFile.readAsString());
  return firstCut(shot);
}

/// All of the film as it was filmed: in the shape, the mirror and the zoom that the person saw.
Future<Cut> firstCut(Shot shot) async {
  await Rust.ready();
  final said = await rust.filmSaid(path: shot.originalPath);
  final r = await shot.recipe();
  final own = said.wide / said.high, baked = Films.isBaked(r);
  final shape = baked ? 0.0 : r.rest.number('shape');
  final zoom = baked ? 1.0 : r.rest.number('cut', 1);
  final slow = shot.rest['slow'];
  return Cut.whole(
    shot.original,
    said.seconds,
    ratio: shape > 0 && (shape / own - 1).abs() > 0.02 ? shape : 0,
    more: {
      if (!baked && r.rest['mirror'] == true) 'mirror': true,
      if (zoom > 1.001)
        'places': [
          {'size': 1 / zoom},
        ],
      if (slow is num && slow > 1) 'speed': 1 / slow,
    },
  );
}
