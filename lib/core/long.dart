import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/long.dart' as rust;
import 'capture/capture.dart';
import 'errors.dart';
import 'log.dart';
import 'many.dart';
import 'modes.dart';
import 'pro/by_hand.dart';
import 'recipe.dart';
import 'settings.dart';
import 'shooter.dart';
import 'shots.dart';

/// How frames become one picture. The names are those of the engine.
enum LongWay {
  /// Their mean, for water and for a hand that is not still.
  smooth(frame: 1 / 24),

  /// Only what is brighter is added.
  lights(frame: 1 / 24),

  /// What was there most of the time.
  empty(frame: 1 / 24),

  /// Turned with the sky.
  stars(frame: 1),

  /// The way of the stars.
  trails(frame: 1),

  /// By hand in the dark, with more light.
  night(frame: 1 / 8),

  /// Waits for a sudden light.
  storm(frame: 1 / 10),

  /// One mean after the other, for a film.
  frames(frame: 1 / 4);

  const LongWay({required this.frame});

  /// Seconds that each frame may take, as far as the camera can.
  final double frame;
}

/// Whether a photo in the dark is joined out of many by itself.
const nightSetting = Setting('night', true);

/// Seconds that the next photo takes in the dark, or 0 for a usual one.
///
/// When it is only dim, the system merges a few frames by itself, and with all pixels of the sensor. That is the better
/// photo. When it is really dark that is not enough, and yfcm joins the feed for some seconds.
double nightFor(CaptureState now, {required bool on, required FlashMode flash, bool byHand = false}) {
  if (!on || byHand || !now.runs || !now.dark) return 0;
  if (flash == FlashMode.on || flash == FlashMode.always) return 0;
  // What the camera had to do: ISO 1000 at a thirtieth of a second is 33.
  final much = (now.iso ?? 0) * (now.shutter ?? 0);
  return switch (much) {
    < 40 => 0,
    < 70 => 2,
    < 120 => 3,
    < 200 => 5,
    _ => 8,
  };
}

final nightProvider = Provider<double>((ref) {
  ref
    ..watch(settingsProvider)
    ..watch(shooterProvider.select((s) => (s.capture.dark, s.capture.runs, _step(s.capture))))
    ..watch(modeProvider);
  return nightNow(ref, ref.read(shooterProvider).capture);
});

/// The same for the shutter, which looks only once.
double nightNow(Ref ref, CaptureState now) {
  final s = ref.read(settingsProvider);
  // A portrait is made of one moment.
  if (ref.read(modeProvider).id != photoMode.id) return 0;
  return nightFor(
    now,
    on: s.pick(nightSetting),
    flash: FlashMode.values.asNameMap()[s.pick(flashSetting)] ?? FlashMode.off,
    byHand: ref.read(askProvider) != const ProAsk() || s.pick(rowSetting) > 1,
  );
}

/// Numbers of the camera change four times a second. Only a real step is worth another look.
int _step(CaptureState c) => (log(max(1, (c.iso ?? 0) * (c.shutter ?? 0))) * 3).round();

/// What is on its way.
@immutable
class Long {
  const Long({this.way, this.seconds = 0, this.now});

  /// Null when nothing is.
  final LongWay? way;
  final double seconds;
  final rust.LongTold? now;

  bool get runs => way != null;
}

/// Long light: frames of the feed that become one photo while they come. The live picture shows it as it grows. It is on
/// the disk from its first second on, so neither a call nor an empty battery takes it away.
class LongLight extends Notifier<Long> {
  Timer? _look;
  Directory? _folder;
  DateTime _at = DateTime.now();
  Recipe? _recipe;
  bool _ends = false;

  String _mode = '';

  // The shutter asks for this, so it may not listen to the camera. It looks when it asks the engine.
  @override
  Long build() {
    ref.onDispose(() => _look?.cancel());
    return const Long();
  }

  Shooter get _shooter => ref.read(shooterProvider.notifier);

  /// Begins, or ends what is on its way and keeps it. How long it takes may depend on the light of this moment.
  Future<void> press(LongWay way, double Function(CaptureState now) seconds) =>
      state.runs ? end() : _start(way, seconds(ref.read(shooterProvider).capture));

  Future<void> _start(LongWay way, double seconds) async {
    final s = ref.read(shooterProvider);
    final live = s.live;
    if (live == null || _folder != null) return;
    _at = DateTime.now();
    final recipe = _shooter.recipeNow(at: _at);
    if (recipe == null) return;
    final shots = ref.read(shotsProvider.notifier);
    final Directory folder;
    try {
      folder = _folder = shots.folder(at: _at);
      // An app that dies now leaves a whole shot: this, and the light that the engine writes.
      await shots.noteDown(folder, recipe);
    } on Object catch (e) {
      _folder = null;
      _shooter.say(e, Trouble.saveFailed);
      return;
    }
    _recipe = recipe;
    _mode = ref.read(modeProvider).id;
    state = Long(way: way, seconds: seconds);
    ref.read(runProvider.notifier).put(const ModeRun(busy: true));
    _shooter
      ..blink()
      ..holdStill(way.frame);
    // Another exposure takes a few frames until it is there. Only the long ones differ enough to wait for.
    if (way.frame > 0.2) await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!ref.mounted || !state.runs) return;
    try {
      await rust.longStart(
        live: live.id,
        ask: rust.LongAsk(
          way: way.name,
          seconds: seconds,
          focal: focalOf(s),
          quarters: s.capture.quarters,
          front: s.isFront,
          folder: folder.path,
          exif: jsonEncode(_facts(s)),
        ),
      );
    } on Object catch (e) {
      await _over(e);
      return;
    }
    _look = Timer.periodic(const Duration(milliseconds: 100), (_) => _ask());
    if (seconds > 10) unawaited(_bright(true));
  }

  /// A phone that goes dark on its own would end a sky of half an hour after thirty seconds.
  static Future<void> _bright(bool on) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await const MethodChannel('yfcm/paper').invokeMethod<void>('awake', {'on': on});
    } on Object catch (e) {
      Log.say('awake', e);
    }
  }

  Map<String, Object?> _facts(Shooting s) {
    String two(int n) => '$n'.padLeft(2, '0');
    final t = _at, c = s.capture;
    final lens = usualLens(s);
    return {
      'taken': '${t.year}:${two(t.month)}:${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}',
      if (c.iso != null) 'iso': c.iso!.round(),
      'aperture': ?c.aperture,
      if (lens != null) 'focal35': (lens.focal35 / lens.factor * s.zoom).round(),
    };
  }

  void _ask() {
    final s = ref.read(shooterProvider);
    final live = s.live;
    if (live == null || !state.runs) return;
    // The camera went away, the phone gets too hot, or something else was chosen: what is there is a photo.
    if (!s.capture.runs || s.capture.hot || ref.read(modeProvider).id != _mode) return unawaited(end());
    final now = rust.longNow(live: live.id);
    if (now == null) return;
    state = Long(way: state.way, seconds: state.seconds, now: now);
    ref.read(runProvider.notifier).put(ModeRun(busy: true, done: now.done, have: 1));
    if (now.over || now.full) unawaited(end());
  }

  /// The end, by time, by a press, or because it has to be. What there is becomes a shot.
  Future<void> end() async {
    final live = ref.read(shooterProvider).live;
    if (_ends || !state.runs || live == null) return;
    // Between the press and the first frame there is nothing to keep yet.
    if (_look == null) return _over(null);
    _ends = true;
    _look?.cancel();
    Object? wrong;
    try {
      await rust.longEnd(live: live.id);
    } on Object catch (e) {
      wrong = e;
    }
    _ends = false;
    await _over(wrong);
  }

  /// Keeps what is on the disk, whatever happened, and lets the camera go on.
  Future<void> _over(Object? wrong) async {
    final folder = _folder, recipe = _recipe;
    final kind = state.way;
    _look?.cancel();
    _look = null;
    _folder = null;
    _shooter.holdStill(null);
    unawaited(_bright(false));
    try {
      if (wrong != null) {
        final full = '$wrong'.contains('disk is full');
        _shooter.say(wrong, full ? Trouble.diskFull : Trouble.photoFailed);
      }
      if (folder == null || recipe == null) return;
      if (File(p.join(folder.path, 'original.dng')).existsSync()) {
        await ManyShots(ref).keep(folder, _at, recipe, original: 'original.dng', rest: {'long': kind?.name});
      } else if (folder.existsSync()) {
        await folder.delete(recursive: true);
      }
    } on Object catch (e) {
      _shooter.say(e, Trouble.photoFailed);
    } finally {
      if (ref.mounted) {
        state = const Long();
        ref.read(runProvider.notifier).end();
      }
    }
  }
}

final longProvider = NotifierProvider<LongLight, Long>(LongLight.new);

/// Every frame that is shown from now on is the mean of `seconds`, for a time lapse at night. What films the live picture
/// gets the same. [stop] ends it.
class LongFrames {
  LongFrames._(this._live, this._shooter);
  final int _live;
  final Shooter _shooter;

  static Future<LongFrames?> start(Shooter shooter, Shooting s, double seconds) async {
    final live = s.live;
    if (live == null) return null;
    shooter.holdStill(min(1, seconds));
    await rust.longStart(
      live: live.id,
      ask: rust.LongAsk(
        way: LongWay.frames.name,
        seconds: seconds,
        focal: focalOf(s),
        quarters: s.capture.quarters,
        front: s.isFront,
        folder: '',
        exif: '{}',
      ),
    );
    return LongFrames._(live.id, shooter);
  }

  /// How many of them are done. Each one is a picture of its own.
  int get done => rust.longNow(live: _live)?.turn ?? 0;

  void stop() {
    try {
      rust.longDrop(live: _live);
    } on Object catch (e) {
      Log.say('frames', e);
    }
    _shooter.holdStill(null);
  }
}

/// The lens that is called 1.
Lens? usualLens(Shooting s) => s.here.where((l) => l.factor == 1).firstOrNull ?? s.here.firstOrNull;

/// Length of the lens in parts of the long side of a frame. 36 by 24 mm have a diagonal of 43.27, and so has a picture of
/// 4 by 3 that is 34.6 long. Zoom that the engine makes is not in the frame.
double focalOf(Shooting s) {
  final lens = usualLens(s);
  if (lens == null) return 0;
  return lens.focal35 / lens.factor * s.zoom / max(1, s.capture.cut) / 34.6;
}
