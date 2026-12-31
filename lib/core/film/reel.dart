import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bridge/api/reel.dart' as rust;
import '../recipe.dart';
import 'writer.dart';

export '../bridge/api/reel.dart' show EarsNow, FilmStage, ReelMade, ReelNow, ReelOrder, RingMade;

/// Filming in the engine, for one live picture by its number. Tests put one here that only writes down what it is told.
class Reel {
  const Reel();

  Future<List<String>> kinds() => FilmWriter.kinds();
  Future<String> ending(String kind) => FilmWriter.ending(kind);

  /// Millions of bits in a second that suit a film.
  Future<double> mbit(FilmPlan plan) => FilmWriter.mbit(plan);

  /// The live picture in the size of a film, with what moves in the film camera of `recipe`. Null goes back to photos.
  Future<void> stage(int id, rust.FilmStage? stage, Recipe? recipe) =>
      rust.reelStage(id: id, stage: stage, recipe: recipe?.write() ?? '');

  /// The words of a recorder on the picture. Without a battery there are none.
  void words(int id, {String? date, int? battery}) => rust.reelWords(id: id, date: date, battery: battery);

  /// Lays another live picture on this one: left, top, wide, high from 0 to 1.
  Future<void> inset(int id, int other, List<double>? place, {bool half = false}) =>
      rust.reelInset(id: id, other: other, place: place == null ? null : Float32List.fromList(place), half: half);

  Future<void> begin(int id, rust.ReelOrder order) => rust.reelBegin(id: id, order: order);
  void pause(int id, {required bool on}) => rust.reelPause(id: id, on_: on);
  rust.ReelNow? now(int id) => rust.reelNow(id: id);
  Future<rust.ReelMade> end(int id) => rust.reelEnd(id: id);

  /// Keeps the last seconds in memory. 0 no longer does.
  Future<void> ring(int id, {required double seconds, double fps = 30, int plainLongest = 0}) =>
      rust.reelRing(id: id, seconds: seconds, fps: fps, plainLongest: plainLongest);
  double kept(int id) => rust.reelKept(id: id);
  Future<rust.RingMade> save(int id, rust.ReelOrder order, {required double before, double after = 0}) =>
      rust.reelSave(id: id, order: order, before: before, after: after);

  /// Writes what is on the stage now as a JPEG, and the same without its look.
  Future<void> picture(int id, {String looked = '', String plain = '', int longest = 4096}) =>
      rust.reelPicture(id: id, looked: looked, plain: plain, longest: longest);

  void hearing({required double gain, required bool wind}) => rust.earsSet(gain: gain, wind: wind);
  rust.EarsNow? ears() => rust.earsNow();
}

final reelProvider = Provider<Reel>((_) => const Reel());
