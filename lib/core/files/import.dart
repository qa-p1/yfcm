import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show IconData;
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart' show Ph;

import '../albums.dart';
import '../bridge/api/photo.dart' as rust;
import '../darkroom.dart';
import '../errors.dart';
import '../film/room.dart';
import '../log.dart';
import '../recipe.dart';
import '../rust.dart';
import '../shots.dart';
import 'places.dart';
import 'whole.dart';

const _door = MethodChannel('yfcm/photos');

/// Kinds of files that this system can open. RAW files of single makers need the system, which only phones and the Mac
/// have. DNG opens everywhere.
final photoEndings = [
  'jpg', 'jpeg', 'png', 'dng', //
  if (!Platform.isLinux && !Platform.isWindows) ...[
    'heic',
    'heif',
    'webp',
    'tif',
    'tiff',
    'cr2',
    'cr3',
    'nef',
    'arw',
    'raf',
    'orf',
    'rw2',
    'pef',
    'srw',
  ],
];

/// Where photos come from.
enum PhotoSource {
  library('Photo library', 'As many as you like', Ph.images),
  files('Files', 'Photos, RAW files and films', Ph.folderOpen),
  clipboard('Clipboard', 'A photo that you copied', Ph.clipboardText);

  const PhotoSource(this.label, this.says, this.icon);
  final String label;
  final String says;
  final IconData icon;

  /// A computer has no photo library that a program can ask.
  static List<PhotoSource> get here => [
    if (Platform.isIOS || Platform.isAndroid) library,
    files,
    if (Platform.isIOS || Platform.isAndroid || Platform.isLinux || Platform.isMacOS) clipboard,
  ];
}

/// Lets the person choose photos and hands back copies that yfcm may read. An empty list when they chose none. A test puts
/// another one in.
/// With `films` those can be chosen too.
typedef PickPhotos = Future<List<File>> Function(PhotoSource from, {int most, bool films});

final pickPhotosProvider = Provider<PickPhotos>(
  (ref) => (from, {most = 0, films = false}) async {
    // Copies stand here until they are in the roll. Those of yesterday are not needed any more.
    Future<String> folder() async {
      final f = Directory(p.join(ref.read(placesProvider).cache.path, 'in'));
      await f.create(recursive: true);
      final old = DateTime.now().subtract(const Duration(days: 1));
      await for (final e in f.list()) {
        if ((await e.stat()).modified.isBefore(old)) await e.delete(recursive: true);
      }
      return f.path;
    }

    try {
      switch (from) {
        case PhotoSource.library:
          final got = await _door.invokeListMethod<String>('pickPhotos', {
            'most': most,
            'kind': films ? 'any' : 'photos',
            'folder': await folder(),
          });
          return [for (final g in got ?? const <String>[]) File(g)];
        case PhotoSource.clipboard:
          final got = await _door.invokeMethod<String>('pastePhoto', {'folder': await folder()});
          return [if (got != null) File(got)];
        case PhotoSource.files:
          final kinds = XTypeGroup(
            label: films ? 'Photos and films' : 'Photos',
            extensions: [
              for (final e in [...photoEndings, if (films) ...filmEndings]) ...[e, e.toUpperCase()],
            ],
            mimeTypes: ['image/*', if (films) 'video/*'],
            uniformTypeIdentifiers: ['public.image', 'public.camera-raw-image', if (films) 'public.movie'],
          );
          final got = most == 1
              ? [
                  ?await openFile(acceptedTypeGroups: [kinds]),
                ]
              : await openFiles(acceptedTypeGroups: [kinds]);
          return [for (final g in got) File(g.path)];
      }
    } on Object catch (e) {
      throw YfTrouble(Trouble.openFailed, e);
    }
  },
);

/// Brings photos into the roll. The files themselves are copied and stay where they are, untouched.
class Importer {
  Importer(this._ref);
  final Ref _ref;

  /// What an imported photo is developed with at first: nothing at all.
  static Recipe plain(int seed) => Recipe(camera: 'none', p: const {}, seed: seed, strength: 0);

  /// Hands back the new shots and how many files could not be read.
  Future<(List<Shot>, int)> add(List<File> files, {void Function(int)? done}) async {
    final shots = _ref.read(shotsProvider.notifier);
    final out = <Shot>[];
    var wrong = 0;
    await Rust.ready();
    for (final (i, f) in files.indexed) {
      Directory? folder;
      try {
        if (isFilmFile(f.path)) {
          out.add(await _ref.read(filmRoomProvider).bring(f));
          if (p.isWithin(p.join(_ref.read(placesProvider).cache.path, 'in'), f.path)) unawaited(_drop(f));
          done?.call(i + 1);
          continue;
        }
        final ending = p.extension(f.path).toLowerCase();
        final facts = await rust.facts(path: f.path);
        final said = facts == null ? const <String, Object?>{} : jsonDecode(facts) as Map<String, Object?>;
        final at = _taken(said['taken'] as String?) ?? await f.lastModified();
        folder = shots.folder(at: at);
        final to = File(p.join(folder.path, 'original${ending.isEmpty ? '.jpg' : ending}'));
        await f.copy('${to.path}.part');
        await File('${to.path}.part').rename(to.path);
        await _depth(to.path, p.join(folder.path, 'depth.png'));
        final recipe = plain(at.millisecondsSinceEpoch & 0x7FFFFFFF);
        // A small picture tells whether it can be opened at all, and its shape.
        final small = await rust.developSmall(
          d: rust.Develop(from: to.path, recipe: recipe.write(), shape: 0, mirror: false, zoom: 1, longest: 64),
        );
        await shots.noteDown(folder, recipe);
        final shot = Shot(
          id: p.basename(folder.path),
          folder: folder.path,
          taken: at,
          original: p.basename(to.path),
          camera: recipe.camera,
          ratio: small.wide / small.high,
          albums: [?_ref.read(albumProvider)?.name],
          // It is among the photos already. Only an edited one is handed over again.
          saved: true,
          rest: {'from': p.basename(f.path)},
        );
        await shots.add(shot);
        _ref.read(darkroomProvider.notifier).develop(shot.id);
        out.add(shot);
        // What the system had copied for us is in the roll now. A file of the person is never touched.
        if (p.isWithin(p.join(_ref.read(placesProvider).cache.path, 'in'), f.path)) unawaited(_drop(f));
      } on Object catch (e) {
        Log.say('import', e);
        wrong++;
        if (folder != null) unawaited(folder.delete(recursive: true).then((_) {}, onError: (Object _) {}));
        // The next ones will not fit either.
        if (isFull(e) || (e is YfTrouble && e.trouble == Trouble.diskFull)) throw YfTrouble(Trouble.diskFull, e);
      }
      done?.call(i + 1);
    }
    return (out, wrong);
  }

  static Future<void> _drop(File copy) async {
    try {
      await copy.delete();
    } on Object catch (e) {
      Log.say('copy', e);
    }
  }

  /// A portrait photo of a phone knows how deep it is, and a soft lamp can use that.
  static Future<void> _depth(String from, String to) async {
    if (!Platform.isIOS && !Platform.isMacOS) return;
    try {
      await _door.invokeMethod<bool>('depthOf', {'path': from, 'to': to});
    } on Object catch (e) {
      // Nearly all photos have none.
      Log.say('depth', e);
    }
  }

  /// `2026:12:30 20:15:00`, as cameras write it.
  static DateTime? _taken(String? s) {
    if (s == null || s.length < 19) return null;
    return DateTime.tryParse('${s.substring(0, 10).replaceAll(':', '-')} ${s.substring(11, 19)}');
  }
}

final importerProvider = Provider<Importer>(Importer.new);

/// What another app handed over with "open in", a share or a link: names of files, and links that begin with `yfcm:`.
/// Files are copies in the cache. Empty on systems without it.
final handedInProvider = StreamProvider<List<String>>((ref) async* {
  if (!Platform.isIOS && !Platform.isAndroid) return;
  await for (final e in const EventChannel('yfcm/handed').receiveBroadcastStream()) {
    if (e is List && e.isNotEmpty) yield e.cast<String>();
  }
});
