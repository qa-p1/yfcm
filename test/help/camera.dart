import 'dart:async';
import 'dart:io';

import 'package:yfcm/core/bridge/api/live.dart' as rust;
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/recipe.dart';

import 'app.dart';

/// A camera made for tests, with two lenses at the back and one at the front.
class TestCamera implements Capture {
  final _states = StreamController<CaptureState>.broadcast();
  final told = <CaptureSettings>[];
  int taken = 0;

  void says(CaptureState now) => _states.add(now);
  @override
  Stream<CaptureState> get states => _states.stream;
  @override
  Stream<Press> get buttons => const Stream.empty();
  @override
  Stream<void> get moved => const Stream.empty();
  @override
  Stream<double> get tilt => const Stream.empty();
  @override
  Future<List<Lens>> lenses() async => const [
    Lens(id: 'wide', side: Side.back, factor: 1, flash: true, maxZoom: 15, fastest: 120, pairs: true),
    Lens(id: 'ultra', side: Side.back, factor: 0.5),
    Lens(id: 'front', side: Side.front, factor: 1),
  ];
  @override
  Future<void> open(Lens lens, int live, CaptureSettings settings) async {
    told.add(settings);
    _states.add(const CaptureState(status: CaptureStatus.running, wide: 4000, high: 3000, quarters: 1));
  }

  @override
  Future<void> set(CaptureSettings settings) async => told.add(settings);
  @override
  Future<Taken> take(String folder) async {
    taken++;
    File('$folder/original.jpg').writeAsBytesSync(tinyJpeg);
    return Taken('$folder/original.jpg', quarters: 0);
  }

  @override
  Future<void> close() async {}
}

/// A live picture that writes down what it is told.
class TestLive implements LivePicture {
  final looks = <({Recipe recipe, rust.Comes comes, int ms})>[];
  final sides = <({Recipe? recipe, double at})>[];
  final lines = <double>[];
  final shapes = <rust.LiveShape>[];

  Recipe get now => looks.last.recipe;

  @override
  int get id => 1;
  @override
  int get texture => 1;
  @override
  rust.LiveNumbers? get numbers => null;
  @override
  Future<void> look(Recipe recipe, {rust.Comes comes = rust.Comes.atOnce, int ms = 0}) async =>
      looks.add((recipe: recipe, comes: comes, ms: ms));
  @override
  Future<void> beside(Recipe? recipe, double at) async => sides.add((recipe: recipe, at: at));
  @override
  Future<void> line(double at) async => lines.add(at);
  @override
  Future<void> still(String to, {int longest = 1200}) async => File(to).writeAsBytesSync(tinyJpeg);
  @override
  Future<void> shape(rust.LiveShape shape) async => shapes.add(shape);
  @override
  Future<void> close() async {}
}
