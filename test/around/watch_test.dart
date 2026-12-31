
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/around/remote/host.dart';
import 'package:yfcm/around/remote/watch.dart';
import 'package:yfcm/core/bridge/api/live.dart' show LiveShape;
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/near/near.dart';
import 'package:yfcm/core/recipe.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';

import '../help/app.dart';
import '../help/camera.dart';
import '../help/shelf.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Rust.loaded);

  test('a message to a watch comes back as it was, and rubbish is nothing', () {
    final m = unpackWatch(packWatch({'kind': 'x', 'n': 3}, Uint8List.fromList([1, 2, 3])))!;
    expect((m.kind, m.head['n']), ('x', 3));
    expect(m.bytes, [1, 2, 3]);
    for (final bad in [
      <int>[],
      [0, 0],
      [0, 0, 9, 9, 1],
      [0, 0, 0, 1, 65],
      [0, 0, 0, 2, 91, 93],
    ]) {
      expect(unpackWatch(Uint8List.fromList(bad)), isNull, reason: '$bad');
    }
  });

  test('a watch that says hello sees the live picture, shoots and chooses, and nothing goes on without it', () async {
    final camera = TestCamera();
    final phone = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(tempPlaces()),
        settingsProvider.overrideWith(Settings.new),
        openLiveProvider.overrideWithValue((LiveShape _, Recipe _) async => TestLive()),
        glimpseProvider.overrideWithValue((_, _) async => tinyJpeg),
        ...shelfOverrides(camera: camera).cast(),
      ],
    );
    addTearDown(phone.dispose);
    late MockStreamHandlerEventSink wrist;
    final got = <NearMessage>[];
    binding.defaultBinaryMessenger
      ..setMockStreamHandler(watchHears, MockStreamHandler.inline(onListen: (_, to) => wrist = to))
      ..setMockMethodCallHandler(watchDoor, (call) async {
        if (call.method == 'say') got.add(unpackWatch(call.arguments as Uint8List)!);
        return null;
      });
    void say(Map<String, Object?> m) => wrist.success(packWatch(m));
    Future<void> until(bool Function() what, String why) async {
      for (var i = 0; i < 500 && !what(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(what(), isTrue, reason: why);
    }

    phone
      ..listen(shooterProvider, (_, _) {})
      ..read(watchProvider);
    await phone.read(shooterProvider.notifier).open();
    await phone.read(camerasProvider.future);
    expect(phone.read(remoteHostProvider).on, isFalse);

    say({'kind': 'hello', 'name': 'Watch'});
    await until(() => got.any((m) => m.kind == 'picture'), 'a picture on the watch');
    expect(got.first.kind, 'said');
    expect(got.first.head['cameras'], isNotEmpty);
    expect(phone.read(remoteHostProvider).guest, 'Watch');

    say({'kind': 'do', 'do': 'timer', 'v': 3});
    await until(() => phone.read(settingsProvider).pick(timerSetting) == 3, 'the timer');
    say({'kind': 'do', 'do': 'timer', 'v': 0});
    say({'kind': 'do', 'do': 'press'});
    await until(() => camera.taken > 0, 'a photo');
    // The photo itself does not fit through, and is on the phone anyway.
    expect(got.where((m) => m.kind == 'shot'), isEmpty);

    wrist.success(false);
    await until(() => !phone.read(remoteHostProvider).on, 'the end');
    final then = got.length;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(got.length, then);
  });
}
