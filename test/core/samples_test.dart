// The order in which samples are made, and one of them with the real engine.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/samples.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';

import '../help/app.dart';
import '../help/shelf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProviderContainer c;
  setUp(() {
    final places = tempPlaces();
    c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(Settings.new),
        captureProvider.overrideWithValue(NoCapture()),
      ],
    );
    addTearDown(c.dispose);
    // The pictures come out of the app. In a test they lie in the project.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler('flutter/assets', (
      m,
    ) async {
      final name = Uri.decodeFull(String.fromCharCodes(m!.buffer.asUint8List(m.offsetInBytes, m.lengthInBytes)));
      final f = File(name);
      return f.existsSync() ? ByteData.sublistView(f.readAsBytesSync()) : null;
    });
  });

  test('the newest page first, each from its top, and nothing that nobody wants', () async {
    final samples = c.read(samplesProvider);
    final done = <String>[];
    Future<void> ask(int camera, String subject, {bool wants = true}) async {
      final f = await samples.make(sampleOf(testCameras[camera], subject, const {}, longest: 60), wants: () => wants);
      if (f != null) done.add(subject);
    }

    final first = [ask(0, 'canal'), ask(0, 'lane'), ask(0, 'house', wants: false)];
    await Future<void>.delayed(Duration.zero);
    final second = [ask(0, 'beach'), ask(0, 'cat')];
    await [...first, ...second].wait;
    expect(done, ['beach', 'cat', 'canal', 'lane']);
    expect(samples.made, 4);
    // Once made, it is there.
    final again = await samples.make(sampleOf(testCameras[0], 'cat', const {}, longest: 60));
    expect(again!.lengthSync(), greaterThan(500));
    expect(samples.made, 4);
  });

  test('a camera with its paper, a half frame and a wide one', () async {
    final samples = c.read(samplesProvider);
    for (final id in ['snap', 'half', 'wide']) {
      final f = await samples.make(
        sampleOf(testCameras.firstWhere((c) => c.id == id), 'coffee', const {}, longest: 120),
      );
      expect(f, isNotNull, reason: id);
    }
  });
}
