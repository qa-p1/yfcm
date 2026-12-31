import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:yfcm/core/bridge/api/scope.dart';
import 'package:yfcm/core/capture/capture.dart';

import 'app.dart';
import 'camera.dart';

/// A camera for tests that can do everything by hand, and writes down what it was asked.
class ProCamera extends TestCamera implements ProCapture {
  ProCamera({this.rows = true, this.quarters = 0, this.joinsNight = false});

  /// It takes several pictures with one press.
  final bool rows;
  final int quarters;

  /// Night needs help from yfcm.
  final bool joinsNight;
  final keysOn = <bool>[];
  final offered = <(List<String>, int)>[];
  final steps = <RowStep>[];
  final turned = StreamController<ButtonTurn>.broadcast();

  static const can = ProCan(
    iso: (32, 6400),
    shutter: (1 / 8000, 1),
    focus: true,
    apertures: [1.5, 2.4, 4],
    kelvin: (2000, 10000),
    tint: true,
    grey: true,
    meters: {...Meter.values},
    kinds: {...PhotoKind.values},
    formats: {...PhotoFormat.values},
    sizes: [12, 24, 48],
    closeUp: true,
  );

  @override
  Future<List<Lens>> lenses() async => [
    Lens(
      id: 'wide',
      side: Side.back,
      factor: 1,
      flash: true,
      raw: true,
      maxZoom: 15,
      pro: joinsNight ? const ProCan(kinds: {...PhotoKind.values}, joinsNight: true) : can,
    ),
    const Lens(id: 'ultra', side: Side.back, factor: 0.5, pro: can),
    const Lens(id: 'front', side: Side.front, factor: 1),
  ];

  @override
  Future<List<Taken>?> row(String folder, List<RowStep> all) async {
    if (!rows) return null;
    steps.addAll(all);
    return [
      for (final i in Iterable<int>.generate(all.length))
        Taken(
          (File('$folder/${i == 0 ? 'original' : i + 1}.jpg')..writeAsBytesSync(tinyJpeg)).path,
          quarters: quarters,
        ),
    ];
  }

  @override
  Future<(double, double)?> grey(List<double> middle) async => middle.first < 0.01 ? null : (4200.0, 10.0);
  @override
  Future<void> keys({required bool on}) async => keysOn.add(on);
  @override
  Stream<ButtonTurn> get turns => turned.stream;
  @override
  Future<void> offer(List<String> names, int now) async => offered.add((names, now));
}

ScopeNow counted({double blown = 0, double drowned = 0, List<double> middle = const [0.2, 0.2, 0.2]}) => ScopeNow(
  red: Uint32List.fromList(List.generate(256, (i) => i)),
  green: Uint32List.fromList(List.generate(256, (i) => 256 - i)),
  blue: Uint32List.fromList(List.generate(256, (i) => 40)),
  bright: Uint32List.fromList(List.generate(256, (i) => (i - 128).abs())),
  wave: Uint32List.fromList(List.generate(128 * 64, (i) => i % 7)),
  blown: blown,
  drowned: drowned,
  middle: Float32List.fromList(middle),
);
