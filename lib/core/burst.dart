import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'albums.dart';
import 'bridge/api/burst.dart' as rust;
import 'capture/hands.dart';
import 'darkroom.dart';
import 'errors.dart';
import 'log.dart';
import 'rust.dart';
import 'shooter.dart';
import 'shots.dart';

/// How good each photo of a burst is, from 0 to 1: how sharp it is, and whether eyes are open where the system can tell.
typedef Judge = Future<List<double>> Function(List<String> paths);

final judgeProvider = Provider<Judge>(
  (ref) => (paths) async {
    await Rust.ready();
    final sharp = await rust.sharpness(paths: paths);
    final eyes = await ref.read(handsProvider).eyes(paths);
    final most = sharp.fold(0.0, max);
    return [
      for (final (i, s) in sharp.indexed)
        // Closed eyes count more than a little blur.
        (most <= 0 ? 0.0 : s / most) * (eyes == null || eyes[i] < 0 ? 1 : 0.35 + 0.65 * eyes[i]),
    ];
  },
);

extension BurstShot on Shot {
  /// The photos of a burst, by their names in the folder.
  List<String> get burst => [...?(rest['burst'] as List<Object?>?)?.cast<String>()];

  /// Those that are suggested, the best one first.
  List<String> get best => [...?(rest['best'] as List<Object?>?)?.cast<String>()];
}

/// Takes one photo after the other as long as somebody holds the shutter. All of them become one shot, whose picture is
/// the best one.
class Burst extends Notifier<int?> {
  /// How many there are, or null when there is no burst.
  @override
  int? build() => null;

  bool _on = false;
  Future<void>? _all;

  /// More than this nobody looks through.
  static const most = 100;

  Future<void> begin({int limit = most}) => _all ??= _take(limit).whenComplete(() => _all = null);

  /// No more photos. Done when the shot is in the roll.
  Future<void> end() async {
    _on = false;
    await _all;
  }

  Future<void> _take(int limit) async {
    final shooter = ref.read(shooterProvider.notifier), shots = ref.read(shotsProvider.notifier);
    final at = DateTime.now();
    final recipe = shooter.recipeNow(at: at);
    if (recipe == null || !ref.read(shooterProvider).capture.runs) return;
    _on = true;
    state = 0;
    shooter.quick(on: true);
    final folder = shots.folder(at: at);
    final names = <String>[];
    try {
      await shots.noteDown(folder, recipe);
      while (_on && ref.mounted && names.length < limit) {
        final n = '${names.length + 1}'.padLeft(3, '0');
        // The camera calls each photo the same, so each gets a folder until it has its name.
        final own = p.join(folder.path, 'burst', n);
        final taken = await shooter.takeMore(own);
        final name = p.join('burst', '$n${p.extension(taken.path)}');
        await File(taken.path).rename(p.join(folder.path, name));
        await Directory(own).delete(recursive: true);
        names.add(name);
        if (ref.mounted) state = names.length;
      }
    } on Object catch (e) {
      shooter.say(e, Trouble.photoFailed);
    } finally {
      if (ref.mounted) shooter.quick(on: false);
    }
    if (!ref.mounted) return;
    if (names.isEmpty) {
      state = null;
      await folder.delete(recursive: true).then((_) {}, onError: (Object _) {});
      return;
    }
    final ratio = (recipe.rest['shape'] as num?)?.toDouble() ?? 0.75;
    var shot = Shot(
      id: p.basename(folder.path),
      folder: folder.path,
      taken: at,
      original: names.first,
      camera: recipe.camera,
      albums: [?ref.read(albumProvider)?.name],
      ratio: ratio,
      rest: names.length == 1 ? const {} : {'burst': names},
    );
    await shots.add(shot);
    if (names.length > 1) {
      final best = await suggest(shot);
      shot =
          await shots.change(shot.id, (s) => s.copyWith(original: best.first, rest: {...s.rest, 'best': best})) ?? shot;
    }
    if (!ref.mounted) return;
    state = null;
    ref.read(darkroomProvider.notifier).develop(shot.id);
  }

  /// The best ones, the very best first: about one in ten, and none that is a neighbour of a better one.
  Future<List<String>> suggest(Shot shot) async {
    final names = shot.burst;
    try {
      final how = await ref.read(judgeProvider)([for (final n in names) p.join(shot.folder, n)]);
      return pickBest(names, how);
    } on Object catch (e) {
      Log.say('judge', e);
      return [names.first];
    }
  }

  /// Makes shots of their own of the photos that somebody chose. The burst goes into the bin when `rest` is not wanted.
  Future<List<Shot>> keep(Shot shot, Iterable<String> names, {required bool rest}) async {
    final shots = ref.read(shotsProvider.notifier);
    final recipe = await shot.recipe();
    final made = <Shot>[];
    for (final (i, n) in names.indexed) {
      final folder = shots.folder(at: shot.taken.add(Duration(milliseconds: i)));
      final name = 'original${p.extension(n)}';
      await shots.noteDown(folder, recipe);
      await File(p.join(shot.folder, n)).copy(p.join(folder.path, name));
      final one = Shot(
        id: p.basename(folder.path),
        folder: folder.path,
        taken: shot.taken.add(Duration(milliseconds: i)),
        original: name,
        camera: shot.camera,
        albums: shot.albums,
        ratio: shot.ratio,
      );
      await shots.add(one);
      made.add(one);
      ref.read(darkroomProvider.notifier).develop(one.id);
    }
    if (!rest && made.isNotEmpty) await shots.change(shot.id, (s) => s.copyWith(gone: DateTime.now));
    return made;
  }
}

final burstProvider = NotifierProvider<Burst, int?>(Burst.new);

/// Which names are suggested, by how good each one is.
@visibleForTesting
List<String> pickBest(List<String> names, List<double> how) {
  final order = [for (var i = 0; i < names.length; i++) i]..sort((a, b) => how[b].compareTo(how[a]));
  final want = (names.length / 10).ceil().clamp(1, 5);
  final near = max(1, names.length ~/ 12);
  final out = <int>[];
  for (final i in order) {
    if (out.length == want) break;
    if (out.isEmpty || how[i] > how[order.first] * 0.8 && out.every((o) => (o - i).abs() > near)) out.add(i);
  }
  return [for (final i in out) names[i]];
}
