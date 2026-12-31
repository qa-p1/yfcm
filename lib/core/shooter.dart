import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
// Riverpod has an AsyncError of its own.
import 'package:flutter_riverpod/flutter_riverpod.dart' hide AsyncError;
import 'package:path/path.dart' as p;

import 'albums.dart';
import 'bridge/api/live.dart' show Comes, LiveShape;
import 'cameras.dart';
import 'capture/capture.dart';
import 'capture/fake.dart';
import 'capture/native.dart';
import 'closet.dart';
import 'darkroom.dart';
import 'depth.dart';
import 'errors.dart';
import 'files/places.dart';
import 'film/choices.dart';
import 'live.dart';
import 'log.dart';
import 'long.dart';
import 'look/extras.dart';
import 'looks.dart';
import 'modes.dart';
import 'noted.dart';
import 'pro/by_hand.dart';
import 'pro/rows.dart' show takeNight;
import 'pro/steady.dart';
import 'recipe.dart';
import 'settings.dart';
import 'shots.dart';
import 'waiting.dart';

const flashSetting = Setting('flash', 'off');
const timerSetting = Setting<num>('timer', 0);

/// How many photos follow the timer.
const rowSetting = Setting<num>('row', 1);

/// The shape of the picture: `camera` takes the one of the camera in use, else its name in [shapes].
const shapeSetting = Setting('shape', 'camera');
const mirrorSetting = Setting('mirror', true);

/// Width to height of the shape `own`, lying or standing as it says.
const ownShape = Setting<List<Object?>>('ownShape', [5, 7]);

/// For a theatre or a sleeping child: no sound where the law allows it, no flash, and a dark screen.
const quietSetting = Setting('quiet', false);

/// The webcam that was used last. A computer can have several.
const webcamSetting = Setting('webcam', '');

/// Width to height, lying down.
const shapes = <String, double>{
  '3:4': 4 / 3,
  '1:1': 1,
  '9:16': 16 / 9,
  '16:9': 16 / 9,
  '4:5': 5 / 4,
  '2:3': 3 / 2,
  '2.39': 2.39,
  '65:24': 65 / 24,
  '2:1': 2,
};

/// The shape of the next picture with a camera, upright or lying. `usual` is for one that takes any shape.
double shapeOf(Camera c, Map<String, Object?> settings, {bool lying = false, double usual = 4 / 3}) {
  final name = settings.pick(shapeSetting);
  // These say by themselves which way they lie.
  if (name == '16:9') return 16 / 9;
  if (name == 'own') {
    final [w, h] = [for (final n in settings.pick(ownShape)) n is num && n > 0 ? n.toDouble() : 1.0];
    return (w / h).clamp(0.2, 5.0);
  }
  final extras = Extras.of(settings);
  // What was chosen counts first, then the paper, then the camera.
  final wide = name == 'camera' ? (extras.shape(c) ?? c.shape ?? usual) : (shapes[name] ?? usual);
  // A front lens that pressed the picture together makes it longer again.
  final k = extras.stretch(c);
  // A half frame stands upright in every camera.
  if (wide < 1) return wide / k;
  return lying ? wide * k : 1 / (wide * k);
}

/// What a mode or a page asks of the finder, whatever else is chosen: a shape, no paper or date on the picture, or a film
/// in place of a photo.
typedef Finder = ({double? shape, bool plain, bool film, double fps});

class FinderWish extends Notifier<Finder> {
  static const none = (shape: null, plain: false, film: false, fps: 0.0);
  @override
  Finder build() => none;

  /// `fps` is a speed that the way of filming asks for, whatever the camera does. 0 is none.
  void ask({double? shape, bool plain = false, bool film = false, double fps = 0}) =>
      state = (shape: shape, plain: plain, film: film, fps: fps);
}

final finderProvider = NotifierProvider<FinderWish, Finder>(FinderWish.new);

final captureProvider = Provider<Capture>((ref) {
  if (FakeCapture.wanted) return FakeCapture();
  final c = NativeCapture();
  ref.onDispose(c.end);
  return c;
});

/// What the camera page needs to know.
@immutable
class Shooting {
  const Shooting({
    this.live,
    this.capture = const CaptureState(),
    this.lenses = const [],
    this.side = Side.back,
    this.zoom = 1,
    this.ev = 0,
    this.at,
    this.lightAt,
    this.guarded = 0,
    this.locked = false,
    this.countdown = 0,
    this.presses = 0,
    this.taking = 0,
    this.trouble,
    this.ratio = 0.75,
    this.lying = false,
  });

  final LivePicture? live;
  final CaptureState capture;
  final List<Lens> lenses;
  final Side side;

  /// Seen from the usual lens.
  final double zoom;
  final double ev;

  /// Where a finger asked for focus and light, 0 to 1 in the picture on the screen.
  final (double, double)? at;

  /// Where only the light is measured, when that is another place than [at].
  final (double, double)? lightAt;

  /// Steps of light that are taken away so that white is not lost, 0 or less.
  final double guarded;
  final bool locked;

  /// Seconds left of the timer.
  final int countdown;

  /// Goes up with each photo, so that the page can blink.
  final int presses;

  /// Photos that the camera has not handed over yet.
  final int taking;
  final Trouble? trouble;

  /// Width to height of the picture on the screen.
  final double ratio;

  /// The feed lies, as on a computer.
  final bool lying;

  List<Lens> get here => [
    for (final l in lenses)
      if (l.side == side) l,
  ];
  bool get canTurn => {for (final l in lenses) l.side}.length > 1 || webcams.length > 1;

  /// All cameras of a computer. Only one of them runs.
  List<Lens> get webcams => side == Side.outside ? here : const [];
  bool get canLight => here.isEmpty || here.any((l) => l.light);
  double get least => here.isEmpty ? 1 : here.map((l) => l.factor).reduce(min);
  double get most =>
      here.isEmpty ? 1 : here.map((l) => l.factor * (l.factor >= 1 ? l.maxZoom / l.factor : 1)).reduce(max);
  bool get hasFlash => here.any((l) => l.flash);
  bool get isFront => side == Side.front;
  bool get canBoth => here.any((l) => l.pairs);
  bool get canNatural => here.any((l) => l.raw);

  /// The lens that sees this zoom, and what can be set on it by hand.
  ProCan get can {
    if (here.isEmpty) return const ProCan();
    final all = [...here]..sort((a, b) => a.factor.compareTo(b.factor));
    return all.lastWhere((l) => l.factor <= zoom + 0.001, orElse: () => all.first).pro;
  }

  /// Phones know how they are held. Computers do not.
  bool get canTilt => side != Side.outside;

  Shooting copyWith({
    LivePicture? Function()? live,
    CaptureState? capture,
    List<Lens>? lenses,
    Side? side,
    double? zoom,
    double? ev,
    (double, double)? Function()? at,
    (double, double)? Function()? lightAt,
    double? guarded,
    bool? locked,
    int? countdown,
    int? presses,
    int? taking,
    Trouble? Function()? trouble,
    double? ratio,
    bool? lying,
  }) => Shooting(
    live: live == null ? this.live : live(),
    capture: capture ?? this.capture,
    lenses: lenses ?? this.lenses,
    side: side ?? this.side,
    zoom: zoom ?? this.zoom,
    ev: ev ?? this.ev,
    at: at == null ? this.at : at(),
    lightAt: lightAt == null ? this.lightAt : lightAt(),
    guarded: guarded ?? this.guarded,
    locked: locked ?? this.locked,
    countdown: countdown ?? this.countdown,
    presses: presses ?? this.presses,
    taking: taking ?? this.taking,
    trouble: trouble == null ? this.trouble : trouble(),
    ratio: ratio ?? this.ratio,
    lying: lying ?? this.lying,
  );
}

/// Makes the film around a photo, while its shot is already in the roll. What it says goes to the shot.
typedef KeepMoment = Future<({String film, Map<String, Object?> facts})?> Function(
  Directory folder,
  Recipe recipe,
  DateTime at,
);

/// The camera at work: it keeps the feed, the look and the settings together, and turns presses into shots.
class Shooter extends Notifier<Shooting> {
  Capture get _capture => ref.read(captureProvider);
  StreamSubscription<CaptureState>? _states;
  StreamSubscription<void>? _moved;
  final _dice = Random();
  late var _seed = _dice.nextInt(1 << 31);
  Timer? _count;
  Timer? _clock;
  int _minute = DateTime.now().minute;
  bool _open = false;
  int _pixels = 1080;
  Future<void> _turn = Future.value();

  @override
  Shooting build() {
    ref.onDispose(() {
      unawaited(_states?.cancel());
      unawaited(_moved?.cancel());
      _count?.cancel();
      _clock?.cancel();
    });
    ref
      ..listen(chosenProvider, (_, _) => _relook())
      ..listen(secondProvider, (_, _) => _relook())
      ..listen(finderProvider, (a, b) {
        _relook();
        if (a?.film != b.film || a?.fps != b.fps) _reshape();
      })
      ..listen(askProvider, (_, _) => _set())
      ..listen(deepProvider, (a, b) {
        _relook();
        if ((a == null) != (b == null)) _set();
      });
    ref.listen(settingsProvider, (a, b) {
      if (a == null) return;
      if (<Setting<Object>>[
        tweaks,
        shapeSetting,
        extrasSetting,
        flashSetting,
        ownShape,
        if (ref.read(finderProvider).film) ...[filmSpeed, filmSteady, filmTape, filmVoice],
      ].any((s) => a.pick<Object>(s) != b.pick<Object>(s))) {
        _relook();
        if (a.pick(filmSpeed) != b.pick(filmSpeed)) _reshape();
      }
      if ([flashSetting, quietSetting].any((s) => a.pick<Object>(s) != b.pick<Object>(s))) _set();
      if (a.pick(mirrorSetting) != b.pick(mirrorSetting)) _reshape();
    });
    return const Shooting();
  }

  Map<String, Object?> get _settings => ref.read(settingsProvider);

  bool get _quiet => _settings.pick(quietSetting);

  /// Nothing shines in quiet mode, whatever is chosen.
  FlashMode get _flash =>
      _quiet ? FlashMode.off : FlashMode.values.asNameMap()[_settings.pick(flashSetting)] ?? FlashMode.off;

  /// One thing after the other: opening, closing and turning never overlap.
  Future<void> _inTurn(Future<void> Function() what) =>
      _turn = _turn.then((_) => what()).onError((e, _) => _trouble(e, Trouble.cameraFailed));

  void _trouble(Object? e, Trouble or) {
    if (e is! YfTrouble) Log.say(or.name, e);
    if (ref.mounted) state = state.copyWith(trouble: () => e is YfTrouble ? e.trouble : or);
  }

  void understood() => state = state.copyWith(trouble: () => null);

  // ---- the feed

  /// Starts the camera. Called when its page comes to the front.
  Future<void> open() => _inTurn(() async {
    _open = true;
    final all = await ref.read(camerasProvider.future);
    _states ??= _capture.states.listen(_hear);
    _moved ??= _capture.moved.listen((_) {
      if (!state.locked && state.ev == 0) letGo();
    });
    if (state.lenses.isEmpty) {
      final lenses = await _capture.lenses();
      if (lenses.isEmpty) {
        state = state.copyWith(capture: const CaptureState(status: CaptureStatus.missing));
        return;
      }
      final side = lenses.any((l) => l.side == Side.back) ? Side.back : lenses.first.side;
      state = state.copyWith(lenses: lenses, side: side, lying: side == Side.outside);
    }
    if (state.live == null) {
      // A camera that is not one of the 88 may still be read. Waiting for it is better than another one for a moment.
      if (_settings.pick(foundSetting).isNotEmpty) await ref.read(secretCamerasProvider.future);
      final c = ref.read(chosenProvider) ?? all.first;
      state = state.copyWith(ratio: _ratio(c));
      final live = await ref.read(openLiveProvider)(_shape(), _recipe(c));
      _shown = c.id;
      state = state.copyWith(live: () => live);
      // What was chosen or changed while it opened.
      _relook();
      _reshape();
    }
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 5), _tick);
    await _start();
  });

  Future<void> _start() async {
    final here = state.here;
    if (here.isEmpty || state.live == null) return;
    final lens = webcam ?? here.reduce((a, b) => (a.factor - 1).abs() <= (b.factor - 1).abs() ? a : b);
    await _capture.open(lens, state.live!.id, _wanted());
  }

  /// The webcam in use, or null on a phone.
  Lens? get webcam {
    final all = state.webcams, last = _settings.pick(webcamSetting);
    return all.where((l) => l.id == last).firstOrNull ?? all.firstOrNull;
  }

  Future<void> useWebcam(Lens l) => _inTurn(() async {
    ref.read(settingsProvider.notifier).set(webcamSetting, l.id);
    letGo();
    await _start();
  });

  /// A camera was plugged in or pulled out.
  Future<void> lookAgain() async {
    await _inTurn(() async {
      final was = webcam?.id;
      final lenses = await _capture.lenses();
      if (!ref.mounted) return;
      final runs = state.capture.runs;
      if (lenses.isEmpty) {
        state = state.copyWith(
          lenses: const [],
          capture: const CaptureState(status: CaptureStatus.missing),
        );
        return;
      }
      if (state.lenses.isEmpty) return;
      state = state.copyWith(lenses: lenses);
      if (_open && (!runs || webcam?.id != was)) await _start();
    });
    // The first one there is opens the whole way.
    if (ref.mounted && _open && state.lenses.isEmpty) await open();
  }

  /// Gives the camera back to the system. The last picture stays on the screen.
  Future<void> close() {
    cancelTimer();
    _clock?.cancel();
    return _inTurn(() async {
      _open = false;
      await _capture.close();
    });
  }

  void _hear(CaptureState now) {
    if (!ref.mounted) return;
    final before = state.capture;
    state = state.copyWith(capture: now);
    if (before.quarters != now.quarters || before.cut != now.cut || before.hot != now.hot) _reshape();
  }

  CaptureSettings _wanted() {
    (double, double)? feed((double, double)? at) => at == null ? null : _onFeed(at);
    final ask = ref.read(askProvider).within(state.can);
    return CaptureSettings(
      zoom: state.zoom,
      ev: state.ev + state.guarded,
      flash: _flash,
      focusAt: feed(state.at),
      lightAt: feed(state.lightAt ?? state.at),
      locked: state.locked,
      natural: ask.kind == PhotoKind.natural && !_quick,
      pro: ask,
      quick: _quick,
      quiet: _quiet,
      hold: _hold,
      depth: ref.read(deepProvider) != null,
    );
  }

  double? _hold;

  /// Light and focus stay as they are, with frames of up to this many seconds. Null lets the camera do what it likes.
  void holdStill(double? seconds) {
    if (seconds == _hold) return;
    _hold = seconds;
    _set();
  }

  /// From a place in the picture to the same place in the whole upright feed, which is larger.
  (double, double) _onFeed((double, double) at) {
    final c = state.capture;
    final feed = c.quarters.isOdd ? c.high / c.wide : c.wide / c.high;
    var (w, h) = state.ratio < feed ? (state.ratio / feed, 1.0) : (1.0, feed / state.ratio);
    w /= max(1, c.cut);
    h /= max(1, c.cut);
    // The camera counts from the left of a mirror when it looks at the person.
    final x = state.side == Side.front && !_mirrored ? 1 - at.$1 : at.$1;
    return (0.5 + (x - 0.5) * w, 0.5 + (at.$2 - 0.5) * h);
  }

  bool _quick = false;

  /// Many photos in a row from now on, or no longer.
  void quick({required bool on}) {
    _quick = on;
    _set();
  }

  void _set() {
    if (_open) unawaited(_capture.set(_wanted()).onError((e, _) => Log.say('set', e)));
  }

  // ---- the look

  Recipe _recipe(Camera c, {DateTime? at}) {
    var r = recipeFor(c, _settings, seed: _seed, now: at, flashes: flashes, second: ref.read(secondProvider));
    if (signed(_settings) case final own?) r = r.copyWith(rest: {...r.rest, 'data': own});
    r = r.withDepth(ref.read(deepProvider));
    if (ref.read(finderProvider).film) return filmed(r, c, _settings, fps: ref.read(finderProvider).fps);
    if (!ref.read(finderProvider).plain) return r;
    return r.copyWith(
      rest: {
        for (final e in r.rest.entries)
          if (e.key != Extra.frame.name && e.key != Extra.stamp.name) e.key: e.value,
      },
    );
  }

  double _ratio(Camera c) => switch (ref.read(finderProvider)) {
    (shape: final own?, plain: _, film: _, fps: _) => own,
    (shape: _, plain: _, :final film, fps: _) => shapeOf(
      c,
      _settings,
      lying: state.lying,
      usual: film ? 16 / 9 : 4 / 3,
    ),
  };

  /// The lamp lights the next shot for sure, so the flash of the camera shows on it.
  bool get flashes => state.hasFlash && const {FlashMode.on, FlashMode.always}.contains(_flash);

  /// The front camera shows a mirror, unless the person wants to see what others see. The photo is the same as the screen.
  bool get _mirrored => state.side == Side.front && _settings.pick(mirrorSetting);

  LiveShape _shape() {
    final hot = state.capture.hot;
    final wide = hot ? min(_pixels, 720) : _pixels;
    final lying = state.ratio > 1;
    // Even numbers, and the longer side decides, so that no shape costs more than another.
    final long = wide * 4 / 3;
    var w = lying ? long : min(wide.toDouble(), long * state.ratio);
    if (!lying && w / state.ratio > long) w = long * state.ratio;
    final h = w / state.ratio;
    final film = ref.read(finderProvider).film;
    return LiveShape(
      wide: (w / 2).round() * 2,
      high: (h / 2).round() * 2,
      quarters: state.capture.quarters,
      mirror: _mirrored,
      zoom: max(1, state.capture.cut),
      seed: _seed,
      fps: !film
          ? 0
          : ref.read(finderProvider).fps > 0
          ? ref.read(finderProvider).fps
          : fpsOf(ref.read(chosenProvider), _settings),
      film: film,
    );
  }

  /// How many pixels the picture has across on this screen. More would only make the device warm.
  void sharpFor(double pixels) {
    final want = pixels.round().clamp(320, 1290);
    if ((want - _pixels).abs() < 8) return;
    _pixels = want;
    _reshape();
  }

  void _reshape() {
    final live = state.live;
    if (live != null) unawaited(live.shape(_shape()).onError((e, _) => Log.say('shape', e)));
  }

  void _relook() {
    final c = ref.read(chosenProvider);
    if (c == null) return;
    final ratio = _ratio(c);
    final other = ratio != state.ratio;
    if (other) state = state.copyWith(ratio: ratio);
    if (state.live != null) unawaited(_show(c));
    if (other) _reshape();
  }

  bool _showing = false;
  Camera? _next;
  String? _shown;

  /// Puts the look on the live picture. While one is made ready only the newest of the others waits, so that a slider
  /// never runs behind its finger.
  Future<void> _show(Camera c) async {
    _next = c;
    if (_showing) return;
    _showing = true;
    try {
      while (_next != null && ref.mounted) {
        final now = _next!;
        _next = null;
        final live = state.live;
        if (live == null) continue;
        // Another camera runs over the picture. The same one with other numbers follows its slider at once.
        final other = _shown != null && _shown != now.id;
        _shown = now.id;
        if (!other) {
          await live.look(_recipe(now));
        } else if (PlatformDispatcher.instance.accessibilityFeatures.disableAnimations) {
          await live.look(_recipe(now), comes: Comes.fade, ms: 120);
        } else {
          final back = ref.read(chosenProvider.notifier).way < 0;
          await live.look(_recipe(now), comes: back ? Comes.toRight : Comes.toLeft, ms: 300);
        }
      }
    } on Object catch (e) {
      Log.say('look', e);
    } finally {
      _showing = false;
    }
  }

  /// The date on the live picture goes on with the clock.
  void _tick(Timer _) {
    final now = DateTime.now().minute;
    if (now == _minute) return;
    _minute = now;
    final c = ref.read(chosenProvider);
    if (c != null && Extras.of(_settings).on(c, Extra.stamp) != null) _relook();
  }

  // ---- what a finger does

  void zoom(double to) {
    final z = to.clamp(state.least, state.most).toDouble();
    if (z == state.zoom) return;
    state = state.copyWith(zoom: z);
    _set();
  }

  void focus((double, double) at, {bool lock = false}) {
    // The place of the light stays where it was put, unless both are held anew.
    state = state.copyWith(at: () => at, locked: lock, ev: 0, lightAt: lock ? () => null : null);
    _set();
  }

  /// Focus stays where it is, and the light is measured somewhere else. Null brings both together again.
  void measure((double, double)? at) {
    state = state.copyWith(lightAt: () => at, ev: 0);
    _set();
  }

  /// Keeps white from being lost, see `Guard`.
  void guard(double by) {
    final to = by.clamp(-3.0, 0.0);
    if ((to - state.guarded).abs() < 1e-6) return;
    state = state.copyWith(guarded: to);
    _set();
  }

  void hold({required bool on}) {
    state = state.copyWith(locked: on);
    _set();
  }

  /// Focus and light are up to the device again.
  void letGo() {
    if (state.at == null && state.lightAt == null && state.ev == 0 && !state.locked) return;
    state = state.copyWith(at: () => null, lightAt: () => null, locked: false, ev: 0);
    _set();
  }

  void light(double ev) {
    state = state.copyWith(ev: ev.clamp(-3, 3).toDouble());
    _set();
  }

  Future<void> turnAround() async {
    final all = state.webcams;
    if (all.length > 1) return useWebcam(all[(all.indexWhere((l) => l.id == webcam?.id) + 1) % all.length]);
    return _otherSide();
  }

  Future<void> _otherSide() => _inTurn(() async {
    final sides = {for (final l in state.lenses) l.side}.toList();
    if (sides.length < 2) return;
    final side = sides[(sides.indexOf(state.side) + 1) % sides.length];
    state = state.copyWith(side: side, zoom: 1, ev: 0, at: () => null, lightAt: () => null, locked: false);
    _reshape();
    await _start();
  });

  // ---- the shutter

  /// The shutter button. With a timer it counts first, and a second press stops the counting. `after` counts that many seconds,
  /// whatever the timer says, for a smile or a raised hand.
  void press({int? after}) {
    if (state.countdown > 0) return cancelTimer();
    if (!state.capture.runs) return;
    // What is on its way in a mode ends at once.
    if (ref.read(runProvider).busy) return _go(1);
    final wait = after ?? _settings.pick(timerSetting).toInt();
    final row = after != null ? 1 : _settings.pick(rowSetting).toInt().clamp(1, 10);
    if (wait == 0) return _go(1);
    state = state.copyWith(countdown: wait);
    _count = Timer.periodic(const Duration(seconds: 1), (t) {
      state = state.copyWith(countdown: state.countdown - 1);
      if (state.countdown > 0) return;
      t.cancel();
      _go(row);
    });
  }

  /// What the shutter does in the mode that is on.
  void _go(int row) {
    if (steadies(_settings) && !ref.read(runProvider).busy && !ref.read(finderProvider).film) {
      unawaited(ref.read(calmProvider)().whenComplete(() => ref.mounted && state.capture.runs ? _now(row) : null));
    } else {
      _now(row);
    }
  }

  void _now(int row) {
    final stop = ref.read(runProvider.notifier).stop;
    final own = stop == null ? ref.read(modeProvider).press : (_) => stop();
    if (own != null) {
      unawaited(own(ref.read(modeHandsProvider)).onError((e, _) => _trouble(e, Trouble.photoFailed)));
    } else if (row <= 1 && state.can.joinsNight && ref.read(askProvider).kind == PhotoKind.night) {
      unawaited(takeNight(ref.read(modeHandsProvider)).onError((e, _) => _trouble(e, Trouble.photoFailed)));
    } else if (row <= 1 && !_quick && (ref.read(longProvider).runs || nightNow(ref, state.capture) > 0)) {
      unawaited(ref.read(longProvider.notifier).press(LongWay.night, (now) => nightNow(ref, now)));
    } else {
      unawaited(row > 1 ? _row(row) : shoot());
    }
  }

  void cancelTimer() {
    _count?.cancel();
    if (state.countdown > 0) state = state.copyWith(countdown: 0);
  }

  Future<void> _row(int n) async {
    for (var i = 0; i < n && ref.mounted && state.capture.runs; i++) {
      await shoot();
      if (i + 1 < n) await Future<void>.delayed(const Duration(milliseconds: 400));
    }
  }

  /// How a picture of this moment is developed, with the dust and leaks that are on the screen.
  Recipe? recipeNow({DateTime? at}) {
    final c = ref.read(chosenProvider);
    if (c == null) return null;
    final recipe = _recipe(c, at: at);
    final mirror = _mirrored && _settings.pick(mirrorSetting);
    final cut = max(1.0, state.capture.cut);
    return recipe.copyWith(
      rest: {...recipe.rest, 'shape': state.ratio, if (mirror) 'mirror': true, if (cut > 1) 'cut': cut},
    );
  }

  /// The page blinks, and the next picture gets other dust. For pictures that a mode takes by itself.
  void blink() {
    state = state.copyWith(presses: state.presses + 1, trouble: () => null);
    _nextSeed();
  }

  /// One more original for a shot that has some already, as a file in `folder`.
  Future<Taken> takeMore(String folder) async {
    // Many photos in a second would make the picture flicker, and a burst shows its number.
    state = state.copyWith(
      presses: _quick ? state.presses : state.presses + 1,
      taking: state.taking + 1,
      trouble: () => null,
    );
    try {
      await Directory(folder).create(recursive: true);
      return await _capture.take(folder);
    } finally {
      if (ref.mounted) state = state.copyWith(taking: state.taking - 1);
    }
  }

  /// Pictures right after one another into `folder`, each with its own light or distance. `have` hears how many there are.
  Future<List<Taken>> takeMany(String folder, List<RowStep> steps, void Function(int have) have) async {
    final usual = _wanted();
    final capture = _capture;
    state = state.copyWith(presses: state.presses + 1, taking: state.taking + 1, trouble: () => null);
    try {
      if (capture is ProCapture) {
        final all = await (capture as ProCapture).row(folder, steps);
        if (all != null) {
          _nextSeed();
          return all;
        }
      }
      // One photo after the other. The camera gets a moment for each to follow.
      final all = <Taken>[];
      for (final (i, s) in steps.indexed) {
        await capture.set(
          usual.copyWith(
            ev: usual.ev + s.ev,
            pro: s.focus == null ? null : usual.pro.copyWith(focus: () => s.focus),
          ),
        );
        if (i > 0 && (s.ev != steps[i - 1].ev || s.focus != steps[i - 1].focus)) {
          await Future<void>.delayed(const Duration(milliseconds: 450));
        }
        final into = i == 0 ? folder : p.join(folder, 'next-$i');
        await Directory(into).create(recursive: true);
        var t = await capture.take(into);
        if (i > 0) {
          final to = p.join(folder, '${i + 1}${p.extension(t.path)}');
          await File(t.path).rename(to);
          await Directory(into).delete(recursive: true);
          t = Taken(to, quarters: t.quarters);
        }
        all.add(t);
        have(all.length);
        if (ref.mounted) state = state.copyWith(presses: state.presses + 1);
      }
      _nextSeed();
      return all;
    } finally {
      _set();
      if (ref.mounted) state = state.copyWith(taking: state.taking - 1);
    }
  }

  void say(Object? e, Trouble or) => _trouble(e, or);

  /// Set while photos keep their moment.
  KeepMoment? moment;

  /// Set while a photo is made in another way, of both sides for example.
  Future<Shot?> Function()? instead;

  /// The film of a photo is there, or there is none. Only then the photo is handed to the photos of the system.
  Future<void> _lives(String id, Future<({String film, Map<String, Object?> facts})?> keeping) async {
    final made = await keeping;
    if (!ref.mounted) return;
    await ref
        .read(shotsProvider.notifier)
        .change(
          id,
          (s) => s.copyWith(
            film: made?.film,
            rest: {
              for (final e in s.rest.entries)
                if (e.key != 'living') e.key: e.value,
              ...?made?.facts,
            },
          ),
        );
    if (ref.mounted) ref.read(darkroomProvider.notifier).finish(id);
  }

  /// Takes one photo now, also while others are on their way. `more` goes into its recipe. One that `grows` gets more
  /// originals, so it is not handed to the photos of the system yet.
  Future<Shot?> shoot({Map<String, dynamic> more = const {}, bool grows = false}) async {
    final c = ref.read(chosenProvider);
    if (c == null || !state.capture.runs) return null;
    if (instead case final other? when !grows && more.isEmpty) return other();
    final shots = ref.read(shotsProvider.notifier);
    final ratio = state.ratio;
    final at = DateTime.now();
    // This picture gets the dust and leaks that were on the screen, the next one gets others.
    var recipe = recipeNow(at: at)!;
    recipe = recipe.copyWith(rest: {...recipe.rest, ...more});
    state = state.copyWith(presses: state.presses + 1, taking: state.taking + 1, trouble: () => null);
    Directory? made;
    try {
      final folder = made = shots.folder(at: at);
      final places = ref.read(placesProvider);
      final flat = recipe;
      recipe = flat.deepIn(folder.path, places);
      final taking = _capture.take(folder.path);
      final keeping = grows ? null : moment?.call(folder, recipe, at);
      _nextSeed();
      final (taken, _) = await (taking, shots.noteDown(folder, recipe)).wait;
      final turned = taken.quarters.isOdd && ratio != 1;
      if (turned || taken.quarters != 0 && recipe.depth != null) {
        recipe = flat.deepIn(folder.path, places, quarters: taken.quarters);
        if (turned) recipe = recipe.copyWith(rest: {...recipe.rest, 'shape': 1 / ratio});
        await shots.noteDown(folder, recipe);
      }
      final shot = Shot(
        id: p.basename(folder.path),
        folder: folder.path,
        taken: at,
        original: p.basename(taken.path),
        raw: taken.raw == null || taken.raw == taken.path ? null : p.basename(taken.raw!),
        film: taken.film == null ? null : p.basename(taken.film!),
        camera: c.id,
        albums: [?ref.read(albumProvider)?.name],
        ratio: turned ? 1 / ratio : ratio,
        rest: {...waitsFor(_settings, ref.read(shotsProvider), at), if (keeping != null) 'living': true},
        saved: grows,
      );
      await shots.add(shot);
      if (keeping != null) unawaited(_lives(shot.id, keeping));
      if (ref.mounted) await endRolls(shots, ref.read(shotsProvider), _settings.pick(filmSetting).toInt());
      if (ref.mounted && !shot.rest.containsKey('waits') && fades(c, _settings))
        ref.read(fadingProvider.notifier).begin(shot.id);
      if (ref.mounted) ref.read(darkroomProvider.notifier).develop(shot.id);
      return shot;
    } on ParallelWaitError catch (e) {
      final (AsyncError? a, AsyncError? b) = e.errors as (AsyncError?, AsyncError?);
      _trouble((a ?? b)?.error, Trouble.photoFailed);
      // Without an original there is nothing to keep. With one, the next start finds it.
      if (a != null) await made?.delete(recursive: true).then((_) {}, onError: (Object _) {});
    } on Object catch (e) {
      _trouble(e, Trouble.photoFailed);
    } finally {
      if (ref.mounted) state = state.copyWith(taking: state.taking - 1);
    }
    return null;
  }

  /// The next picture gets other dust.
  void nextSeed() => _nextSeed();

  void _nextSeed() {
    _seed = _dice.nextInt(1 << 31);
    if (_settings.pick(luckSetting)) ref.read(chosenProvider.notifier).luck(_dice);
    _relook();
    _reshape();
  }
}

final shooterProvider = NotifierProvider<Shooter, Shooting>(Shooter.new);
