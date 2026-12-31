// What Dart says to the camera of a phone, and what it makes of the answers.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/capture/native.dart';
import 'package:yfcm/core/capture/capture.dart';

import '../help/app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const door = MethodChannel('yfcm/capture');
  const lens = Lens(id: 'wide', side: Side.back, factor: 1);
  final asked = <MethodCall>[];
  late String folder;
  late bool withRaw;
  late NativeCapture camera;

  setUp(() {
    asked.clear();
    withRaw = true;
    folder = tempPlaces().data.path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(door, (call) async {
      asked.add(call);
      if (call.method != 'take') return null;
      File('$folder/original.jpg').writeAsBytesSync(tinyJpeg);
      File('$folder/original.dng').writeAsBytesSync(tinyJpeg);
      final raw = (call.arguments as Map)['raw'] == true && withRaw;
      return {'path': '$folder/original.jpg', if (raw) 'raw': '$folder/original.dng', 'quarters': 1};
    });
    camera = NativeCapture();
  });

  Future<Taken> take(ProAsk ask, {bool natural = false}) async {
    await camera.open(lens, 1, CaptureSettings(pro: ask, natural: natural));
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
      'yfcm/states',
      const StandardMethodCodec().encodeSuccessEnvelope({'status': 'running', 'raw': true, 'dark': true}),
      (_) {},
    );
    return camera.take(folder);
  }

  Map<Object?, Object?> said(String name) =>
      asked.lastWhere((c) => c.method == name).arguments as Map<Object?, Object?>;

  test('natural is the RAW alone, also in the dark', () async {
    final t = await take(const ProAsk(kind: PhotoKind.natural), natural: true);
    expect((t.path, t.raw, t.quarters), ('$folder/original.dng', null, 1));
    expect(File('$folder/original.jpg').existsSync(), false, reason: 'nobody would ever find it');
    expect(said('open')['fixed'], true);
  });

  test('RAW and photo are both kept, and RAW alone is alone', () async {
    final both = await take(const ProAsk(format: PhotoFormat.both));
    expect((both.path, both.raw), ('$folder/original.jpg', '$folder/original.dng'));
    expect(said('open')['fixed'], true, reason: 'nobody says which lens a RAW came from');
    final raw = await take(const ProAsk(format: PhotoFormat.raw));
    expect((raw.path, raw.raw), ('$folder/original.dng', null));
  });

  test('without a RAW the photo is still a photo', () async {
    withRaw = false;
    final t = await take(const ProAsk(kind: PhotoKind.natural), natural: true);
    expect((t.path, t.raw), ('$folder/original.jpg', null));
    expect((await take(const ProAsk())).path, '$folder/original.jpg');
    expect(said('take')['raw'], false);
    expect(said('open')['fixed'], false);
  });

  test('only what changed is said again', () async {
    await camera.open(lens, 1, const CaptureSettings());
    await camera.set(const CaptureSettings(zoom: 2));
    expect(said('set').containsKey('pro'), false);
    await camera.set(const CaptureSettings(zoom: 2, pro: ProAsk(iso: 400)));
    expect((said('set')['pro']! as Map)['iso'], 400);
  });
}
