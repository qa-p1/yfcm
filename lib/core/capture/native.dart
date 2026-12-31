import 'dart:async';

import 'package:flutter/services.dart';

import '../errors.dart';
import '../log.dart';
import 'capture.dart';

/// The camera of the device, behind the plugin in `native/`.
class NativeCapture implements Capture {
  NativeCapture() {
    _events = const EventChannel('yfcm/states').receiveBroadcastStream().listen(_hear, onError: (Object _) {});
  }

  static const _door = MethodChannel('yfcm/capture');
  late final StreamSubscription<Object?> _events;
  final _states = StreamController<CaptureState>.broadcast();
  final _buttons = StreamController<Press>.broadcast();
  final _moved = StreamController<void>.broadcast();
  CaptureState _now = const CaptureState();
  Lens? _lens;

  @override
  Stream<CaptureState> get states => _states.stream;
  @override
  Stream<Press> get buttons => _buttons.stream;
  @override
  Stream<void> get moved => _moved.stream;

  @override
  late final Stream<double> tilt = const EventChannel('yfcm/tilt').receiveBroadcastStream().cast<double>();

  void _hear(Object? event) {
    final m = (event! as Map<Object?, Object?>).cast<String, Object?>();
    if (m['button'] case final String b) return _buttons.add(Press.values.byName(b));
    if (m.containsKey('moved')) return _moved.add(null);
    double? number(String k) => (m[k] as num?)?.toDouble();
    _now = _now.copyWith(
      status: m['status'] == null ? null : CaptureStatus.values.byName(m['status']! as String),
      wide: m['wide'] as int?,
      high: m['high'] as int?,
      quarters: m['quarters'] as int?,
      cut: number('cut'),
      raw: m['raw'] as bool?,
      depth: m['depth'] as bool?,
      iso: number('iso'),
      shutter: number('shutter'),
      aperture: number('aperture'),
      focusing: m['focusing'] as bool?,
      dark: m['dark'] as bool?,
      hot: m['hot'] as bool?,
      turned: m['turned'] as int?,
    );
    _states.add(_now);
  }

  @override
  Future<List<Lens>> lenses() async {
    try {
      final l = await _door.invokeListMethod<Map<Object?, Object?>>('lenses') ?? const [];
      return l.map(Lens.read).toList();
    } on MissingPluginException {
      return const [];
    }
  }

  Map<String, Object?> _args(CaptureSettings s) => {
    'side': _lens!.side.name,
    'lens': _lens!.id,
    'fixed': s.natural,
    'zoom': s.zoom,
    'ev': s.ev,
    'flash': s.flash.name,
    'locked': s.locked,
    'hold': s.hold,
    'depth': s.depth,
    'focusAt': s.focusAt == null ? null : [s.focusAt!.$1, s.focusAt!.$2],
    'lightAt': s.lightAt == null ? null : [s.lightAt!.$1, s.lightAt!.$2],
  };

  CaptureSettings? _last;

  @override
  Future<void> open(Lens lens, int live, CaptureSettings settings) async {
    _lens = lens;
    _last = settings;
    try {
      await _door.invokeMethod<void>('open', {..._args(settings), 'live': live});
    } on PlatformException catch (e) {
      throw YfTrouble(Trouble.cameraFailed, e);
    }
  }

  /// Only what changed is told, so that a zoom does not start the focus again.
  @override
  Future<void> set(CaptureSettings settings) async {
    if (_lens == null) return;
    final before = _last == null ? const <String, Object?>{} : _args(_last!);
    final now = _args(settings);
    _last = settings;
    final said = {
      for (final e in now.entries)
        if (const {'side', 'zoom', 'fixed', 'flash', 'locked'}.contains(e.key) || '${before[e.key]}' != '${e.value}')
          e.key: e.value,
    };
    // A lock changes how the light is held, so its place goes along.
    if (before['locked'] != now['locked']) said['lightAt'] = now['lightAt'];
    await _door.invokeMethod<void>('set', said);
  }

  @override
  Future<Taken> take(String folder) async {
    try {
      final m = await _door.invokeMapMethod<String, Object?>('take', {
        'folder': folder,
        'raw': (_last?.natural ?? false) && _now.raw && !_now.dark,
      });
      return Taken(m!['path']! as String, raw: m['raw'] as String?, quarters: (m['quarters'] as int?) ?? 0);
    } on PlatformException catch (e) {
      throw YfTrouble(e.code == 'full' ? Trouble.diskFull : Trouble.photoFailed, e);
    }
  }

  @override
  Future<void> close() async {
    try {
      await _door.invokeMethod<void>('close');
    } on MissingPluginException catch (e) {
      Log.say('close', e);
    }
  }

  /// What this device can do, line by line, for the page of numbers.
  static Future<List<String>> facts() async => await _door.invokeListMethod<String>('facts') ?? const [];

  /// Megabytes that this app uses now.
  static Future<double> memory() async => await _door.invokeMethod<double>('memory') ?? 0;

  static Future<void> systemSettings() => _door.invokeMethod<void>('settings');

  Future<void> end() => _events.cancel();
}
