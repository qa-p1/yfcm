import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/around/remote/host.dart';
import 'package:yfcm/around/remote/remote_page.dart';
import 'package:yfcm/around/remote/said.dart';
import 'package:yfcm/around/remote/viewer.dart';
import 'package:yfcm/core/near/near.dart';
import 'package:yfcm/core/rust.dart';

import '../help/app.dart';
import '../help/shelf.dart';

class _Host extends RemoteHost {
  _Host(this.first);
  final HostState first;
  @override
  HostState build() => first;
}

class _Viewer extends RemoteViewer {
  _Viewer(this.first);
  final ViewerState first;
  final done = <String>[];
  @override
  ViewerState build() => first;
  @override
  void press() => done.add('press');
  @override
  void step(int by) => done.add('step $by');
  @override
  void timer(int seconds) => done.add('timer $seconds');
  @override
  void camera(String id) => done.add('camera $id');
  @override
  Future<void> leave() async {}
}

const _said = RemoteSaid(
  runs: true,
  camera: 'ruby',
  cameraName: 'ruby',
  least: 0.5,
  most: 15,
  flash: 'off',
  canTurn: true,
  cameras: [(id: 'ruby', name: 'ruby'), (id: 'neon', name: 'neon night'), (id: 'mine~1', name: 'a camera of my own')],
);

void main() {
  setUpAll(Rust.loaded);
  const code = NearCode(digits: '482913', last: 7, port: 47130, purpose: 'remote');

  final pages = <String, (HostState, ViewerState)>{
    'choice': (const HostState(), const ViewerState()),
    'code': (const HostState(code: code), const ViewerState()),
    'connected': (const HostState(guest: 'A desk with a very long name indeed'), const ViewerState()),
    'looking': (const HostState(), const ViewerState(status: ViewerStatus.looking)),
    'viewer': (
      const HostState(),
      ViewerState(status: ViewerStatus.there, name: 'Phone', said: _said, shot: tinyJpeg, shots: 1),
    ),
    'cut': (const HostState(), const ViewerState(status: ViewerStatus.again, name: 'Phone', said: _said)),
  };
  for (final MapEntry(key: name, value: (host, viewer)) in pages.entries) {
    for (final (size, words) in const [(Size(320, 640), 1.6), (Size(844, 390), 1.0), (Size(1280, 800), 1.0)]) {
      testWidgets('$name fits ${size.width.round()} at $words', (t) async {
        asPhone(t, size: size, words: words);
        final names = t.ensureSemantics();
        await t.pumpWidget(
          inApp(
            const RemotePage(),
            places: tempPlaces(),
            overrides: [
              remoteHostProvider.overrideWith(() => _Host(host)),
              remoteViewerProvider.overrideWith(() => _Viewer(viewer)),
              ...shelfOverrides(),
            ],
          ),
        );
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(t.takeException(), isNull);
        await expectLater(t, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        names.dispose();
        await t.pumpWidget(const Text('', textDirection: TextDirection.ltr));
        await t.pump(const Duration(seconds: 1));
      });
    }
  }

  testWidgets('buttons and keys say what they do', (t) async {
    asPhone(t);
    final viewer = _Viewer(const ViewerState(status: ViewerStatus.there, said: _said));
    await t.pumpWidget(
      inApp(
        const RemotePage(),
        places: tempPlaces(),
        overrides: [
          remoteHostProvider.overrideWith(() => _Host(const HostState())),
          remoteViewerProvider.overrideWith(() => viewer),
          ...shelfOverrides(),
        ],
      ),
    );
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.bySemanticsLabel('Take a photo'));
    await t.tap(find.bySemanticsLabel('Timer'));
    await t.tap(find.bySemanticsLabel('Cameras'));
    await t.pumpAndSettle();
    await t.tap(find.text('a camera of my own'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(viewer.done, ['press', 'timer 3', 'camera mine~1', 'press', 'step 1']);
  });
}
