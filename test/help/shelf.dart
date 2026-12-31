import 'dart:io';

import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/samples.dart';
import 'package:yfcm/core/closet.dart';
import 'package:yfcm/core/shooter.dart';

final testCameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
final testSecrets = readCameras(File('assets/hidden.jsonl').readAsStringSync());

/// Samples that are asked for and never made, so that a page can be tested without a graphics card.
class QuietSamples extends Samples {
  QuietSamples(super.ref);
  final asked = <SampleOrder>[];

  @override
  File? ready(SampleOrder o) => null;
  @override
  Future<File?> make(SampleOrder o, {bool Function()? wants}) async {
    asked.add(o);
    return null;
  }
}

/// A camera that is not there.
class NoCapture implements Capture {
  @override
  Stream<CaptureState> get states => const Stream.empty();
  @override
  Stream<Press> get buttons => const Stream.empty();
  @override
  Stream<void> get moved => const Stream.empty();
  @override
  Stream<double> get tilt => const Stream.empty();
  @override
  Future<List<Lens>> lenses() async => const [];
  @override
  Future<void> open(Lens lens, int live, CaptureSettings settings) async {}
  @override
  Future<void> set(CaptureSettings settings) async {}
  @override
  Future<Taken> take(String folder) => throw UnimplementedError();
  @override
  Future<void> close() async {}
}

/// Everything a page of the shelf needs in a test.
List<dynamic> shelfOverrides({Capture? camera}) => [
  camerasProvider.overrideWith((_) => testCameras),
  secretCamerasProvider.overrideWith((_) => testSecrets),
  samplesProvider.overrideWith(QuietSamples.new),
  captureProvider.overrideWithValue(camera ?? NoCapture()),
];
