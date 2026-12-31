import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'errand.dart';
import 'errors.dart';
import 'files/places.dart';
import 'files/whole.dart';
import 'film/stop.dart';
import 'film/writer.dart';
import 'log.dart';
import 'recipe.dart';
import 'waiting.dart';

/// One press of the shutter: a folder with the original, how it is developed, and what the person said about it.
@immutable
class Shot {
  const Shot({
    required this.id,
    required this.folder,
    required this.taken,
    required this.original,
    required this.camera,
    this.ratio = 0.75,
    this.raw,
    this.film,
    this.heart = false,
    this.albums = const [],
    this.seen = 0,
    this.saved = false,
    this.gone,
    this.rest = const {},
  });

  factory Shot.read(String folder, Map<String, Object?> j) => Shot(
    id: p.basename(folder),
    folder: folder,
    taken: DateTime.parse(j['taken']! as String),
    original: j['original']! as String,
    camera: j['camera']! as String,
    ratio: ((j['ratio'] as num?) ?? 0.75).toDouble(),
    raw: j['raw'] as String?,
    film: j['film'] as String?,
    heart: (j['heart'] as bool?) ?? false,
    albums: [...?(j['albums'] as List<Object?>?)?.cast<String>()],
    seen: ((j['seen'] as num?) ?? 0).toInt(),
    saved: (j['saved'] as bool?) ?? false,
    gone: j['gone'] == null ? null : DateTime.parse(j['gone']! as String),
    rest: {
      for (final e in j.entries)
        if (!_known.contains(e.key)) e.key: e.value,
    },
  );

  static const _known = {
    'taken',
    'original',
    'camera',
    'ratio',
    'raw',
    'film',
    'heart',
    'albums',
    'seen',
    'saved',
    'gone',
  };

  final String id;
  final String folder;
  final DateTime taken;

  /// Names of files in the folder.
  final String original;
  final String? raw;
  final String? film;
  final String camera;

  /// Width to height of the finished picture.
  final double ratio;
  final bool heart;
  final List<String> albums;

  /// How often `view.jpg` was made. 0 is never. A new number means a new picture.
  final int seen;

  /// The finished picture was handed to the photos of the system.
  final bool saved;

  /// When it was put into the bin.
  final DateTime? gone;

  /// What a newer version wrote.
  final Map<String, Object?> rest;

  bool get isFilm => const {'.mov', '.mp4', '.m4v', '.mkv', '.webm', '.3gp', '.avi'}.contains(p.extension(original));
  String get originalPath => p.join(folder, original);
  String? get rawPath => raw == null ? null : p.join(folder, raw);
  String get viewPath => p.join(folder, 'view.jpg');
  File get recipeFile => File(p.join(folder, 'recipe.json'));

  Future<Recipe> recipe() async => Recipe.read(await recipeFile.readAsString());

  Map<String, Object?> write() => {
    'taken': taken.toIso8601String(),
    'original': original,
    'camera': camera,
    'ratio': ratio,
    'raw': ?raw,
    'film': ?film,
    if (heart) 'heart': true,
    if (albums.isNotEmpty) 'albums': albums,
    'seen': seen,
    'saved': saved,
    'gone': ?gone?.toIso8601String(),
    ...rest,
  };

  Shot copyWith({
    String? original,
    String? Function()? raw,
    String? camera,
    String? film,
    double? ratio,
    bool? heart,
    List<String>? albums,
    int? seen,
    bool? saved,
    DateTime? Function()? gone,
    Map<String, Object?>? rest,
  }) => Shot(
    id: id,
    folder: folder,
    taken: taken,
    original: original ?? this.original,
    raw: raw == null ? this.raw : raw(),
    film: film ?? this.film,
    camera: camera ?? this.camera,
    ratio: ratio ?? this.ratio,
    heart: heart ?? this.heart,
    albums: albums ?? this.albums,
    seen: seen ?? this.seen,
    saved: saved ?? this.saved,
    gone: gone == null ? this.gone : gone(),
    rest: rest ?? this.rest,
  );

  @override
  bool operator ==(Object other) =>
      other is Shot &&
      other.id == id &&
      other.original == original &&
      other.seen == seen &&
      other.saved == saved &&
      other.heart == heart &&
      other.gone == gone &&
      other.camera == camera &&
      other.film == film &&
      other.original == original &&
      other.ratio == ratio &&
      listEquals(other.albums, albums) &&
      mapEquals(other.rest, rest);
  @override
  int get hashCode => Object.hash(id, seen, saved, heart, gone);
}

/// All shots, the newest first. The folders are the truth; `index.json` only makes the start quick.
class Shots extends Notifier<List<Shot>> {
  Timer? _soon;
  var _only = false;
  Future<void> _last = Future.value();
  final _ready = Completer<void>();

  Places get _places => ref.read(placesProvider);
  File get _index => _places.file('index.json');

  /// Done when the folders were compared with the index.
  Future<void> get ready => _ready.future;

  @override
  List<Shot> build() {
    ref.onDispose(() => _soon?.cancel());
    // Only what is taken from now on. The app itself finds it on the disk afterwards.
    if (_only = ref.read(errandProvider).closed) {
      if (!_ready.isCompleted) _ready.complete();
      return [];
    }
    var first = <Shot>[];
    try {
      if (_index.existsSync()) {
        final j = jsonDecode(_index.readAsStringSync()) as Map<String, Object?>;
        first = [
          for (final e in j.entries)
            Shot.read(p.joinAll([_places.shots.path, ...e.key.split('/')]), e.value! as Map<String, Object?>),
        ];
      }
    } on Object catch (e) {
      Log.say('index', e);
    }
    unawaited(Future(_compare));
    return first..sort(_newest);
  }

  static int _newest(Shot a, Shot b) {
    final t = b.taken.compareTo(a.taken);
    return t == 0 ? b.id.compareTo(a.id) : t;
  }

  /// Adds what is on the disk and not in the index, and drops what is not on the disk any more.
  Future<void> _compare() async {
    try {
      final found = <String>{};
      final fresh = <Shot>[];
      final known = {for (final s in state) s.id};
      if (_places.shots.existsSync()) {
        await for (final year in _places.shots.list()) {
          if (year is! Directory) continue;
          await for (final month in year.list()) {
            if (month is! Directory) continue;
            await for (final f in month.list()) {
              if (f is! Directory) continue;
              final id = p.basename(f.path);
              found.add(id);
              if (known.contains(id)) continue;
              final shot = await _look(f);
              if (shot != null) fresh.add(shot);
            }
          }
        }
      }
      final gone = known.difference(found);
      if (ref.mounted && (gone.isNotEmpty || fresh.isNotEmpty)) {
        final now = {for (final s in state) s.id};
        _show([
          for (final s in state)
            if (!gone.contains(s.id)) s,
          for (final s in fresh)
            if (!now.contains(s.id)) s,
        ]);
      }
    } on Object catch (e) {
      Log.say('compare', e);
    } finally {
      if (!_ready.isCompleted) _ready.complete();
    }
  }

  /// Looks at the folders once more, after a backup was brought back.
  Future<void> again() async => _only ? null : _compare();

  /// Reads a folder that the index does not know: from its own file, or from what lies in it.
  Future<Shot?> _look(Directory f) async {
    try {
      final own = File(p.join(f.path, 'shot.json'));
      if (own.existsSync()) return Shot.read(f.path, jsonDecode(await own.readAsString()) as Map<String, Object?>);
    } on Object catch (e) {
      Log.say('shot', e);
    }
    final names = [await for (final e in f.list()) p.basename(e.path)];
    final photo = names.where((n) => n.startsWith('original.') && !n.endsWith('.part')).toList()
      ..sort((a, b) => (a.endsWith('.dng') ? 1 : 0) - (b.endsWith('.dng') ? 1 : 0));
    // A burst that was cut off: its photos lie in a folder of their own.
    if (photo.isEmpty && names.contains('burst')) {
      photo.addAll([
        await for (final e in Directory(p.join(f.path, 'burst')).list())
          if (e.path.endsWith('.jpg')) p.join('burst', p.basename(e.path)),
      ]);
      photo.sort();
    }
    // Pictures of dolls that nobody made a film of yet.
    if (photo.isEmpty && names.contains(StopMotion.folderName)) return _dolls(f);
    // A film that was cut off is whole up to its last second.
    if (photo.isEmpty) photo.addAll(await _settle(f, names));
    final page = names.contains('page.json');
    if (page) photo.insert(0, 'page.jpg');
    // A press that never became a photo.
    if (photo.isEmpty) return null;
    var camera = 'clear', ratio = 0.75;
    try {
      final r = Recipe.read(await File(p.join(f.path, 'recipe.json')).readAsString());
      camera = r.camera;
      ratio = ((r.rest['shape'] as num?) ?? 0.75).toDouble();
    } on Object catch (e) {
      Log.say('recipe', e);
    }
    final film = const {'.mov', '.mp4'}.contains(p.extension(photo.first));
    return Shot(
      seen: film && names.contains('view.jpg') ? 1 : 0,
      id: p.basename(f.path),
      folder: f.path,
      taken: File(p.join(f.path, page ? 'page.json' : photo.first)).lastModifiedSync(),
      original: photo.first,
      raw: photo.first.endsWith('.dng') ? null : photo.where((n) => n.endsWith('.dng')).firstOrNull,
      camera: camera,
      film: names.where((n) => n == 'live.mov' || n == 'live.mp4').firstOrNull,
      ratio: ratio,
      rest: {
        if (page) 'page': camera,
        if (photo.first.startsWith('burst')) 'burst': photo,
        if (film && names.any((n) => n.startsWith('film.'))) 'looked': 'film${p.extension(photo.first)}',
      },
    );
  }

  static Future<Shot?> _dolls(Directory f) async {
    try {
      final pictures = [
        await for (final e in Directory(p.join(f.path, StopMotion.folderName)).list())
          if (e.path.endsWith('.jpg') && !e.path.endsWith('-plain.jpg'))
            p.join(StopMotion.folderName, p.basename(e.path)),
      ]..sort();
      if (pictures.isEmpty) return null;
      final recipe = Recipe.read(await File(p.join(f.path, 'recipe.json')).readAsString());
      final at = File(p.join(f.path, 'recipe.json')).lastModifiedSync();
      return await StopMotion.filmOf(f, pictures, recipe: recipe, at: at, fps: 12);
    } on Object catch (e) {
      Log.say('dolls', e);
      return null;
    }
  }

  /// Makes whole films of those that were interrupted, and gives the name of the original.
  static Future<List<String>> _settle(Directory f, List<String> names) async {
    final whole = <String>[];
    for (final n in names.where((n) => n.endsWith('.mov.part') || n.endsWith('.mp4.part'))) {
      final name = p.withoutExtension(n);
      try {
        final made = await FilmWriter.settle(p.join(f.path, name));
        if (made.frames > 0) whole.add(name);
      } on Object catch (e) {
        Log.say('settle', e);
      }
    }
    return whole.where((n) => n.startsWith('original.')).toList();
  }

  /// A new folder for the next shot. Quick, because the shutter waits for it.
  /// A photo that comes back gets its old name with `id`.
  Directory folder({DateTime? at, String? id}) {
    final t = at ?? DateTime.now();
    String two(int n, [int w = 2]) => '$n'.padLeft(w, '0');
    final name =
        id ??
        '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}-${two(t.millisecond, 3)}';
    var folder = Directory(p.join(_places.shots.path, '${t.year}', two(t.month), name));
    // Two shots of one millisecond.
    for (var n = 2; folder.existsSync(); n++) {
      folder = Directory(p.join(folder.parent.path, '$name-$n'));
    }
    try {
      return folder..createSync(recursive: true);
    } on Object catch (e) {
      throw YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.saveFailed, e);
    }
  }

  /// Writes how a shot is developed. If the app dies now, nothing is missing.
  Future<void> noteDown(Directory folder, Recipe recipe) async {
    try {
      await writeWhole(File(p.join(folder.path, 'recipe.json')), utf8.encode(recipe.write()));
    } on Object catch (e) {
      throw YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.saveFailed, e);
    }
  }

  Future<void> add(Shot shot) async {
    // While the folders are still compared after the start, it may have been found on the disk already.
    _show([
      shot,
      for (final s in state)
        if (s.id != shot.id) s,
    ]);
    await _own(shot);
  }

  Shot? now(String id) => state.where((s) => s.id == id).firstOrNull;

  /// Changes one shot, on the screen at once and on the disk right after.
  Future<Shot?> change(String id, Shot Function(Shot) how) async {
    final i = state.indexWhere((s) => s.id == id);
    if (i < 0) return null;
    final now = how(state[i]);
    if (now == state[i]) return now;
    _show([...state]..[i] = now);
    await _own(now);
    return now;
  }

  /// Develops it another way from now on. The original stays as it is.
  Future<void> cook(Shot shot, Recipe recipe) async {
    await writeWhole(shot.recipeFile, utf8.encode(recipe.write()));
    await change(
      shot.id,
      (s) => s.copyWith(
        camera: recipe.camera,
        ratio: ((recipe.rest['shape'] as num?) ?? s.ratio).toDouble(),
        saved: false,
        rest: {...s.rest, 'cooked': (((s.rest['cooked'] as num?) ?? 0) + 1).toInt()},
      ),
    );
  }

  /// Gone for good. The bin is `change` with `gone`.
  Future<void> remove(Iterable<Shot> shots) async {
    final ids = {for (final s in shots) s.id};
    _show([
      for (final s in state)
        if (!ids.contains(s.id)) s,
    ]);
    for (final s in shots) {
      try {
        await Directory(s.folder).delete(recursive: true);
      } on Object catch (e) {
        Log.say('remove', e);
      }
    }
  }

  Future<void> _own(Shot s) async {
    try {
      await writeWhole(File(p.join(s.folder, 'shot.json')), utf8.encode(jsonEncode(s.write())));
    } on Object catch (e) {
      // The original is safe already. The index and the next start put the rest right.
      Log.say('shot', e);
    }
  }

  void _show(List<Shot> now) {
    state = now..sort(_newest);
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 500), save);
  }

  Future<void> save() {
    _soon?.cancel();
    // The list belongs to the app that knows all shots.
    if (_only) return _last;
    final root = _places.shots.path;
    final j = {for (final s in state) p.split(p.relative(s.folder, from: root)).join('/'): s.write()};
    return _last = _last
        .then((_) async => writeWhole(_index, utf8.encode(jsonEncode(j))))
        .onError((e, _) => Log.say('index', e));
  }
}

final shotsProvider = NotifierProvider<Shots, List<Shot>>(Shots.new);

/// The shots that are not in the bin and do not wait to be shown.
final rollProvider = Provider<List<Shot>>((ref) {
  final waits = ref.watch(waitsProvider);
  return [
    for (final s in ref.watch(shotsProvider))
      if (s.gone == null && !waits.contains(s.id)) s,
  ];
});
