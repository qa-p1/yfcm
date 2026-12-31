import 'dart:convert';
import 'dart:io';
import 'dart:math';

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

  /// So much of the film has to stay, or nobody would see the piece.
  double get least => 0.12 * max(1, speed);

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

  /// The moment whose picture stands for the film. Null is up to yfcm.
  double? get cover => (all['cover'] as num?)?.toDouble();

  /// Nothing was cut away or changed: the file is what is seen.
  bool get isAll {
    final e = pieces.first;
    return pieces.length == 1 &&
        music.isEmpty &&
        ratio == 0 &&
        const {'id', 'film', 'from', 'to'}.containsAll(e.all.keys) &&
        e.from == 0;
  }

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

  /// Nothing is heard, neither films nor music.
  bool get isSilent => music.isEmpty && pieces.every((e) => e.mute || e.volume == 0);

  /// The piece stands somewhere else in the line.
  Cut moved(int from, int to) {
    final all = [...pieces];
    all.insert(to.clamp(0, all.length - 1), all.removeAt(from));
    return withPieces(all);
  }

  /// Nothing is left out of the last one: a film has at least one piece.
  Cut without(int i) => pieces.length < 2 ? this : withPieces([...pieces]..removeAt(i));
  Cut twice(int i) => withPieces([...pieces]..insert(i + 1, pieces[i].put('id', next)));

  /// The look of one piece, or of all of them.
  Cut dressed(Recipe r, {int? only}) =>
      withPieces([for (final (i, e) in pieces.indexed) only == null || only == i ? e.withRecipe(r) : e]);

  /// Moves an end of a piece by seconds of its film. `most` is how long that film is.
  Cut trimmed(int i, {required bool start, required double by, required double most}) => withPiece(i, (e) {
    // Backwards the end of the film is seen first.
    final low = start != e.back;
    return low
        ? e.put('from', (e.from + by).clamp(0, max(0, e.to - e.least)).toDouble())
        : e.put('to', (e.to + by).clamp(min(most, e.from + e.least), most).toDouble());
  });

  /// The files beside the original that it needs.
  Set<String> get files => {for (final e in pieces) e.film, for (final m in music) m.file};

  String write() => jsonEncode(all);
}

/// Films in the roll.
extension CutShot on Shot {
  /// It was cut, and is seen and shared as it was cut.
  bool get isCut => isFilm && rest['cut'] != null;
  File get cutFile => File(p.join(folder, 'cut.json'));

  /// The look is on the original already, and nothing without it was kept.
  static bool isBaked(Recipe r) => r.rest['baked'] == true;
}

/// How the films of a shot are developed where a piece says nothing.
Recipe filmBase(Recipe shot) =>
    CutShot.isBaked(shot) ? Recipe(camera: 'none', p: const {}, seed: shot.seed, strength: 0) : shot;

/// The cut of a shot: the one that was made, or all of it as it was filmed.
Future<Cut> cutOf(Shot shot) async {
  if (shot.cutFile.existsSync()) return Cut.read(await shot.cutFile.readAsString());
  return firstCut(shot);
}

/// All of the film as it was filmed: in the shape, the mirror and the zoom that the person saw.
/// Of a live photo it is the film beside it.
Future<Cut> firstCut(Shot shot) async {
  await Rust.ready();
  final name = shot.isFilm ? shot.original : shot.film!;
  final said = await rust.filmSaid(path: p.join(shot.folder, name));
  final r = await shot.recipe();
  final own = said.wide / said.high, baked = CutShot.isBaked(r);
  final shape = baked ? 0.0 : r.rest.number('shape');
  final zoom = baked ? 1.0 : r.rest.number('cut', 1);
  var c = Cut.whole(
    name,
    said.seconds,
    ratio: shape > 0 && (shape / own - 1).abs() > 0.02 ? shape : 0,
    more: {
      if (!baked && r.rest['mirror'] == true) 'mirror': true,
      if (zoom > 1.001)
        'places': [
          {'size': 1 / zoom},
        ],
    },
  );
  // A part that the roll plays slowly is a slow piece.
  if (shot.rest['slow'] case {'from': final num from, 'to': final num to, 'times': final num times} when times > 1) {
    for (final t in [to.toDouble(), from.toDouble()]) {
      if (rust.cutSplit(doc: c.write(), t: t) case final split?) c = Cut.read(split);
    }
    c = c.withPiece(from > 0.03 && c.pieces.length > 1 ? 1 : 0, (e) => e.put('speed', 1 / times));
  }
  return c;
}

/// The part of a cut film from one moment to another, as a cut of its own.
Cut partOf(Cut cut, double from, double to) {
  var c = cut;
  // Behind first, so that the times before it stay.
  for (final (t, behind) in [(to, true), (from, false)]) {
    if (rust.cutSplit(doc: c.write(), t: t) case final split?) c = Cut.read(split);
    final spans = rust.cutLine(doc: c.write()).spans;
    final keep = {
      for (final s in spans)
        if (behind ? s.begins + s.lead < t - 0.03 : s.begins + s.long > t + 0.03) s.piece,
    };
    if (keep.isEmpty) continue;
    c = c.withPieces([
      for (final (i, e) in c.pieces.indexed)
        if (keep.contains(i)) e,
    ]);
  }
  if (from > 0.03) c = c.withPiece(0, (e) => e.withJoin(const (kind: JoinKind.cut, long: 0.5)));
  return c
      .withEnd(
        open: from > 0.03 ? const (kind: JoinKind.cut, long: 0.5) : null,
        close: const (kind: JoinKind.cut, long: 0.5),
      )
      .withMusic([
        for (final m in c.music)
          if (m.at < to) m.at >= from ? m.put('at', m.at - from) : m.put('at', 0.0).put('from', m.from + from - m.at),
      ]);
}
