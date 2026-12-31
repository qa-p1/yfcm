import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/bridge/api/many.dart' as rust;
import '../core/bridge/api/photo.dart' as rust;
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/files/whole.dart';
import '../core/film/room.dart';
import '../core/look/extras.dart' show Extras;
import '../core/many.dart';
import '../core/moving.dart';
import '../core/recipe.dart';
import '../core/rust.dart';
import '../core/shots.dart';
import 'page_doc.dart';

/// A photo of the roll as it goes into a window.
Part photoFrom(Shot s) => {'shot': s.id, 'own': short(s.ratio)};

/// `30 December 2026`, as it stands on strips and pages.
String dayOf(DateTime t) => '${t.day} ${Extras.months[t.month - 1]} ${t.year}';

/// Pages in the roll. A page is a shot: its folder has copies of its photos and `page.json`, and the darkroom makes the
/// picture. So a page lives on when a photo that is on it is deleted, and it can be opened and changed at any time.
class Pages {
  const Pages(this._ref);
  final Ref _ref;

  Shots get _shots => _ref.read(shotsProvider.notifier);

  static Future<PageDoc> open(Shot shot) async => PageDoc.read(await shot.pageFile.readAsString());

  /// Puts a page into the roll, or changes the one that it was opened from. The booth has a folder with photos already.
  Future<Shot> keep(PageDoc d, {Shot? into, Directory? folder, DateTime? at}) async {
    final when = at ?? DateTime.now();
    final to = into != null ? Directory(into.folder) : folder ?? _shots.folder(at: when);
    try {
      final doc = await _bring(d, to);
      final moves = doc.moves;
      Map<String, Object?> rest(Map<String, Object?> old) => {
        for (final e in old.entries)
          if (e.key != 'moves' && e.key != 'plays') e.key: e.value,
        'page': doc.kind.name,
        if (doc.plays) 'plays': true,
        if (moves) ...{'moves': true, 'round': true, 'pace': doc.made['pace'] ?? 8},
      };
      if (into != null) {
        await writeWhole(into.pageFile, utf8.encode(doc.write()));
        final old = File(into.originalPath);
        if (old.existsSync()) await old.delete();
        final r = await into.recipe();
        await _shots.change(into.id, (s) => s.copyWith(rest: rest(s.rest)));
        await _shots.cook(into, r.copyWith(rest: {...r.rest, 'shape': doc.ratio}));
        await _tidy(doc, to);
        _ref.read(darkroomProvider.notifier).develop(into.id);
        return into;
      }
      await writeWhole(File(p.join(to.path, 'page.json')), utf8.encode(doc.write()));
      final recipe = Recipe(camera: doc.kind.name, p: const {}, seed: doc.seed, rest: {'shape': doc.ratio});
      await _shots.noteDown(to, recipe);
      final shot = Shot(
        id: p.basename(to.path),
        folder: to.path,
        taken: when,
        original: Moves.pageName,
        camera: recipe.camera,
        ratio: doc.ratio,
        rest: rest(const {}),
      );
      await _shots.add(shot);
      _ref.read(darkroomProvider.notifier).develop(shot.id);
      return shot;
    } on YfTrouble {
      rethrow;
    } on Object catch (e) {
      throw YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.saveFailed, e);
    }
  }

  /// Copies the photos that are not in the folder yet.
  Future<PageDoc> _bring(PageDoc d, Directory to) async {
    final all = {for (final s in _ref.read(shotsProvider)) s.id: s};
    var next = 1;
    bool taken(int n) => to.listSync().any((f) => p.basename(f.path).startsWith('photo-$n'));
    Future<Part> bring(Part c) async {
      if (c['shot'] == null || (c['files'] as List?)?.isNotEmpty == true) return c;
      final shot = all[c['shot']];
      // Deleted for good while its page was open.
      if (shot == null) return windowOf(c);
      while (taken(next)) {
        next++;
      }
      return {...c, ...await _copy(shot, to, 'photo-${next++}', plays: d.kind != PageKind.contact)};
    }

    final cells = <Part>[], aside = <Part>[];
    for (final c in d.cells) {
      cells.add(await bring(c));
    }
    for (final c in d.aside) {
      aside.add(await bring(c));
    }
    return d.with_('cells', cells).make('aside', aside.isEmpty ? null : aside);
  }

  Future<Part> _copy(Shot shot, Directory to, String name, {required bool plays}) async {
    final recipe = await shot.recipe();
    if (shot.isFilm) {
      // A picture of it for paper, and the finished film, so that the page needs nothing of the shot any more.
      await File(shot.viewPath).copy(p.join(to.path, '$name.jpg'));
      final film = plays ? await _ref.read(filmRoomProvider).small(shot, p.join(to.path, '$name-film')) : null;
      return {
        'files': ['$name.jpg'],
        if (film != null) 'film': p.basename(film.path),
      };
    }
    if (plays && shot.film != null && !shot.moves) {
      // A live photo moves on a page as well. When its film cannot be read, the photo is still there.
      try {
        final film = await _ref.read(filmRoomProvider).small(shot, p.join(to.path, '$name-film'));
        return {...await _photo(shot, recipe, to, name), 'film': p.basename(film.path)};
      } on YfTrouble catch (e) {
        if (e.trouble == Trouble.diskFull || e.trouble == Trouble.exportStopped) rethrow;
      }
    }
    return _photo(shot, recipe, to, name);
  }

  Future<Part> _photo(Shot shot, Recipe recipe, Directory to, String name) async {
    if (shot.moves && !shot.isPage) {
      await Rust.ready();
      final some = Directory(p.join(to.path, '$name.part'));
      try {
        final frames = await rust.movingFrames(d: developOf(shot, recipe, longest: 1200), folder: some.path);
        for (final f in {...frames}) {
          await File(f).rename(p.join(to.path, '$name-${p.basename(f)}'));
        }
        return {
          'files': [for (final f in frames) '$name-${p.basename(f)}'],
        };
      } finally {
        if (some.existsSync()) await some.delete(recursive: true);
      }
    }
    final view = '$name-view.jpg';
    if (shot.isPage || recipe.joins != null) {
      // Its other originals stay where they are, so the finished photo goes along.
      await Rust.ready();
      await readyPage(shot);
      await rust.develop(d: developOf(shot, recipe), to: p.join(to.path, '$name.jpg'), quality: 95);
      return {
        'files': ['$name.jpg'],
      };
    }
    final file = '$name${p.extension(shot.original)}';
    await File(shot.originalPath).copy(p.join(to.path, file));
    final small = File(shot.viewPath);
    if (small.existsSync()) await small.copy(p.join(to.path, view));
    return {
      'files': [file],
      'recipe': jsonDecode(recipe.write()),
      if (small.existsSync()) 'view': view,
    };
  }

  /// Photos that were taken off the page are not kept.
  Future<void> _tidy(PageDoc d, Directory folder) async {
    final used = {
      for (final c in [...d.cells, ...d.aside]) ...[...?(c['files'] as List?), c['view'], c['film']],
    };
    for (final f in folder.listSync().whereType<File>()) {
      final n = p.basename(f.path);
      if (n.startsWith('photo-') && !used.contains(n)) await f.delete();
    }
  }
}

final pagesProvider = Provider<Pages>(Pages.new);
