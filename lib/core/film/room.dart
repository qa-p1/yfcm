import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../albums.dart';
import '../bridge/api/cutting.dart' as rust;
import '../errors.dart';
import '../files/places.dart';
import '../files/whole.dart';
import '../log.dart';
import '../recipe.dart';
import '../rust.dart';
import '../shots.dart';
import 'cut.dart';
import 'jobs.dart';
import 'writer.dart';

/// Kinds of films that yfcm can bring in, by their endings. Whether this device knows what is inside is seen when one is
/// opened.
const filmEndings = ['mov', 'mp4', 'm4v', 'mkv', 'webm', '3gp', 'avi'];

bool isFilmFile(String path) => filmEndings.contains(p.extension(path).toLowerCase().replaceFirst('.', ''));

/// How a film becomes a file.
rust.CutPack cutPack({
  String kind = FilmKind.usual,
  int longest = 0,
  double pace = 0,
  double mbit = 0,
  DateTime? taken,
  String camera = '',
  String? liveId,
  double liveStill = 0,
}) => rust.CutPack(
  kind: kind,
  longest: longest,
  pace: pace,
  mbit: mbit,
  taken: filmTime(taken ?? DateTime.now()),
  camera: camera,
  place: null as Float64List?,
  liveId: liveId,
  liveStill: liveStill,
);

/// The darkroom for films: the picture that stands for one in the roll, the finished film, and films from elsewhere.
class FilmRoom {
  FilmRoom(this._ref);
  final Ref _ref;

  /// Makes the picture for the roll out of the cut film, at the moment that the person chose, or a second after its begin.
  Future<void> view(String id) async {
    if (!_ref.mounted) return;
    final shots = _ref.read(shotsProvider.notifier);
    final shot = shots.now(id);
    if (shot == null || !shot.isFilm) return;
    await Rust.ready();
    final cut = await cutOf(shot), base = filmBase(await shot.recipe());
    final long = rust.cutLine(doc: cut.write()).long;
    final at = cut.cover ?? min(1, long / 3);
    final part = '${shot.viewPath}.part';
    final (wide, high) = await rust.cutView(
      folder: shot.folder,
      doc: cut.write(),
      recipe: base.write(),
      t: at.clamp(0, long).toDouble(),
      longest: 1600,
      to: part,
      quality: 88,
      taken: '',
    );
    await rust.filmRest();
    await File(part).rename(shot.viewPath);
    if (!_ref.mounted) return;
    await shots.change(
      id,
      (s) =>
          s.copyWith(seen: s.seen + 1, ratio: wide / high, rest: {...s.rest, 'seconds': (long * 1000).round() / 1000}),
    );
  }

  /// The film as it is seen: the file that was filmed with its look, or one that is made now.
  Future<File> finished(Shot shot) async {
    final recipe = await shot.recipe();
    if (!shot.isCut) {
      if (_looked(shot) case final own?) return own;
      final cut = await cutOf(shot);
      final plain = CutShot.isBaked(recipe) || (recipe.camera == 'none' && recipe.rest['edit'] == null);
      if (plain && cut.isAll) return File(shot.originalPath);
    }
    final to = File(
      p.join(
        _ref.read(placesProvider).cache.path,
        'ready',
        '${shot.seen}-${shot.rest['cooked'] ?? 0}',
        'yfcm-${shot.id}.${await FilmWriter.ending()}',
      ),
    );
    if (to.existsSync()) return to;
    final jobs = _ref.read(filmJobsProvider.notifier);
    final job = await jobs.start('Film', to, (to) => export(shot, to, cutPack(taken: shot.taken)), quiet: true);
    final done = await jobs.wait(job.id);
    if (done == null) throw YfTrouble(Trouble.exportStopped);
    if (done.trouble case final t?) throw YfTrouble(t, 'export');
    return done.file;
  }

  /// What plays in the roll: the cut and how it is developed. The file that was filmed with its look costs less than
  /// developing it again.
  Future<(Cut, Recipe)> playing(Shot shot) async {
    final recipe = await shot.recipe();
    if (_looked(shot) case final own?) {
      final said = await rust.filmSaid(path: own.path);
      return (Cut.whole(own.path, said.seconds), Recipe(camera: 'none', p: const {}, seed: recipe.seed, strength: 0));
    }
    return (await cutOf(shot), filmBase(recipe));
  }

  /// The file that was filmed together with its look, as long as nothing was changed since.
  File? _looked(Shot shot) {
    if (shot.isCut || shot.rest['cooked'] != null) return null;
    final name = shot.rest['looked'];
    if (name is! String) return null;
    final own = File(p.join(shot.folder, name));
    return own.existsSync() ? own : null;
  }

  /// Begins to write the film of a shot, and gives the number of the export.
  Future<int> export(Shot shot, String to, rust.CutPack pack) async => rust.cutExport(
    folder: shot.folder,
    doc: (await cutOf(shot)).write(),
    recipe: filmBase(await shot.recipe()).write(),
    to: to,
    pack: pack,
  );

  /// Puts a film from elsewhere into the roll. The file is copied and stays where it is, untouched.
  Future<Shot> bring(File from, {Recipe? recipe, bool saved = true}) async {
    await Rust.ready();
    final rust.FilmSaid said;
    try {
      said = await rust.filmSaid(path: from.path);
      await rust.filmRest();
    } on Object catch (e) {
      throw YfTrouble(Trouble.filmStrange, e);
    }
    final shots = _ref.read(shotsProvider.notifier);
    final at = await from.lastModified();
    final folder = shots.folder(at: at);
    try {
      final name = 'original${p.extension(from.path).toLowerCase()}';
      final own =
          recipe ?? Recipe(camera: 'none', p: const {}, seed: at.millisecondsSinceEpoch & 0x7FFFFFFF, strength: 0);
      await shots.noteDown(folder, own);
      await copyWhole(from, File(p.join(folder.path, name)));
      final shot = Shot(
        id: p.basename(folder.path),
        folder: folder.path,
        taken: at,
        original: name,
        camera: own.camera,
        ratio: said.wide / said.high,
        albums: [?_ref.read(albumProvider)?.name],
        saved: saved,
        rest: {
          'from': p.basename(from.path),
          'seconds': said.seconds,
          'fps': said.fps,
          'wide': said.wide,
          'high': said.high,
        },
      );
      await shots.add(shot);
      try {
        await view(shot.id);
      } on Object catch (e) {
        // It can still be played.
        Log.say('view', e);
      }
      return shots.now(shot.id) ?? shot;
    } on Object catch (e) {
      await folder.delete(recursive: true).then((_) {}, onError: (Object _) {});
      if (e is YfTrouble) rethrow;
      throw YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.saveFailed, e);
    }
  }
}

final filmRoomProvider = Provider<FilmRoom>(FilmRoom.new);
