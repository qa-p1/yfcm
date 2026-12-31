import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../albums.dart';
import '../cameras.dart';
import '../capture/capture.dart';
import '../capture/hands.dart';
import '../darkroom.dart';
import '../errors.dart';
import '../look/extras.dart';
import '../log.dart';
import '../looks.dart';
import '../modes.dart';
import '../recipe.dart';
import '../settings.dart';
import '../shooter.dart';
import '../shots.dart';
import 'both.dart';
import 'choices.dart';
import 'reel.dart';
import 'writer.dart';

/// How filming goes on.
@immutable
class FilmNow {
  const FilmNow({
    this.on = false,
    this.closing = false,
    this.paused = false,
    this.seconds = 0,
    this.lost = 0,
    this.bytes = 0,
    this.code,
    this.minutes,
    this.kept = 0,
    this.hears = false,
    this.can = const FilmCan(),
  });

  final bool on;

  /// The end is written. It takes a moment.
  final bool closing;
  final bool paused;

  /// Length of the film.
  final double seconds;

  /// Pictures that the device was too slow for.
  final int lost;
  final double bytes;

  /// Number of the first picture for the time code.
  final int? code;

  /// How many minutes still go onto the disk.
  final double? minutes;

  /// Seconds that are kept before the press.
  final double kept;

  /// A microphone runs.
  final bool hears;

  /// What the lens in use can do.
  final FilmCan can;

  FilmNow copyWith({
    bool? on,
    bool? closing,
    bool? paused,
    double? seconds,
    int? lost,
    double? bytes,
    int? Function()? code,
    double? Function()? minutes,
    double? kept,
    bool? hears,
    FilmCan? can,
  }) => FilmNow(
    on: on ?? this.on,
    closing: closing ?? this.closing,
    paused: paused ?? this.paused,
    seconds: seconds ?? this.seconds,
    lost: lost ?? this.lost,
    bytes: bytes ?? this.bytes,
    code: code == null ? this.code : code(),
    minutes: minutes == null ? this.minutes : minutes(),
    kept: kept ?? this.kept,
    hears: hears ?? this.hears,
    can: can ?? this.can,
  );
}

/// What a film is made for. A mode says it, and a long press on the shutter is `usual`.
enum FilmWay {
  usual,
  lapse,
  before,
  slow;

  /// By the names in `lib/camera/film/modes.dart`.
  static FilmWay of(ShootMode m) => values.asNameMap()[m.id] ?? usual;
}

/// Films with the live picture: it sets the stage while a film mode is on, begins, pauses and ends a film, and puts it into
/// the roll. What was filmed is on the disk from the first second on.
class Films extends Notifier<FilmNow> {
  Reel get _reel => ref.read(reelProvider);
  FilmHands get _hands => ref.read(handsProvider);
  Shooter get _shooter => ref.read(shooterProvider.notifier);
  Shooting get _s => ref.read(shooterProvider);
  Map<String, Object?> get _settings => ref.read(settingsProvider);

  Timer? _watch;
  Timer? _glide;
  FeedWish? _feed;
  bool _staged = false;
  bool _asked = false;
  ({
    Directory folder,
    DateTime at,
    Recipe recipe,
    String plain,
    String looked,
    FilmSize size,
    double fps,
    double lapse,
    bool deep,
  })?
  _film;
  bool _seen = false;
  FilmWay get _way => FilmWay.of(ref.read(modeProvider));

  @override
  FilmNow build() {
    ref
      ..onDispose(() {
        _watch?.cancel();
        _glide?.cancel();
      })
      ..listen(finderProvider.select((f) => f.film), (_, _) => _again())
      ..listen(chosenProvider, (_, _) => _again())
      ..listen(modeProvider, (_, _) => _again())
      ..listen(bothProvider.select((b) => (b.second?.id, b.corner)), (_, _) => _again())
      ..listen(
        shooterProvider.select((s) => (s.live?.id, s.ratio, s.capture.turned, s.side, s.capture.runs, s.lenses.length)),
        (_, _) => _again(),
      )
      ..listen(settingsProvider, (a, b) {
        const mine = <Setting<Object>>[
          filmSize, filmSpeed, filmTape, filmVoice, filmSteady, filmTone, filmGain, filmWind, filmEar, filmListen, //
          holdUp, filmPack, filmRate, filmDisk, liveSetting, slowTimes, lapseLong,
        ];
        if (a == null || mine.any((s) => a.pick(s) != b.pick(s))) _again();
        // Turning it on is the first real use of the microphone, so that is when the system may ask.
        if (a != null && !a.pick(liveSetting) && b.pick(liveSetting)) unawaited(_hear(ask: true));
      });
    Future.microtask(_again);
    return const FilmNow();
  }

  // ---- the stage

  void _again() {
    if (_asked || !ref.mounted) return;
    _asked = true;
    // Several things change at once with a camera. The stage is set for all of them.
    scheduleMicrotask(() {
      _asked = false;
      if (ref.mounted) unawaited(_stage().onError((e, _) => Log.say('stage', e)));
    });
  }

  Future<void> _stage() async {
    final live = _s.live?.id;
    if (live == null) return;
    if (_lives || _beside) return _stageMoment(live);
    _shooter
      ..moment = null
      ..instead = null;
    if (!ref.read(finderProvider).film) {
      if (!_staged || state.on || state.closing) return;
      _staged = false;
      _watch?.cancel();
      _reel.words(live);
      await _reel.ring(live, seconds: 0);
      await _reel.stage(live, null, null);
      if (_feed != null) {
        _feed = null;
        await _hands.ready(null);
      }
      await _deaf();
      return;
    }
    // How the device was held when the film began counts until its end.
    if (state.on || state.closing) return;
    final c = ref.read(chosenProvider);
    if (c == null) return;
    _staged = true;
    // The look and the movement on the screen are those of this speed.
    final quick = _way == FilmWay.slow ? _fps(c) : 0.0;
    if (ref.read(finderProvider).fps != quick) ref.read(finderProvider.notifier).ask(film: true, fps: quick);
    await _setStage(live, c);
    _words(live, c);
    _hearing();
    if (_s.capture.runs) await _setFeed(c);
    if (!ref.mounted) return;
    final keep = _way == FilmWay.before ? max(5, _settings.pick(holdUp)).toDouble() : 0.0;
    await _reel.ring(live, seconds: keep, fps: min(30, fpsOf(c, _settings)), plainLongest: _size.long);
    if (_settings.pick(filmVoice) != 'none') await _hear(ask: false);
    _tick();
  }

  /// Photos keep the moment around them. Modes that make one picture out of several do not.
  bool get _lives {
    final mode = ref.read(modeProvider);
    return _settings.pick(liveSetting) && !ref.read(finderProvider).film && !mode.films && mode.press == null;
  }

  /// A photo of both sides needs the stage too, because the second picture is laid on it.
  bool get _beside {
    final mode = ref.read(modeProvider);
    return !ref.read(finderProvider).film && mode.press == null && ref.read(bothProvider).second != null;
  }

  static const _momentShort = 1080;

  /// The live picture in the size of the small film around a photo, and its last seconds in memory.
  Future<void> _stageMoment(int live) async {
    if (state.on || state.closing || ref.read(chosenProvider) == null) return;
    if (_feed != null) {
      _feed = null;
      await _hands.ready(null);
    }
    _staged = true;
    final size = FilmSize.of(_s.ratio, _momentShort, turned: _s.capture.turned);
    final stage = FilmStage(wide: size.wide, high: size.high, turned: _s.capture.turned, front: _s.isFront);
    _reel.words(live);
    await _reel.stage(live, stage, _shooter.recipeNow());
    if (!ref.mounted) return;
    final both = ref.read(bothProvider.notifier);
    _shooter.instead = _beside ? both.photo : null;
    if (_beside) unawaited(both.follow(stage, _shooter.recipeNow()));
    // A photo of both sides is a page, and a page has no moment.
    final lives = _lives && !_beside;
    await _reel.ring(live, seconds: lives ? liveBefore : 0, plainLongest: size.long);
    if (!ref.mounted) return;
    _shooter.moment = lives ? moment : null;
    if (!lives) return;
    _hearing();
    await _hear(ask: false);
  }

  /// The film around a photo that is taken now, with its look and without.
  Future<({String film, Map<String, Object?> facts})?> moment(Directory folder, Recipe recipe, DateTime at) async {
    final live = _s.live?.id;
    if (live == null) return null;
    try {
      final kinds = await _reel.kinds();
      final kind = kinds.first;
      final ending = await _reel.ending(kind);
      final mark = _mark();
      final size = FilmSize.of(_s.ratio, _momentShort, turned: _s.capture.turned);
      final looked = 'live.$ending', plain = 'live-plain.$ending';
      final made = await _reel.save(
        live,
        ReelOrder(
          looked: p.join(folder.path, looked),
          plain: p.join(folder.path, plain),
          plan: filmPlan(
            wide: size.wide,
            high: size.high,
            kind: kind,
            rate: state.hears ? 48000 : 0,
            channels: 2,
            taken: at,
            camera: recipe.camera,
            liveId: mark,
          ),
          plainLongest: size.long,
          lapse: 1,
          long: 0,
          voice: 'clean',
          hold: 0,
        ),
        before: liveBefore,
        after: liveAfter,
      );
      final whole = made.looked;
      if (whole == null || whole.frames < 2) return null;
      return (
        film: looked,
        facts: <String, Object?>{
          'mark': mark,
          'moment': _short3(made.moment),
          'seconds': _short3(whole.seconds),
          'plain': plain,
          'liveOf': recipe.camera,
        },
      );
    } on Object catch (e) {
      // The photo is safe. It is only a still one.
      Log.say('moment', e);
      return null;
    }
  }

  final _dice = Random();

  /// The name that ties a photo and its film together, a UUID as phones want it.
  String _mark() {
    final b = [for (var i = 0; i < 16; i++) _dice.nextInt(256)];
    b[6] = b[6] & 0x0f | 0x40;
    b[8] = b[8] & 0x3f | 0x80;
    final x = [for (final v in b) v.toRadixString(16).padLeft(2, '0')].join().toUpperCase();
    return [x.substring(0, 8), x.substring(8, 12), x.substring(12, 16), x.substring(16, 20), x.substring(20)].join('-');
  }

  FilmSize get _size => FilmSize.of(_s.ratio, _short, turned: _s.capture.turned);

  /// The size that was chosen, or the largest below it that this lens has at this speed. For slow motion the speed counts
  /// more than the size.
  int get _short {
    final want = _settings.pick(filmSize).toInt();
    final all = state.can.fastest;
    final has = all.keys.where((k) => k <= want).toList();
    if (has.isEmpty) return want;
    if (_way != FilmWay.slow) return has.reduce(max);
    final quick = has.where((k) => all[k]! >= _slowFps);
    return (quick.isEmpty ? has.where((k) => all[k] == has.map((h) => all[h]!).reduce(max)) : quick).reduce(max);
  }

  double get _slowFps => 30 * _settings.pick(slowTimes).toDouble();

  double _fps(Camera c) {
    final most = (state.can.fastest[_short] ?? 60).toDouble();
    return min(_way == FilmWay.slow ? _slowFps : fpsOf(c, _settings), most);
  }

  /// What the camera itself should do. For long light it leaves the shutter open as long as it can.
  double _feedFps(Camera c) {
    final long = _way == FilmWay.lapse ? _settings.pick(lapseLong).toDouble() : 0;
    return long > 0 ? max(1, 1 / long) : _fps(c);
  }

  Future<void> _setStage(int live, Camera c) {
    final size = _size;
    final stage = FilmStage(wide: size.wide, high: size.high, turned: _s.capture.turned, front: _s.isFront);
    unawaited(ref.read(bothProvider.notifier).follow(stage, _shooter.recipeNow()));
    return _reel.stage(live, stage, _shooter.recipeNow());
  }

  void _words(int live, Camera c) {
    if (tapeOf(c, _settings) != 'saved') return _reel.words(live);
    unawaited(() async {
      final full = await _hands.battery() ?? 100;
      if (!ref.mounted || !_staged) return;
      _reel.words(live, date: Extras.when(DateTime.now()), battery: (full / 25).ceil().clamp(0, 4));
    }());
  }

  void _hearing() => _reel.hearing(gain: _settings.pick(filmGain).toDouble(), wind: _settings.pick(filmWind));

  Lens? _known;

  /// Another device may stand behind the same lens, or it can do something else now.
  void askAgain() {
    _known = null;
    _feed = null;
    _again();
  }

  Future<void> _setFeed(Camera c) async {
    final lens = _shooter.webcam ?? _s.here.where((l) => l.factor == 1).firstOrNull ?? _s.here.firstOrNull;
    if (lens != null && lens != _known) {
      _known = lens;
      final can = await _hands.can(lens);
      if (!ref.mounted) return;
      state = state.copyWith(can: can);
      await _setStage(_s.live!.id, c);
    }
    final steady = _settings.pick(filmSteady);
    final wish = FeedWish(
      short: _short,
      fps: _feedFps(c),
      steady: state.can.steady.contains(steady) ? steady : 'off',
      log: _settings.pick(filmTone) == 'log' && state.can.log,
      cinema: ref.read(modeProvider).id == 'cinema' && state.can.cinema,
    );
    if (wish == _feed) return;
    _feed = wish;
    await _hands.ready(wish);
  }

  Future<Heard> _hear({required bool ask}) async {
    final said = await _hands.hear(_settings.pick(filmEar), ask: ask, listen: _settings.pick(filmListen));
    if (ref.mounted) state = state.copyWith(hears: said == Heard.yes);
    return said;
  }

  Future<void> _deaf() async {
    if (!state.hears) return;
    state = state.copyWith(hears: false);
    await _hands.deaf();
  }

  // ---- the red button

  /// Begins a film, or ends the one that is on its way.
  Future<void> press() => switch (_way) {
    _ when state.closing => Future.value(),
    FilmWay.before => saveBefore(),
    _ => state.on ? end() : begin(),
  };

  Future<void> begin() async {
    final film = ref.read(finderProvider).film;
    final live = _s.live?.id;
    final c = ref.read(chosenProvider);
    if (state.on || state.closing || live == null || c == null || !_s.capture.runs) return;
    // It may come out of a photo, when somebody holds the shutter. The picture keeps the shape that it has.
    if (!film) ref.read(finderProvider.notifier).ask(shape: _s.ratio, film: true);
    if (!_staged) {
      _staged = true;
      await _setStage(live, c);
      _words(live, c);
      _hearing();
    }
    final lapse = _way == FilmWay.lapse ? _settings.pick(lapseTimes).toDouble() : 1.0;
    final sound = lapse == 1 && _settings.pick(filmVoice) != 'none';
    if (sound && !state.hears) {
      final said = await _hear(ask: true);
      if (!ref.mounted) return;
      if (said == Heard.refused) _shooter.say(YfTrouble(Trouble.earsRefused), Trouble.earsRefused);
    }
    final at = DateTime.now();
    Directory? made;
    try {
      final deep = _deep;
      final order = await _order(c, at, lapse: lapse, sound: sound && state.hears, deep: deep);
      made = order.folder;
      if (deep != null) {
        await _hands.direct(order.deep, short: _short, fps: _fps(c), kind: deep, sound: sound && state.hears);
      }
      state = state.copyWith(
        on: true,
        paused: false,
        seconds: 0,
        lost: 0,
        bytes: 0,
        code: () => order.order.plan.timecode,
      );
      await _reel.begin(live, order.order);
      await _beginOther(c, at, sound: sound && state.hears);
      _film = (
        folder: order.folder,
        at: at,
        recipe: order.recipe,
        plain: _named(order.folder, deep == null ? order.order.plain : order.deep),
        deep: deep != null,
        looked: _named(order.folder, order.order.looked),
        size: _size,
        fps: order.order.plan.fps,
        lapse: lapse,
      );
      _seen = false;
      ref.read(runProvider.notifier)
        ..put(const ModeRun(busy: true))
        ..stop = end;
      _tick();
    } on Object catch (e) {
      state = state.copyWith(on: false);
      ref.read(runProvider.notifier).end();
      _shooter.say(e, Trouble.filmFailed);
      await made?.delete(recursive: true).then((_) {}, onError: (Object _) {});
    }
  }

  /// How the system packs the plain film by itself, with all the depth of its colours. Null where the engine writes both.
  String? get _deep {
    final can = state.can;
    if (_way != FilmWay.usual) return null;
    final want = _settings.pick(filmPack);
    if (can.deep.contains(want)) return want;
    return _settings.pick(filmTone) == 'log' && can.log && can.deep.isNotEmpty ? can.deep.first : null;
  }

  /// Where a film goes and what it is. With the look only, the one with the look is the original.
  Future<({Directory folder, Recipe recipe, ReelOrder order, String deep})> _order(
    Camera c,
    DateTime at, {
    required double lapse,
    required bool sound,
    String? deep,
  }) async {
    final shots = ref.read(shotsProvider.notifier);
    final folder = shots.folder(at: at);
    var recipe = _shooter.recipeNow(at: at)!;
    final size = _size;
    final fps = _fps(c);
    // Two films of so many pictures would be too much for most devices. The one with the look is the original then.
    final keep = deep != null || (_settings.pick(filmKeep) && fps <= 60);
    final look = deep == null || _settings.pick(filmLookToo);
    recipe = recipe.copyWith(rest: {...recipe.rest, 'shape': size.wide / size.high, if (!keep) 'baked': true});
    await shots.noteDown(folder, recipe);
    final kinds = await _reel.kinds();
    final want = _settings.pick(filmPack);
    final kind = kinds.contains(want) ? want : FilmKind.usual;
    final ending = await _reel.ending(kind);
    final to = await _disk(folder);
    return (
      folder: folder,
      recipe: recipe,
      deep: deep == null ? '' : p.join(to, 'original.mov'),
      order: ReelOrder(
        looked: !look ? '' : p.join(to, keep ? 'film.$ending' : 'original.$ending'),
        plain: keep && deep == null ? p.join(to, 'original.$ending') : '',
        plan: filmPlan(
          wide: size.wide,
          high: size.high,
          fps: fps,
          kind: kind,
          mbit: _settings.pick(filmRate).toDouble(),
          rate: sound ? 48000 : 0,
          channels: 2,
          taken: at,
          camera: c.name,
          timecode: codeAt(at, fps, _settings),
        ),
        plainLongest: size.long,
        lapse: lapse,
        long: lapse > 1 ? _settings.pick(lapseLong).toDouble() : 0,
        voice: voiceOf(c, _settings) == 'none' ? 'clean' : voiceOf(c, _settings),
        hold: ((c.reel['hold'] as num?) ?? 0).toDouble(),
      ),
    );
  }

  /// The folder of the shot, or one on a disk that is connected. When that is gone, the film goes to the roll as usual.
  Future<String> _disk(Directory folder) async {
    final disk = _settings.pick(filmDisk);
    if (disk.isEmpty) return folder.path;
    final on = Directory(p.join(disk, 'yfcm', p.basename(folder.path)));
    try {
      await on.create(recursive: true);
      return on.path;
    } on Object catch (e) {
      Log.say('disk', e);
      _shooter.say(YfTrouble(Trouble.diskGone), Trouble.diskGone);
      return folder.path;
    }
  }

  /// The name in the folder of the shot. What lies on another disk keeps its whole path.
  static String _named(Directory folder, String path) =>
      p.equals(p.dirname(path), folder.path) ? p.basename(path) : path;

  void pause() {
    final live = _s.live?.id;
    if (!state.on || live == null) return;
    final on = !state.paused;
    _reel.pause(live, on: on);
    if (_other case final o?) _reel.pause(o.live, on: on);
    if (_film?.deep ?? false) unawaited(_hands.directPause(on: on));
    state = state.copyWith(paused: on);
  }

  /// The film of the other side, when somebody wants both as files of their own.
  ({int live, Directory folder, DateTime at, Recipe recipe, ReelOrder order})? _other;

  Future<void> _beginOther(Camera c, DateTime at, {required bool sound}) async {
    final second = ref.read(bothProvider).second;
    if (second == null || ref.read(bothProvider.notifier).way != 'files') return;
    try {
      final later = at.add(const Duration(milliseconds: 1));
      final o = await _order(c, later, lapse: _film?.lapse ?? 1, sound: sound);
      await _reel.begin(second.id, o.order);
      _other = (live: second.id, folder: o.folder, at: later, recipe: o.recipe, order: o.order);
    } on Object catch (e) {
      // The first film goes on in any case.
      _shooter.say(e, Trouble.filmFailed);
    }
  }

  Future<void> _endOther() async {
    final o = _other;
    if (o == null) return;
    _other = null;
    await _look(o.live, o.folder);
    final made = await _reel.end(o.live);
    final whole = made.looked ?? made.plain;
    if (whole == null || whole.frames == 0) return;
    await _keep(
      o.folder,
      o.at,
      o.recipe,
      {
        'seconds': _short3(whole.seconds),
        'fps': o.order.plan.fps,
        'wide': o.order.plan.wide,
        'high': o.order.plan.high,
        'bytes': whole.bytes.toInt(),
        if (made.lost > 0) 'lost': made.lost,
      },
      looked: _named(o.folder, o.order.looked),
      plain: _named(o.folder, o.order.plain),
    );
  }

  /// Both films are whole when this is done, and the shot is in the roll.
  Future<Shot?> end() async {
    final live = _s.live?.id, film = _film;
    if (!state.on || state.closing || live == null || film == null) return null;
    state = state.copyWith(closing: true);
    _glide?.cancel();
    try {
      if (!_seen) await _look(live, film.folder);
      final made = await _reel.end(live);
      await _endOther().onError((e, _) => _shooter.say(e, Trouble.filmFailed));
      if (made.trouble case final why?) {
        _shooter.say(YfTrouble(why == 'full' ? Trouble.filmFull : Trouble.filmFailed, why), Trouble.filmFailed);
      }
      final deep = film.deep ? await _hands.directEnd() : 0.0;
      final whole =
          made.looked ?? made.plain ?? (deep > 0 ? FilmMade(seconds: deep, frames: 1, bytes: BigInt.zero) : null);
      if (whole == null || whole.frames == 0) {
        await film.folder.delete(recursive: true).then((_) {}, onError: (Object _) {});
        return null;
      }
      return await _keep(
        film.folder,
        film.at,
        film.recipe,
        {
          'seconds': _short3(whole.seconds),
          'fps': film.fps,
          'wide': film.size.wide,
          'high': film.size.high,
          'bytes': whole.bytes.toInt(),
          if (film.lapse > 1) 'lapse': film.lapse,
          if (made.lost > 0) 'lost': made.lost,
          // Slow in its middle, until somebody moves the handles.
          if (_way == FilmWay.slow && film.fps >= 48)
            'slow': {'from': whole.seconds * 0.15, 'to': whole.seconds * 0.85, 'times': film.fps / 30},
        },
        looked: film.looked,
        plain: film.plain,
      );
    } on Object catch (e) {
      _shooter.say(e, Trouble.filmFailed);
      return null;
    } finally {
      _film = null;
      if (ref.mounted) {
        state = state.copyWith(on: false, closing: false, paused: false, seconds: 0, code: () => null);
        ref.read(runProvider.notifier).end();
        if (!ref.read(modeProvider).films) ref.read(finderProvider.notifier).ask();
        _shooter.nextSeed();
        _again();
      }
    }
  }

  static double _short3(double v) => (v * 1000).round() / 1000;

  Future<Shot> _keep(
    Directory folder,
    DateTime at,
    Recipe recipe,
    Map<String, Object?> facts, {
    required String looked,
    required String plain,
  }) async {
    final has = File(p.join(folder.path, 'view.jpg')).existsSync();
    final shot = Shot(
      id: p.basename(folder.path),
      folder: folder.path,
      taken: at,
      original: plain.isEmpty ? looked : plain,
      camera: recipe.camera,
      albums: [?ref.read(albumProvider)?.name],
      ratio: (recipe.rest['shape'] as num).toDouble(),
      seen: has ? 1 : 0,
      rest: {...facts, if (plain.isNotEmpty && looked.isNotEmpty) 'looked': looked},
    );
    await ref.read(shotsProvider.notifier).add(shot);
    if (ref.mounted) ref.read(darkroomProvider.notifier).develop(shot.id);
    return shot;
  }

  /// The picture that stands for the film in the roll.
  Future<void> _look(int live, Directory folder) async {
    _seen = true;
    try {
      await _reel.picture(live, looked: p.join(folder.path, 'view.jpg'));
    } on Object catch (e) {
      Log.say('view', e);
    }
  }

  /// A photo while it films: what is on the stage, and the same without its look as its original.
  Future<Shot?> photo() async {
    final live = _s.live?.id;
    final c = ref.read(chosenProvider);
    if (live == null || c == null || !_staged) return null;
    final shots = ref.read(shotsProvider.notifier);
    final at = DateTime.now();
    final folder = shots.folder(at: at);
    try {
      final size = _film?.size ?? _size;
      var recipe = _shooter.recipeNow(at: at)!;
      recipe = recipe.copyWith(
        rest: {
          for (final e in recipe.rest.entries)
            // The picture of the engine is cut already.
            if (e.key != 'reel' && e.key != 'cut') e.key: e.value,
          'shape': size.wide / size.high,
        },
      );
      await shots.noteDown(folder, recipe);
      final feed = max(_s.capture.wide, _s.capture.high);
      await _reel.picture(
        live,
        looked: p.join(folder.path, 'view.jpg'),
        plain: p.join(folder.path, 'original.jpg'),
        longest: feed.clamp(size.long, 4320),
      );
      final shot = Shot(
        id: p.basename(folder.path),
        folder: folder.path,
        taken: at,
        original: 'original.jpg',
        camera: c.id,
        albums: [?ref.read(albumProvider)?.name],
        ratio: size.wide / size.high,
        seen: 1,
      );
      await shots.add(shot);
      if (ref.mounted) ref.read(darkroomProvider.notifier).develop(shot.id);
      return shot;
    } on Object catch (e) {
      _shooter.say(e, Trouble.photoFailed);
      await folder.delete(recursive: true).then((_) {}, onError: (Object _) {});
      return null;
    }
  }

  /// The seconds before now as a film.
  Future<Shot?> saveBefore({double after = 0}) async {
    final live = _s.live?.id;
    final c = ref.read(chosenProvider);
    if (state.closing || live == null || c == null || !_staged) return null;
    state = state.copyWith(closing: true);
    final at = DateTime.now();
    try {
      final o = await _order(c, at, lapse: 1, sound: state.hears);
      final view = _look(live, o.folder);
      final made = await _reel.save(live, o.order, before: max(5, _settings.pick(holdUp)).toDouble(), after: after);
      await view;
      final whole = made.looked ?? made.plain;
      if (whole == null || whole.frames == 0) {
        await o.folder.delete(recursive: true);
        return null;
      }
      return await _keep(
        o.folder,
        at.subtract(Duration(milliseconds: (made.moment * 1000).round())),
        o.recipe,
        {
          'seconds': _short3(whole.seconds),
          'fps': o.order.plan.fps,
          'wide': o.order.plan.wide,
          'high': o.order.plan.high,
          'bytes': whole.bytes.toInt(),
        },
        looked: _named(o.folder, o.order.looked),
        plain: _named(o.folder, o.order.plain),
      );
    } on Object catch (e) {
      _shooter.say(e, Trouble.filmFailed);
      return null;
    } finally {
      if (ref.mounted) state = state.copyWith(closing: false);
    }
  }

  // ---- while it goes on

  void _tick() {
    _watch?.cancel();
    _watch = Timer.periodic(const Duration(milliseconds: 100), (t) => _look5(t.tick));
  }

  void _look5(int tick) {
    final live = _s.live?.id;
    if (live == null || !ref.mounted) return;
    if (!state.on) {
      if (_way != FilmWay.before) return _watch?.cancel();
      final kept = _reel.kept(live);
      if (kept != state.kept) state = state.copyWith(kept: kept);
      return;
    }
    final now = _reel.now(live);
    if (now == null || state.closing) return;
    state = state.copyWith(seconds: now.seconds, lost: now.lost, bytes: now.bytes.toDouble());
    // The start of a reel is over by then, so the film is known by a real picture.
    if (!_seen && now.seconds > 1.2 && _film != null) unawaited(_look(live, _film!.folder));
    if (now.trouble != null) unawaited(end());
    if (tick % 50 == 1) unawaited(_left(now));
  }

  /// How long the disk lasts at the size that the film really has.
  Future<void> _left(ReelNow now) async {
    final film = _film;
    if (film == null || now.seconds < 1) return;
    final free = await _hands.room(film.folder.path);
    if (free == null || !ref.mounted || !state.on) return;
    state = state.copyWith(minutes: () => free / (now.bytes.toDouble() / now.seconds) / 60);
    // The end needs room too, and so does the system.
    if (free < 150e6) {
      _shooter.say(YfTrouble(Trouble.filmFull), Trouble.filmFull);
      await end();
    }
  }

  /// Zooms smoothly, in the seconds that the person chose.
  void glide(double to) {
    _glide?.cancel();
    final seconds = _settings.pick(glideSeconds).toDouble();
    final from = _s.zoom;
    if (seconds <= 0 || from <= 0 || to == from) return _shooter.zoom(to);
    final began = Stopwatch()..start();
    _glide = Timer.periodic(const Duration(milliseconds: 16), (t) {
      final x = (began.elapsedMilliseconds / 1000 / seconds).clamp(0.0, 1.0);
      // Slow at both ends, and as quick for the eye at 1 as at 5.
      final soft = x * x * (3 - 2 * x);
      _shooter.zoom(from * pow(to / from, soft));
      if (x == 1) t.cancel();
    });
  }

  void stopGlide() => _glide?.cancel();

  /// The page goes to the back or another mode comes: the film ends here and is kept.
  Future<void> leave() async {
    if (state.on) await end();
  }
}

/// Films runs while the camera page is there, also before the first film, for live photos and both sides.
final filmsProvider = NotifierProvider<Films, FilmNow>(Films.new);

/// Whether a film is on its way, for everything that must stay as it is until then.
final filmingProvider = Provider<bool>((ref) => ref.watch(filmsProvider.select((f) => f.on)));
