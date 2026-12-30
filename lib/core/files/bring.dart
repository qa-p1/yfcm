import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../bridge/api/desk.dart' as rust;
import '../cameras.dart';
import '../darkroom.dart';
import '../errors.dart';
import '../look/extras.dart';
import '../looks.dart';
import '../rust.dart';
import '../settings.dart';
import '../shots.dart';
import 'whole.dart';

/// The shape of a finished photo that was not taken here: the one of the paper or camera, else its own.
double? shapeFor(Camera c, Map<String, Object?> settings, {required double own}) {
  final wide = Extras.of(settings).shape(c) ?? c.shape;
  if (wide == null) return null;
  // Half of a frame stands upright in every camera.
  return wide < 1 || own >= 1 ? wide : 1 / wide;
}

/// Puts photos from elsewhere into the roll: the file is copied and never touched, and developed like a shot of our own.
class Bring {
  Bring(this._ref);
  final Ref _ref;

  /// With the camera in use, or with `as`. The settings of the camera page go along.
  Future<Shot> photo(String path, {Camera? as, Map<String, Object?>? settings}) async {
    await Rust.ready();
    final from = File(path);
    final rust.PhotoHead head;
    try {
      head = await rust.photoHead(path: path);
    } on Object catch (e) {
      throw YfTrouble(Trouble.openFailed, e);
    }
    final all = await _ref.read(camerasProvider.future);
    final c = as ?? _ref.read(chosenProvider) ?? all.first;
    final Map<String, Object?> set = settings ?? _ref.read<Map<String, Object?>>(settingsProvider);
    final taken = DateTime.tryParse(head.taken) ?? DateTime.now();
    final own = head.wide / head.high;
    final shape = shapeFor(c, set, own: own);
    var recipe = recipeFor(
      c,
      set,
      seed: rust.seedOf(photo: path),
      now: taken,
    );
    if (shape != null) recipe = recipe.copyWith(rest: {...recipe.rest, 'shape': shape});

    final shots = _ref.read(shotsProvider.notifier);
    final folder = shots.folder(at: taken.add(Duration(milliseconds: Random().nextInt(1000))));
    try {
      await shots.noteDown(folder, recipe);
      final name = 'original${p.extension(path).toLowerCase()}';
      await copyWhole(from, File(p.join(folder.path, name)));
      final shot = Shot(
        id: p.basename(folder.path),
        folder: folder.path,
        taken: taken,
        original: name,
        camera: c.id,
        ratio: shape ?? own,
        rest: {'from': p.basename(path)},
      );
      await shots.add(shot);
      _ref.read(darkroomProvider.notifier).develop(shot.id);
      return shot;
    } on Object catch (e) {
      await folder.delete(recursive: true).then((_) {}, onError: (Object _) {});
      if (e is YfTrouble) rethrow;
      throw YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.saveFailed, e);
    }
  }
}

final bringProvider = Provider(Bring.new);
