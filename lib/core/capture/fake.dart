import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../bridge/api/fake.dart';
import '../errors.dart';
import 'capture.dart';

/// A camera for machines that have none, with `YFCM_FAKE=1`. It plays the scenes of `test/scenes`, or of `YFCM_SCENES`.
/// `YFCM_SCENE` picks one: 0 day, 1 night, 2 sea.
class FakeCapture implements Capture, ProCapture {
  FakeCapture({String? scenes, int? scene})
    : folder = scenes ?? Platform.environment['YFCM_SCENES'] ?? 'test/scenes',
      scene = scene ?? int.tryParse(Platform.environment['YFCM_SCENE'] ?? '') ?? 0;

  final String folder;
  final int scene;
  final _states = StreamController<CaptureState>.broadcast();
  CaptureState _now = const CaptureState();
  Lens? _lens;
  CaptureSettings _settings = const CaptureSettings();

  /// With `YFCM_PERSON=1` somebody stands in the scene, and walks on after each photo.
  final bool _somebody = (Platform.environment['YFCM_PERSON'] ?? '').isNotEmpty;
  int _taken = 0;

  /// With `YFCM_FLAT` it knows nothing of depth, as most webcams.
  final bool _knows = (Platform.environment['YFCM_FLAT'] ?? '').isEmpty;
  bool get _deep => _knows && _settings.depth;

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
    Lens(
      id: 'wide',
      side: Side.back,
      factor: 1,
      flash: true,
      raw: true,
      maxZoom: 15,
      pro: _byHand,
      fastest: 240,
      pairs: true,
    ),
    Lens(id: 'ultra', side: Side.back, factor: 0.5, focal35: 13, pro: _byHand),
    Lens(id: 'tele', side: Side.back, factor: 5, focal35: 120, pro: _byHand),
    Lens(id: 'front', side: Side.front, factor: 1, pairs: true),
  ];

  static const _byHand = ProCan(
    iso: (50, 6400),
    shutter: (1 / 8000, 1),
    focus: true,
    kelvin: (2000, 10000),
    tint: true,
    grey: true,
    meters: {...Meter.values},
    kinds: {...PhotoKind.values},
    formats: {PhotoFormat.usual},
    sizes: [3, 12],
    closeUp: true,
    joinsNight: true,
  );

  FakeShape _shaped({bool? flash, double? ev, double? near}) {
    final p = _settings.pro;
    final away = _settings.focusAt == null || _settings.depth || p.focus != null
        ? 1.0
        : 1.0 - (_settings.focusAt!.$2 - 0.5).abs() * 0.4;
    final at = _settings.lightAt ?? (0.5, 0.5);
    return FakeShape(
      scene: scene,
      lens: _lens?.side == Side.front ? 1.4 : _settings.zoom.clamp(0.5, 15),
      focus: away,
      ev: ev ?? _settings.ev,
      flash: flash ?? _settings.flash == FlashMode.always,
      person: _person,
      iso: p.iso,
      shutter: p.shutter,
      near: near ?? p.focus,
      kelvin: p.kelvin,
      tint: p.tint,
      spot: switch (p.meter) {
        Meter.spot => Float32List.fromList([at.$1, at.$2, 0.05]),
        Meter.centre => Float32List.fromList(const [0.5, 0.5, 0.25]),
        _ => null,
      },
      large: p.kind == PhotoKind.max || p.size == 12,
      depth: _deep,
    );
  }

  FakeShape get _shape => _shaped();

  /// The lamp of each scene, for what the camera finds by itself.
  double get _lamp => const [5500.0, 3200.0, 6500.0][scene % 3];

  /// What the camera uses, as a phone says it all the time.
  void _tell({CaptureStatus? status}) {
    final m = fakeLight(shape: _shape);
    if (m == null) return;
    final p = _settings.pro;
    _say(
      _now.copyWith(
        status: status,
        dark: m.iso > 1000 && m.shutter > 1 / 60,
        iso: m.iso,
        shutter: m.shutter,
        aperture: 1.8,
        raw: false,
        depth: _deep,
        pro: ProNow(
          focus: p.focus ?? 0.2,
          kelvin: p.kelvin ?? _lamp,
          tint: p.tint,
          off: m.off,
          closeUp: p.closeUp == CloseUp.on,
          lens: _lens?.factor,
        ),
      ),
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
    _tell(status: CaptureStatus.running);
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
    if (_now.runs) _tell();
  }

  static String _time() {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}:${two(t.month)}:${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  Future<Taken> take(String folder) async {
    final lit = _settings.flash == FlashMode.on || (_settings.flash == FlashMode.auto && _now.dark);
    if (lit) fakeShape(shape: _shaped(flash: true));
    try {
      await fakePhoto(path: '$folder/original.jpg', taken: _time());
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

  @override
  Future<List<Taken>?> row(String folder, List<RowStep> steps) async {
    final all = <Taken>[];
    try {
      for (final (i, s) in steps.indexed) {
        fakeShape(
          shape: _shaped(ev: _settings.ev + s.ev, near: s.focus),
        );
        await fakePhoto(path: '$folder/${i == 0 ? 'original' : i + 1}.jpg', taken: _time());
        all.add(Taken('$folder/${i == 0 ? 'original' : i + 1}.jpg'));
      }
    } on Object catch (e) {
      throw YfTrouble(Trouble.photoFailed, e);
    } finally {
      fakeShape(shape: _shape);
    }
    return all;
  }

  @override
  Future<(double, double)?> grey(List<double> middle) async {
    final [r, g, b] = middle;
    if (r < 0.005 || b < 0.005) return null;
    // Back along the way that the engine takes, see `Fake::look`.
    final warm = log(r / b) / ln2 / 1.1 / 1.18, green = log(g / sqrt(r * b)) / ln2 / 0.35 * 100;
    final now = _settings.pro;
    return (
      ((now.kelvin ?? _lamp) * pow(2, -warm)).clamp(2000, 10000).toDouble(),
      (now.tint + green).clamp(-100, 100).toDouble(),
    );
  }

  @override
  Future<void> keys({required bool on}) async {}
  @override
  Stream<ButtonTurn> get turns => const Stream.empty();
  @override
  Future<void> offer(List<String> names, int now) async {}
}
