import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/awake.dart';
import '../../core/bridge/api/near.dart' as rust;
import '../../core/errors.dart';
import '../../core/log.dart';
import '../../core/looks.dart';
import '../../core/closet.dart';
import '../../core/near/near.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/shots.dart';
import 'line.dart';
import 'said.dart';

/// The word by which remotes and cameras find each other.
const remotePurpose = 'remote';

/// This device as the camera of a remote.
@immutable
class HostState {
  const HostState({this.code, this.guest, this.trouble});

  /// What to show while it waits. Null when it does not.
  final NearCode? code;

  /// The device that is connected.
  final String? guest;
  final Trouble? trouble;
  bool get on => code != null || guest != null;
}

/// Takes a small picture of the live picture. Tests put their own here.
final glimpseProvider = Provider<Future<Uint8List> Function(int live, int longest)>(
  (ref) =>
      (live, longest) => rust.liveGlimpse(id: live, longest: longest, quality: 72),
);

/// Shows the live picture to a remote and does what it says.
class RemoteHost extends Notifier<HostState> {
  NearHost? _host;
  RemoteLine? _line;

  @override
  HostState build() {
    ref.onDispose(() => unawaited(_end()));
    return const HostState();
  }

  /// Waits for a remote with the code. The page of the camera can be used meanwhile, and goes on afterwards.
  Future<void> open() async {
    if (_host != null) return;
    try {
      final host = _host = await NearHost.open(purpose: remotePurpose, name: ownName());
      if (!ref.mounted) return await host.close();
      state = HostState(code: host.code.value);
      host.code.addListener(() {
        if (ref.mounted && identical(_host, host) && state.guest == null) state = HostState(code: host.code.value);
      });
      host.guests.listen((c) => unawaited(serve(NearLine(c))));
    } on Object catch (e) {
      Log.say('remote', e);
      _host = null;
      if (ref.mounted) state = HostState(trouble: e is YfTrouble ? e.trouble : Trouble.nearFailed);
    }
  }

  Future<void> close() async {
    await _end();
    if (ref.mounted) state = const HostState();
  }

  Future<void> _end() async {
    final (host, line) = (_host, _line);
    _host = _line = null;
    await line?.close();
    await host?.close();
  }

  /// One remote at a time. A new one, or the same one that comes again, takes the place of the old one.
  Future<void> serve(RemoteLine line) async {
    final before = _line;
    _line = line;
    unawaited(before?.close());
    state = HostState(guest: line.name);
    unawaited(keepAwake(on: true));
    final work = _Serving(ref, line);
    try {
      await work.run();
    } on Object catch (e) {
      if (line.open) Log.say('remote', e);
    } finally {
      work.end();
      await line.close();
      if (identical(_line, line)) {
        _line = null;
        unawaited(keepAwake(on: false));
        // It waits for the remote to come back, until the person ends it.
        if (ref.mounted) state = HostState(code: _host?.code.value);
      }
    }
  }
}

final remoteHostProvider = NotifierProvider<RemoteHost, HostState>(RemoteHost.new);

/// Everything for one remote, as long as its line holds.
class _Serving {
  _Serving(this._ref, this._line);
  final Ref _ref;
  final RemoteLine _line;
  final _subs = <ProviderSubscription<Object?>>[];
  final _began = DateTime.now();
  Timer? _soon;
  int _sent = 0;
  int _seen = 0;
  Completer<void>? _room;
  final _shown = <String>{};

  Future<void> run() async {
    _subs
      ..add(_ref.listen(shooterProvider, (_, _) => _tell()))
      ..add(_ref.listen(chosenProvider, (_, _) => _tell()))
      ..add(_ref.listen(settingsProvider, (_, _) => _tell()))
      ..add(_ref.listen<List<Shot>>(shotsProvider, (_, now) => unawaited(_shots(now))));
    await _line.send({'kind': 'said', ..._said(all: true).write()});
    unawaited(_pictures().onError((e, _) => Log.say('remote', e)));
    await for (final m in _line.messages) {
      if (m.kind == 'do') _do(m.head);
    }
  }

  void end() {
    for (final s in _subs) {
      s.close();
    }
    _soon?.cancel();
    _room?.complete();
    _room = null;
  }

  // ---- pictures

  /// One after the other, and never more than two on the way, so that a slow network shows fewer pictures and not old ones.
  Future<void> _pictures() async {
    while (_line.open) {
      final began = Stopwatch()..start();
      final s = _ref.read(shooterProvider);
      final live = s.live;
      if (live == null || !s.capture.runs) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        continue;
      }
      if (_sent - _seen >= 2) {
        await (_room = Completer<void>()).future.timeout(
          const Duration(seconds: 2),
          onTimeout: () {
            _seen = _sent;
          },
        );
        _room = null;
        if (!_line.open) return;
      }
      try {
        final bytes = await _ref.read(glimpseProvider)(live.id, _line.longest);
        await _line.send({'kind': 'picture', 'n': ++_sent}, bytes: bytes);
      } on YfTrouble {
        return;
      } on Object catch (e) {
        Log.say('glimpse', e);
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      // 20 in a second are smooth enough to aim, and leave the phone cool.
      final left = const Duration(milliseconds: 50) - began.elapsed;
      if (left > Duration.zero) await Future<void>.delayed(left);
    }
  }

  // ---- what it is like here

  RemoteSaid _said({bool all = false}) {
    final s = _ref.read(shooterProvider), c = _ref.read(chosenProvider), settings = _ref.read(settingsProvider);
    final hearts = _ref.read(heartsProvider);
    return RemoteSaid(
      runs: s.capture.runs,
      camera: c?.id ?? '',
      cameraName: c?.name ?? '',
      zoom: s.zoom,
      least: s.least,
      most: s.most,
      timer: settings.pick(timerSetting).toInt(),
      countdown: s.countdown,
      flash: s.hasFlash ? settings.pick(flashSetting) : null,
      canTurn: s.canTurn,
      presses: s.presses,
      taking: s.taking,
      ratio: s.ratio,
      trouble: s.trouble == null ? null : '${s.trouble!.what} ${s.trouble!.out}',
      cameras: !all
          ? const []
          : [
              for (final h in hearts) (id: h.id, name: h.name),
              for (final o in _ref.read(shownCamerasProvider))
                if (!hearts.contains(o)) (id: o.id, name: o.name),
            ],
    );
  }

  /// Several changes at once are one message.
  void _tell() => _soon ??= Timer(const Duration(milliseconds: 30), () {
    _soon = null;
    if (_line.open) {
      unawaited(_line.send({'kind': 'said', ..._said().write()..remove('cameras')}).onError((_, _) {}));
    }
  });

  /// A photo that was taken since is shown there as soon as it is developed.
  Future<void> _shots(List<Shot> all) async {
    for (final s in all.take(4)) {
      if (s.seen == 0 || s.taken.isBefore(_began) || s.gone != null || !_shown.add(s.id)) continue;
      final f = File(s.viewPath);
      try {
        final bytes = await f.readAsBytes();
        if (bytes.length < NearChannel.most - 4096) {
          await _line.send({'kind': 'shot', 'id': s.id, 'ratio': s.ratio}, bytes: bytes);
        }
      } on Object catch (e) {
        Log.say('shot', e);
      }
    }
  }

  // ---- what the remote says. Only these words, and only with values that a finger could have set here as well.

  void _do(Map<String, Object?> m) {
    final shooter = _ref.read(shooterProvider.notifier), v = m['v'];
    switch (m['do']) {
      case 'seen':
        if (v is int && v > _seen) _seen = v;
        if (_room case final r? when !r.isCompleted) r.complete();
      case 'press':
        shooter.press();
      case 'turn':
        unawaited(shooter.turnAround());
      case 'zoom':
        if (v is num && v.isFinite) shooter.zoom(v.toDouble());
      case 'step':
        if (v is int) _ref.read(chosenProvider.notifier).step(v.sign);
      case 'camera':
        final c = _ref.read(cameraByIdProvider)[v];
        if (c != null) _ref.read(chosenProvider.notifier).use(c);
      case 'timer':
        if (const {0, 2, 3, 5, 10}.contains(v)) _ref.read(settingsProvider.notifier).set(timerSetting, v! as num);
      case 'flash':
        if (const {'off', 'auto', 'on', 'always'}.contains(v)) {
          _ref.read(settingsProvider.notifier).set(flashSetting, v! as String);
        }
      case 'focus':
        if (v case [final num x, final num y]) {
          shooter.focus((x.toDouble().clamp(0, 1), y.toDouble().clamp(0, 1)));
        }
      case 'free':
        shooter.letGo();
    }
  }
}
