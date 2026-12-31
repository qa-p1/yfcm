import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../errors.dart';
import '../log.dart';
import 'capture.dart';

/// The camera of the device, behind the plugin in `native/`.
class NativeCapture implements Capture, ProCapture {
  NativeCapture() {
    _events = const EventChannel('yfcm/states').receiveBroadcastStream().listen(_hear, onError: (Object _) {});
  }

  static const _door = MethodChannel('yfcm/capture');
  late final StreamSubscription<Object?> _events;
  final _states = StreamController<CaptureState>.broadcast();
  final _buttons = StreamController<Press>.broadcast();
  final _moved = StreamController<void>.broadcast();
  final _turns = StreamController<ButtonTurn>.broadcast();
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
    if (m['turn'] case final String what) return _turns.add(ButtonTurn(what, (m['value']! as num).toDouble()));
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
      unsaid: m.containsKey('shutter') && m['shutter'] == null,
      aperture: number('aperture'),
      focusing: m['focusing'] as bool?,
      dark: m['dark'] as bool?,
      hot: m['hot'] as bool?,
      turned: m['turned'] as int?,
      pro: m['pro'] is Map ? _now.pro.read(m['pro']! as Map) : null,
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
    // Nobody says which lens a RAW came from when the device joins several, and 10 bits are made of a RAW.
    'fixed': s.natural || s.pro.oneLens || s.pro.wantsRaw || s.pro.format == PhotoFormat.heif10,
    'quick': s.quick,
    'quiet': s.quiet,
    'zoom': s.zoom,
    'ev': s.ev,
    'flash': s.flash.name,
    'locked': s.locked,
    'hold': s.hold,
    'depth': s.depth,
    'focusAt': s.focusAt == null ? null : [s.focusAt!.$1, s.focusAt!.$2],
    'lightAt': s.lightAt == null ? null : [s.lightAt!.$1, s.lightAt!.$2],
    'pro': s.pro.write(),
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
        if (const {'side', 'zoom', 'fixed', 'quick', 'quiet', 'flash', 'locked'}.contains(e.key) ||
            '${before[e.key]}' != '${e.value}')
          e.key: e.value,
    };
    // A lock changes how the light is held, so its place goes along.
    if (before['locked'] != now['locked']) said['lightAt'] = now['lightAt'];
    await _door.invokeMethod<void>('set', said);
  }

  bool get _raw => _now.raw && (_last?.pro.wantsRaw ?? false);

  Taken _taken(Map<Object?, Object?> m) =>
      Taken(m['path']! as String, raw: m['raw'] as String?, quarters: (m['quarters'] as int?) ?? 0);

  @override
  Stream<ButtonTurn> get turns => _turns.stream;

  @override
  Future<List<Taken>?> row(String folder, List<RowStep> steps) async {
    try {
      final all = await _door.invokeListMethod<Map<Object?, Object?>>('row', {
        'folder': folder,
        'steps': [
          for (final s in steps) {'ev': s.ev, 'focus': s.focus},
        ],
      });
      return all?.map(_taken).toList();
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      if (e.code == 'cannot') return null;
      throw YfTrouble(e.code == 'full' ? Trouble.diskFull : Trouble.photoFailed, e);
    }
  }

  @override
  Future<(double, double)?> grey(List<double> middle) async {
    try {
      final said = await _door.invokeListMethod<double>('grey', middle);
      return said == null || said.length < 2 ? null : (said[0], said[1]);
    } on Object catch (e) {
      Log.say('grey', e);
      return null;
    }
  }

  @override
  Future<void> keys({required bool on}) => _quietly('keys', on);
  @override
  Future<void> offer(List<String> names, int now) => _quietly('offer', {'names': names, 'now': now});

  /// For what a device may not have. Nothing is lost without it.
  Future<void> _quietly(String name, Object? args) async {
    try {
      await _door.invokeMethod<void>(name, args);
    } on MissingPluginException {
      return;
    } on Object catch (e) {
      Log.say(name, e);
    }
  }

  @override
  Future<Taken> take(String folder) async {
    try {
      final m = await _door.invokeMapMethod<String, Object?>('take', {'folder': folder, 'raw': _raw});
      final t = _taken(m!);
      final raw = t.raw;
      if (raw == null || raw == t.path || !_last!.pro.onlyRaw) return t;
      await File(t.path).delete();
      return Taken(raw, quarters: t.quarters);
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
