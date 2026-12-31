import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../albums.dart';
import '../capture/capture.dart';
import '../capture/hands.dart';
import '../bridge/api/live.dart' show LiveShape;
import '../darkroom.dart';
import '../errors.dart';
import '../files/whole.dart';
import '../live.dart';
import '../log.dart';
import '../looks.dart';
import '../recipe.dart';
import '../settings.dart';
import '../shooter.dart';
import '../shots.dart';
import 'choices.dart';
import 'reel.dart';

/// The other camera beside the one in use.
@immutable
class BothNow {
  const BothNow({this.second, this.shows = false, this.corner = 0});
  final LivePicture? second;

  /// Its pictures come.
  final bool shows;

  /// Where the small picture lies: upper left, upper right, lower right, lower left.
  final int corner;

  BothNow copyWith({LivePicture? Function()? second, bool? shows, int? corner}) => BothNow(
    second: second == null ? this.second : second(),
    shows: shows ?? this.shows,
    corner: corner ?? this.corner,
  );
}

/// Runs the camera of the other side too, and lays its picture on the first one: small in a corner, or as a half. Two
/// separate files are made when somebody wants to join them later.
class Both extends Notifier<BothNow> {
  FilmHands get _hands => ref.read(handsProvider);
  Reel get _reel => ref.read(reelProvider);
  Map<String, Object?> get _settings => ref.read(settingsProvider);
  Future<void> _turn = Future.value();
  LivePicture? _mine;

  @override
  BothNow build() {
    ref
      ..onDispose(() => unawaited(_mine?.close()))
      ..listen(shooterProvider.select((s) => (s.capture.runs, s.side, s.live?.id)), (_, _) => _again())
      ..listen(settingsProvider.select((s) => s.pick(bothWay)), (_, _) => _again());
    Future.microtask(_again);
    return const BothNow();
  }

  /// `off` where this device cannot run two cameras at once.
  String get way => ref.read(shooterProvider).canBoth ? _settings.pick(bothWay) : 'off';

  void _again() => _turn = _turn.then((_) => _follow()).onError((e, _) => Log.say('both sides', e));

  Future<void> _follow() async {
    if (!ref.mounted) return;
    final s = ref.read(shooterProvider);
    final want = way != 'off' && s.capture.runs && s.live != null;
    if (want == (state.second != null)) return;
    if (!want) {
      final old = state.second!;
      if (s.live != null) await _reel.inset(s.live!.id, old.id, null);
      _mine = null;
      state = state.copyWith(second: () => null, shows: false);
      await _hands.both(null);
      return old.close();
    }
    final recipe = ref.read(shooterProvider.notifier).recipeNow();
    if (recipe == null) return;
    final second = await ref.read(openLiveProvider)(_shape(s), recipe);
    if (!ref.mounted) return second.close();
    try {
      await _hands.both(second.id);
    } on Object {
      await second.close();
      rethrow;
    }
    _mine = second;
    state = state.copyWith(second: () => second);
  }

  LiveShape _shape(Shooting s) => LiveShape(
    wide: s.ratio < 1 ? 720 : 960,
    high: ((s.ratio < 1 ? 720 : 960) / s.ratio / 2).round() * 2,
    // The feed of the other side lies the same way in the device.
    quarters: s.capture.quarters,
    mirror: s.side != Side.front && s.side != Side.outside,
    zoom: 1,
    seed: 7,
    fps: 0,
    film: true,
  );

  /// The place of the second picture: left, top, wide, high.
  static List<double> placeOf(String way, int corner, double ratio) {
    if (way == 'half') return ratio < 1 ? const [0, 0.5, 1, 0.5] : const [0.5, 0, 0.5, 1];
    const wide = 0.32, rim = 0.035;
    // As high as it is wide to the eye, and a little higher, like a portrait.
    final high = wide * 1.25 * ratio, rimHigh = rim * ratio;
    final right = corner == 1 || corner == 2, low = corner > 1;
    return [right ? 1 - wide - rim : rim, low ? 1 - high - rimHigh : rimHigh, wide, high];
  }

  /// Follows the stage of the first camera. Called when that is set.
  Future<void> follow(FilmStage stage, Recipe? recipe) async {
    final live = ref.read(shooterProvider).live, second = state.second;
    if (live == null || second == null) return;
    final way = this.way;
    // The second one has no words and no date of its own on the first.
    final own = way == 'files' ? stage : _partOf(stage, way);
    await _reel.stage(
      second.id,
      own,
      way == 'files'
          ? recipe
          : recipe?.copyWith(
              rest: {
                for (final e in recipe.rest.entries)
                  if (e.key != 'stamp' && e.key != 'frame') e.key: e.value,
              },
            ),
    );
    if (way == 'files' || way == 'off') return _reel.inset(live.id, second.id, null);
    final place = placeOf(way, state.corner, stage.wide / stage.high);
    // Its first picture may still be on the way.
    for (var i = 0; i < 40 && ref.mounted && state.second == second; i++) {
      try {
        await _reel.inset(live.id, second.id, place, half: way == 'half');
        state = state.copyWith(shows: true);
        return;
      } on Object {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
    }
  }

  static FilmStage _partOf(FilmStage s, String way) {
    final place = placeOf(way, 0, s.wide / s.high);
    int even(double v) => (v / 2).round() * 2;
    return FilmStage(wide: even(s.wide * place[2]), high: even(s.high * place[3]), turned: s.turned, front: !s.front);
  }

  /// The small picture goes to the next corner.
  void turn() => state = state.copyWith(corner: (state.corner + 1) % 4);

  /// One photo of both sides: a page of two photos, each with its look, so that it can be opened and laid anew.
  Future<Shot?> photo() async {
    final s = ref.read(shooterProvider), second = state.second;
    final shooter = ref.read(shooterProvider.notifier), shots = ref.read(shotsProvider.notifier);
    final at = DateTime.now();
    final recipe = shooter.recipeNow(at: at);
    if (recipe == null || second == null || !s.capture.runs) return null;
    final folder = shots.folder(at: at);
    try {
      // A busy device may miss the first frame. The second one is nearly the same moment.
      Future<void> still() => second.still(p.join(folder.path, '2.jpg'), longest: 2400);
      final beside = still().onError((_, _) => still());
      final (taken, _) = await (shooter.takeMore(p.join(folder.path, 'next')), beside).wait;
      final name = '1${p.extension(taken.path)}';
      await File(taken.path).rename(p.join(folder.path, name));
      await Directory(p.join(folder.path, 'next')).delete(recursive: true);
      final way = this.way;
      if (way == 'files') {
        final other = shots.folder(at: at.add(const Duration(milliseconds: 1)));
        await File(p.join(folder.path, '2.jpg')).rename(p.join(other.path, 'original.jpg'));
        await File(p.join(folder.path, name)).rename(p.join(folder.path, 'original${p.extension(name)}'));
        await _keep(other, at, _of(recipe, second: true), 'original.jpg', s.ratio);
        return await _keep(folder, at, _of(recipe, second: false), 'original${p.extension(name)}', s.ratio);
      }
      final page = _page(recipe, name, way, s.ratio);
      await shots.noteDown(folder, recipe);
      await writeWhole(File(p.join(folder.path, 'page.json')), utf8.encode(jsonEncode(page)));
      return await _keep(folder, at, null, 'page.jpg', s.ratio, rest: {'page': 'both'});
    } on Object catch (e) {
      shooter.say(e, Trouble.photoFailed);
      await folder.delete(recursive: true).then((_) {}, onError: (Object _) {});
      return null;
    }
  }

  /// Without paper around it, and with the front as a mirror when the person sees it so.
  Recipe _of(Recipe r, {required bool second}) {
    final front = (ref.read(shooterProvider).side == Side.front) != second;
    return r.copyWith(
      rest: {
        for (final e in r.rest.entries)
          if (e.key != 'frame' && e.key != 'stamp' && e.key != 'mirror' && !(second && e.key == 'cut')) e.key: e.value,
        if (front && _settings.pick(mirrorSetting)) 'mirror': true,
      },
    );
  }

  Map<String, Object?> _page(Recipe recipe, String first, String way, double ratio) {
    final place = placeOf(way, state.corner, ratio);
    final half = way == 'half';
    Map<String, Object?> cell(String file, List<double> at, {required bool second}) => {
      'at': at,
      'files': [file],
      'recipe': jsonDecode(_of(recipe, second: second).write()),
      if (second && !half) 'round': 0.06,
      if (second && !half) 'shadow': 0.35,
    };
    return {
      'version': 1,
      'ratio': ratio,
      'seed': recipe.seed,
      'ground': {'colour': '#000000', 'paper': 0},
      'cells': [
        cell(
          first,
          !half ? const [0, 0, 1, 1] : (ratio < 1 ? const [0, 0, 1, 0.5] : const [0, 0, 0.5, 1]),
          second: false,
        ),
        cell('2.jpg', place, second: true),
      ],
      'made': {'kind': 'collage', 'wide': ratio < 1 ? 2160 : 2880, 'free': true},
    };
  }

  Future<Shot> _keep(
    Directory folder,
    DateTime at,
    Recipe? recipe,
    String original,
    double ratio, {
    Map<String, Object?> rest = const {},
  }) async {
    final shots = ref.read(shotsProvider.notifier);
    if (recipe != null) await shots.noteDown(folder, recipe);
    final shot = Shot(
      id: p.basename(folder.path),
      folder: folder.path,
      taken: at,
      original: original,
      camera: recipe?.camera ?? ref.read(chosenProvider)?.id ?? 'clear',
      albums: [?ref.read(albumProvider)?.name],
      ratio: ratio,
      rest: rest,
    );
    await shots.add(shot);
    if (ref.mounted) ref.read(darkroomProvider.notifier).develop(shot.id);
    return shot;
  }
}

final bothProvider = NotifierProvider<Both, BothNow>(Both.new);
