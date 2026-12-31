import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bridge/api/many.dart' as rust;
import '../../core/bridge/api/photo.dart' show Small;
import '../../core/capture/capture.dart';
import '../../core/errors.dart';
import '../../core/many.dart';
import '../../core/modes.dart';
import '../../core/recipe.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/shots.dart';

const wideUp = Setting('wideUp', false);
const wiggleViews = Setting<num>('wiggleViews', 4);

/// `line` runs over the picture, `slit` stands still in the middle.
const slitKind = Setting('slitKind', 'line');
const slitDown = Setting('slitDown', false);
const slitSeconds = Setting<num>('slitSeconds', 8);

/// What the feed tells while the camera is pulled, or while a slit is open.
@immutable
class Sweeping {
  const Sweeping({this.kind = '', this.now, this.picture});

  /// Empty when nothing is on its way.
  final String kind;
  final rust.Watched? now;

  /// What there is so far, with the look on it.
  final ui.Image? picture;
}

/// Pictures that come out of the feed and not out of the shutter: long ones, views from side to side, and slits.
class Sweeper extends Notifier<Sweeping> {
  Timer? _look;
  Directory? _folder;
  DateTime _at = DateTime.now();
  Recipe? _recipe;
  bool _asks = false;
  int _turn = -1;

  @override
  Sweeping build() {
    ref.onDispose(() => _look?.cancel());
    return const Sweeping();
  }

  int? get _live => ref.read(shooterProvider).live?.id;

  Future<void> press(String kind, {int count = 0, double seconds = 0}) async {
    if (_folder != null) return _end();
    final live = _live;
    final shooter = ref.read(shooterProvider.notifier);
    _at = DateTime.now();
    final recipe = shooter.recipeNow(at: _at);
    if (live == null || recipe == null) return;
    final folder = _folder = ref.read(shotsProvider.notifier).folder(at: _at);
    _recipe = recipe;
    _turn = -1;
    // Light and focus stay as they are at the start, so that the pieces fit.
    shooter.blink();
    try {
      await rust.watchStart(
        live: live,
        what: rust.Watching(kind: kind, count: count, seconds: seconds),
        folder: folder.path,
      );
    } on Object catch (e) {
      _folder = null;
      shooter.say(e, Trouble.photoFailed);
      return;
    }
    ref.read(runProvider.notifier).put(const ModeRun(busy: true));
    state = Sweeping(kind: kind);
    _look = Timer.periodic(const Duration(milliseconds: 70), (_) => unawaited(_ask()));
  }

  Future<void> _ask() async {
    final live = _live;
    if (_asks || live == null || _folder == null) return;
    _asks = true;
    try {
      final now = await rust.watchNow(live: live);
      if (now == null || _folder == null || !ref.mounted) return;
      var picture = state.picture;
      if (now.turn != _turn && state.kind != 'views') {
        _turn = now.turn;
        final small = await rust.watchPicture(live: live, longest: 1100);
        if (small != null) picture = await pictureOf(small);
        if (!ref.mounted || _folder == null) return;
      }
      state = Sweeping(kind: state.kind, now: now, picture: picture);
      ref.read(runProvider.notifier).put(ModeRun(busy: true, done: now.done, have: now.kept));
      if (now.over) await _end();
    } finally {
      _asks = false;
    }
  }

  /// The end, by a press or by itself. What there is becomes a shot.
  Future<void> _end() async {
    final folder = _folder, live = _live, recipe = _recipe;
    if (folder == null || live == null || recipe == null) return;
    _look?.cancel();
    _folder = null;
    final kind = state.kind;
    try {
      final frames = await rust.watchEnd(live: live);
      if (frames.isEmpty) {
        if (folder.existsSync()) await folder.delete(recursive: true);
        return;
      }
      await _keep(kind, folder, recipe, frames);
    } on Object catch (e) {
      ref.read(shooterProvider.notifier).say(e, Trouble.photoFailed);
    } finally {
      if (ref.mounted) {
        state = const Sweeping();
        ref.read(runProvider.notifier).end();
      }
    }
  }

  Future<void> _keep(String kind, Directory folder, Recipe recipe, List<rust.WatchedFrame> frames) {
    final s = ref.read(shooterProvider);
    final mirror = recipe.rest['mirror'] == true;
    // The files are cut already, and what is not a photo from the screen has a shape of its own.
    Recipe plain({required bool shape}) => recipe.copyWith(
      rest: {
        for (final e in recipe.rest.entries)
          if (e.key != 'cut' && (shape || e.key != 'shape')) e.key: e.value,
      },
    );
    final many = ManyShots(ref);
    final others = [
      for (final f in frames.skip(1)) <String, dynamic>{'file': f.file, if (mirror) 'mirror': true},
    ];
    if (kind == 'views') {
      final at = s.at;
      return many.keep(
        folder,
        _at,
        plain(shape: true).withLayers({
          'kind': 'wiggle',
          'pictures': others,
          if (at != null) 'at': [at.$1, at.$2],
          'pace': 8,
        }),
        original: frames.first.file,
        rest: {if (others.isNotEmpty) 'moves': true},
      );
    }
    if (kind == 'wide' || kind == 'up') {
      for (final (i, f) in frames.skip(1).indexed) {
        others[i]
          ..remove('mirror')
          ..['x'] = _short(f.along - frames.first.along)
          ..['y'] = _short(f.across - frames.first.across);
      }
      final lens = _lens(s);
      return many.keep(
        folder,
        _at,
        plain(shape: false).withLayers({
          'kind': 'wide',
          'pictures': others,
          if (kind == 'up') 'upright': true,
          // 36 by 24 mm have a diagonal of 43.27, and so has a picture of 4 by 3 that is 34.6 long.
          if (lens != null) 'focal': _short(lens.focal35 / lens.factor * s.zoom / 34.6),
        }),
        original: frames.first.file,
      );
    }
    return many.keep(folder, _at, plain(shape: false));
  }

  static double _short(double v) => (v * 10000).round() / 10000;

  static Lens? _lens(Shooting s) => s.here.where((l) => l.factor == 1).firstOrNull ?? s.here.firstOrNull;

  /// Not this one.
  void drop() {
    final folder = _folder, live = _live;
    if (folder == null) return;
    _look?.cancel();
    _folder = null;
    if (live != null) rust.watchDrop(live: live);
    state = const Sweeping();
    ref.read(runProvider.notifier).end();
    unawaited(folder.delete(recursive: true).then((_) {}, onError: (Object _) {}));
  }
}

final sweepProvider = NotifierProvider<Sweeper, Sweeping>(Sweeper.new);

/// Pixels of the engine as a picture of Flutter.
Future<ui.Image> pictureOf(Small s) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(s.rgba, s.wide, s.high, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

Future<void> pressWide(Ref ref) =>
    ref.read(sweepProvider.notifier).press(ref.read(settingsProvider).pick(wideUp) ? 'up' : 'wide');

Future<void> pressWiggle(Ref ref) =>
    ref.read(sweepProvider.notifier).press('views', count: ref.read(settingsProvider).pick(wiggleViews).toInt());

Future<void> pressSlit(Ref ref) {
  final s = ref.read(settingsProvider);
  return ref
      .read(sweepProvider.notifier)
      .press('${s.pick(slitKind)}${s.pick(slitDown) ? ' down' : ''}', seconds: s.pick(slitSeconds).toDouble());
}

/// A pull that was not finished is no picture.
void leaveSweeping(Ref ref) => ref.read(sweepProvider.notifier).drop();
