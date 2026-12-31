import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/around/remote/host.dart';
import 'package:yfcm/around/remote/said.dart';
import 'package:yfcm/around/remote/viewer.dart';
import 'package:yfcm/core/bridge/api/live.dart' show LiveShape;
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/errors.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/near/near.dart';
import 'package:yfcm/core/recipe.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';
import 'package:yfcm/core/shots.dart';

import '../help/app.dart';
import '../help/camera.dart';
import '../help/shelf.dart';

/// A darkroom that is quick.
class _Quick extends Darkroom {
  @override
  void develop(String id) {
    final s = ref.read(shotsProvider).firstWhere((s) => s.id == id);
    File(s.viewPath).writeAsBytesSync(tinyJpeg);
    unawaited(ref.read(shotsProvider.notifier).change(id, (s) => s.copyWith(seen: 1)));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Rust.loaded);

  (ProviderContainer, TestCamera) device() {
    final camera = TestCamera();
    final c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(tempPlaces()),
        settingsProvider.overrideWith(Settings.new),
        openLiveProvider.overrideWithValue((LiveShape _, Recipe _) async => TestLive()),
        glimpseProvider.overrideWithValue((_, _) async => tinyJpeg),
        darkroomProvider.overrideWith(_Quick.new),
        ...shelfOverrides(camera: camera).cast(),
      ],
    );
    addTearDown(c.dispose);
    return (c, camera);
  }

  Future<void> until(bool Function() what, {String? why}) async {
    for (var i = 0; i < 600 && !what(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(what(), isTrue, reason: why);
  }

  test('what is said comes back as it was', () {
    const s = RemoteSaid(
      runs: true,
      camera: 'ruby',
      zoom: 2.5,
      most: 15,
      flash: 'auto',
      cameras: [(id: 'a', name: 'b')],
    );
    expect(RemoteSaid.read(s.write()).write(), s.write());
    // Rubbish is no crash.
    expect(
      RemoteSaid.read(const {
        'cameras': [
          1,
          ['x'],
        ],
        'ratio': 0,
      }).ratio,
      0.2,
    );
  });

  test('a second device sees the live picture, and shoots, zooms and changes the camera', () async {
    final (phone, camera) = device();
    final (desk, _) = device();
    phone.listen(shooterProvider, (_, _) {});
    desk.listen(remoteViewerProvider, (_, _) {});
    phone.listen(remoteHostProvider, (_, _) {});
    await phone.read(shooterProvider.notifier).open();
    await phone.read(remoteHostProvider.notifier).open();
    final code = phone.read(remoteHostProvider).code!;
    final viewer = desk.read(remoteViewerProvider.notifier);
    unawaited(viewer.join(NearCode.read(code.typed)!));
    ViewerState now() => desk.read(remoteViewerProvider);
    await until(() => now().picture != null && now().said.runs, why: 'a picture');
    expect(now().status, ViewerStatus.there);
    expect(now().said.cameras.length, greaterThan(80));
    expect(now().said.most, 15);
    expect(phone.read(remoteHostProvider).guest, isNotNull);

    viewer.zoom(3);
    await until(() => phone.read(shooterProvider).zoom == 3, why: 'zoom');
    await until(() => now().said.zoom == 3, why: 'the zoom is said back');
    viewer.zoom(400);
    await until(() => phone.read(shooterProvider).zoom == 15, why: 'never further than the lens');

    viewer.camera('neon');
    await until(() => phone.read(chosenProvider)?.id == 'neon' && now().said.camera == 'neon', why: 'camera');
    // The list stays, though it came only once.
    expect(now().said.cameras.length, greaterThan(80));
    viewer.camera('../../etc');
    viewer.timer(7);
    viewer.flash('on');
    await until(() => now().said.flash == 'on', why: 'flash');
    expect(phone.read(chosenProvider)!.id, 'neon');
    expect(phone.read(settingsProvider).pick(timerSetting), 0);

    viewer.press();
    await until(() => camera.taken == 1 && now().shot != null, why: 'a photo');
    expect(now().shots, 1);
    expect(phone.read(shotsProvider).single.camera, 'neon');

    await viewer.leave();
    await until(() => phone.read(remoteHostProvider).guest == null, why: 'the phone notices');
    expect(phone.read(remoteHostProvider).code, isNotNull);
    await phone.read(remoteHostProvider.notifier).close();
    expect(phone.read(remoteHostProvider).on, isFalse);
  });

  test('a wrong code leaves a sentence', () async {
    final (desk, _) = device();
    final (phone, _) = device();
    phone.listen(remoteHostProvider, (_, _) {});
    desk.listen(remoteViewerProvider, (_, _) {});
    await phone.read(remoteHostProvider.notifier).open();
    final c = phone.read(remoteHostProvider).code!;
    await desk
        .read(remoteViewerProvider.notifier)
        .join(NearCode(digits: c.digits == '000000' ? '111111' : '000000', at: c.at, port: c.port));
    expect(desk.read(remoteViewerProvider).trouble, Trouble.nearWrongCode);
    expect(desk.read(remoteViewerProvider).status, ViewerStatus.away);
  });
}
