import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/many.dart' as rust;
import 'darkroom.dart';
import 'errors.dart';
import 'files/whole.dart';
import 'log.dart';
import 'looks.dart';
import 'recipe.dart';
import 'rust.dart';
import 'shooter.dart';
import 'shots.dart';

/// The part `layers` of a recipe as words, see `docs/engine.md`.
typedef Layers = Map<String, dynamic>;

extension LayersOf on Recipe {
  Layers get layers => (rest['layers'] as Layers?) ?? const {};
  String? get joins => rest['layers'] == null ? null : (layers['kind'] as String? ?? 'mix');
  List<Layers> get held => [...?(layers['pictures'] as List<Object?>?)?.cast<Layers>()];

  Recipe withLayers(Layers? l) => copyWith(
    rest: {
      for (final e in rest.entries)
        if (e.key != 'layers') e.key: e.value,
      'layers': ?l,
    },
  );
}

/// Shots that get several originals, one after the other. The first is a whole shot already, so an app that dies in the
/// middle loses nothing: what was taken until then is in the roll.
class ManyShots {
  ManyShots(this.ref);
  final Ref ref;

  Shots get _shots => ref.read(shotsProvider.notifier);
  Shooter get _shooter => ref.read(shooterProvider.notifier);

  /// The first original.
  Future<Shot?> begin(Layers layers, {Map<String, dynamic> more = const {}}) => _shooter.shoot(
    more: {
      ...more,
      'layers': {...layers, 'pictures': <Layers>[]},
    },
    grows: true,
  );

  /// Takes one more picture into the folder of a shot. The recipe does not know it yet.
  Future<Layers?> take(Shot shot, int number) async {
    final folder = Directory(p.join(shot.folder, 'next-$number'));
    final cut = ref.read(shooterProvider).capture.cut;
    final mirror = _shooter.recipeNow()?.rest['mirror'] == true;
    try {
      final taken = await _shooter.takeMore(folder.path);
      final name = '$number${p.extension(taken.path)}';
      await File(taken.path).rename(p.join(shot.folder, name));
      return {'file': name, if (cut > 1) 'cut': cut, if (mirror) 'mirror': true};
    } on Object catch (e) {
      _shooter.say(e, Trouble.photoFailed);
      return null;
    } finally {
      if (folder.existsSync()) await folder.delete(recursive: true).then((_) {}, onError: (Object _) {});
    }
  }

  /// Writes what the shot is made of now. When nothing more comes, the finished picture goes out.
  Future<Shot?> grow(Shot shot, Layers Function(Layers now) how, {required bool last}) async {
    final recipe = await shot.recipe();
    await writeWhole(shot.recipeFile, utf8.encode(recipe.withLayers(how(recipe.layers)).write()));
    final now = await _shots.change(
      shot.id,
      (s) => s.copyWith(saved: !last, rest: {...s.rest, 'cooked': (((s.rest['cooked'] as num?) ?? 0) + 1).toInt()}),
    );
    if (now != null && ref.mounted) ref.read(darkroomProvider.notifier).develop(now.id);
    return now;
  }

  Future<Shot?> add(Shot shot, List<Layers> pictures, {required bool last}) => grow(
    shot,
    (l) => {
      ...l,
      'pictures': [...?(l['pictures'] as List<Object?>?), ...pictures],
    },
    last: last,
  );

  /// Shows a shot under the live picture, as it will be with the next original.
  Future<void> under(Shot? shot) async {
    final live = ref.read(shooterProvider).live;
    if (live == null) return;
    try {
      if (shot == null) {
        await rust.liveUnder(id: live.id);
        return;
      }
      final r = await shot.recipe();
      // The live picture of a front camera is a mirror, whatever the photo is.
      final d = developOf(shot, r, longest: 1280, mirror: ref.read(shooterProvider).isFront);
      await rust.liveUnder(id: live.id, d: d);
    } on Object catch (e) {
      Log.say('under', e);
    }
  }

  /// The original of an old shot is the first one of a new shot. The old one stays as it is.
  Future<Shot> copyOf(Shot old, Recipe recipe) async {
    final at = DateTime.now();
    final folder = _shots.folder(at: at);
    await folder.create(recursive: true);
    final name = 'original${p.extension(old.original)}';
    await File(old.originalPath).copy(p.join(folder.path, name));
    await _shots.noteDown(folder, recipe);
    final shot = Shot(
      id: p.basename(folder.path),
      folder: folder.path,
      taken: at,
      original: name,
      camera: recipe.camera,
      ratio: ((recipe.rest['shape'] as num?) ?? old.ratio).toDouble(),
      saved: true,
    );
    await _shots.add(shot);
    if (ref.mounted) ref.read(darkroomProvider.notifier).develop(shot.id);
    return shot;
  }

  /// A shot out of files that a mode wrote into its folder by itself.
  Future<Shot?> keep(
    Directory folder,
    DateTime at,
    Recipe recipe, {
    String original = 'original.jpg',
    Map<String, Object?> rest = const {},
  }) async {
    final c = ref.read(chosenProvider);
    if (c == null) return null;
    await _shots.noteDown(folder, recipe);
    final shot = Shot(
      id: p.basename(folder.path),
      folder: folder.path,
      taken: at,
      original: original,
      camera: c.id,
      ratio: ref.read(shooterProvider).ratio,
      rest: rest,
    );
    await _shots.add(shot);
    if (ref.mounted) ref.read(darkroomProvider.notifier).develop(shot.id);
    return shot;
  }
}

/// A new shot out of pictures that are in the roll already, each a copy of its original. It stands beside them.
Future<Shot> shotOf(
  WidgetRef ref,
  List<Shot> from, {
  required Layers layers,
  required Recipe recipe,
  required double ratio,
}) async {
  final shots = ref.read(shotsProvider.notifier);
  final at = DateTime.now();
  final folder = shots.folder(at: at);
  await folder.create(recursive: true);
  final first = 'original${p.extension(from.first.original)}';
  final pictures = <Layers>[];
  for (final (i, s) in from.indexed) {
    final name = i == 0 ? first : '${i + 1}${p.extension(s.original)}';
    await File(s.originalPath).copy(p.join(folder.path, name));
    if (i == 0) continue;
    final r = await s.recipe();
    pictures.add({
      'file': name,
      if (r.rest['cut'] != null) 'cut': r.rest['cut'],
      if (r.rest['mirror'] == true) 'mirror': true,
    });
  }
  final made = recipe.withLayers({...layers, 'pictures': pictures});
  await shots.noteDown(folder, made);
  final shot = Shot(
    id: p.basename(folder.path),
    folder: folder.path,
    taken: at,
    original: first,
    camera: recipe.camera,
    ratio: ratio,
  );
  await shots.add(shot);
  await Rust.ready();
  ref.read(darkroomProvider.notifier).develop(shot.id);
  return shot;
}
