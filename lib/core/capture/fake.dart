import 'dart:async';
import 'dart:io';

import '../bridge/api/fake.dart';
import '../errors.dart';
import 'capture.dart';

/// A camera for machines that have none, with `YFCM_FAKE=1`. It plays the scenes of `test/scenes`, or of `YFCM_SCENES`.
/// `YFCM_SCENE` picks one: 0 day, 1 night, 2 sea.
class FakeCapture implements Capture {
  FakeCapture({String? scenes, this.scene = 0})
    : folder = scenes ?? Platform.environment['YFCM_SCENES'] ?? 'test/scenes';

  final String folder;
  final int scene;
  final _states = StreamController<CaptureState>.broadcast();
  CaptureState _now = const CaptureState();
  Lens? _lens;
  CaptureSettings _settings = const CaptureSettings();

  /// With `YFCM_PERSON=1` somebody stands in the scene, and walks on after each photo.
  final bool _somebody = (Platform.environment['YFCM_PERSON'] ?? '').isNotEmpty;
  int _taken = 0;
  double? get _person => _somebody ? const [0.41, 0.59, 0.5][_taken % 3] : null;

  /// Where the lens stands after a finger touched the picture, 0 for near and 1 for far.
  static double focused = 1;

  static bool get wanted => (Platform.environment['YFCM_FAKE'] ?? '').isNotEmpty;

  @override
  Stream<CaptureState> get states => _states.stream;
  @override
  Stream<Press> get buttons => const Stream.empty();
  @override
  Stream<void> get moved => const Stream.empty();

  /// A hand that sways a little, and is level now and then.
  @override
  Stream<double> get tilt =>
      Stream.periodic(const Duration(milliseconds: 50), (i) => ((i % 160) - 80).abs() / 80 * 9 - 3);

  void _say(CaptureState s) => _states.add(_now = s);

  @override
  Future<List<Lens>> lenses() async => const [
    Lens(id: 'wide', side: Side.back, factor: 1, flash: true, raw: true, maxZoom: 15, fastest: 240, pairs: true),
    Lens(id: 'ultra', side: Side.back, factor: 0.5, focal35: 13),
    Lens(id: 'tele', side: Side.back, factor: 5, focal35: 120),
    Lens(id: 'front', side: Side.front, factor: 1, pairs: true),
  ];

  FakeShape get _shape {
    final away = _settings.focusAt == null ? 1.0 : 1.0 - (_settings.focusAt!.$2 - 0.5).abs() * 0.4;
    return FakeShape(
      scene: scene,
      lens: _lens?.side == Side.front ? 1.4 : _settings.zoom.clamp(0.5, 15),
      focus: away,
      ev: _settings.ev,
      flash: _settings.flash == FlashMode.always,
      person: _person,
    );
  }

  @override
  Future<void> open(Lens lens, int live, CaptureSettings settings) async {
    _lens = lens;
    _settings = settings;
    _say(const CaptureState(status: CaptureStatus.opening));
    final scenes = [
      for (final n in const ['day', 'night', 'sea']) await File('$folder/$n.hdr').readAsBytes(),
    ];
    await fakeStart(live: live, scenes: scenes, shape: _shape);
    // As in a phone: the sensor lies on its side.
    _say(CaptureState(status: CaptureStatus.running, dark: scene == 1, iso: scene == 1 ? 800 : 100, shutter: 1 / 60));
  }

  @override
  Future<void> set(CaptureSettings settings) async {
    // A finger lets the lens find its focus again: near at the lower edge, far at the upper one.
    if (settings.focusAt != null && settings.focusAt != _settings.focusAt) {
      focused = 1 - settings.focusAt!.$2 * 0.9;
      fakeFocus();
    }
    _settings = settings;
    fakeShape(shape: _shape);
  }

  @override
  Future<Taken> take(String folder) async {
    final lit = _settings.flash == FlashMode.on || (_settings.flash == FlashMode.auto && _now.dark);
    if (lit)
      fakeShape(
        shape: FakeShape(
          scene: scene,
          lens: _shape.lens,
          focus: _shape.focus,
          ev: _shape.ev,
          flash: true,
          person: _person,
        ),
      );
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final taken = '${t.year}:${two(t.month)}:${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
    try {
      await fakePhoto(path: '$folder/original.jpg', taken: taken);
    } on Object catch (e) {
      throw YfTrouble(Trouble.photoFailed, e);
    } finally {
      _taken++;
      if (lit || _somebody) fakeShape(shape: _shape);
    }
    return Taken('$folder/original.jpg');
  }

  @override
  Future<void> close() async {
    await fakeStop();
    _say(const CaptureState());
  }
}
