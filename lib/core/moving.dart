import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/many.dart' as rust;
import 'bridge/api/page.dart' as rust;
import 'bridge/api/photo.dart' show Made;
import 'darkroom.dart' show developOf;
import 'rust.dart';
import 'shots.dart';

/// Longest side of a picture that moves: on the screen of the roll, and as it is shared.
const movingSmall = 640;
const movingFull = 1080;

/// Shots that are more than one still photo.
extension Moves on Shot {
  /// The name of the original of a page.
  static const pageName = 'page.jpg';

  /// Its views are shown one after the other.
  bool get moves => rest['moves'] == true;
  String get movingPath => p.join(folder, 'view.gif');

  /// A page with several photos. Its document can be opened again, and its original is what the document looks like.
  bool get isPage => rest['page'] != null;
  File get pageFile => File(p.join(folder, 'page.json'));
}

/// A page is only a document at first. The darkroom makes the picture of it, which then is the original of the shot, and
/// makes it again when the document was changed and the picture taken away.
Future<void> readyPage(Shot shot) async {
  if (!shot.isPage || File(shot.originalPath).existsSync()) return;
  await (_pages[shot.id] ??= _wholePage(shot).whenComplete(() {
    // The value is not given back, or it would wait for itself.
    unawaited(_pages.remove(shot.id));
  }));
}

final _pages = <String, Future<void>>{};

/// Makes the picture, and once more when the page was changed while it was made.
Future<void> _wholePage(Shot shot) async {
  while (true) {
    final before = await shot.pageFile.readAsString();
    Future<bool> changed() async => await shot.pageFile.readAsString() != before;
    try {
      await _makePage(shot);
      if (!await changed()) return;
    } on Object {
      // A photo that left the page is gone from the folder too.
      if (!await changed()) rethrow;
    }
  }
}

/// The same page, small and quick.
Future<void> sketchPage(Shot shot, String to) => _makePage(shot, to: to, longest: 800);

Future<void> _makePage(Shot shot, {String? to, int longest = 0}) async {
  final page = await shot.pageFile.readAsString();
  final made = (jsonDecode(page) as Map<String, dynamic>)['made'] as Map<String, dynamic>?;
  await Rust.ready();
  await rust.pageMake(
    page: page,
    folder: shot.folder,
    wide: longest > 0
        ? (longest * (shot.ratio < 1 ? shot.ratio : 1)).round()
        : ((made?['wide'] as num?) ?? 2400).toInt(),
    to: to ?? shot.originalPath,
    quality: 95,
    taken: shot.taken.toIso8601String().substring(0, 19).replaceAll('-', ':').replaceAll('T', ' '),
  );
}

/// Makes the picture that moves as a GIF: views of a wiggle, or a page whose photos move.
Future<Made> makeMoving(Shot shot, String to, {required int longest}) async {
  if (shot.isPage) {
    // A slim strip is not made too narrow to be looked at.
    final wide = (longest * shot.ratio.clamp(0.5, 1)).round();
    return rust.pageMoving(
      page: await shot.pageFile.readAsString(),
      folder: shot.folder,
      wide: wide,
      to: to,
      pace: ((shot.rest['pace'] as num?) ?? 8).toDouble(),
      round: shot.rest['round'] == true,
    );
  }
  return rust.moving(
    d: developOf(shot, await shot.recipe(), longest: longest),
    to: to,
  );
}

/// Writes finished pictures one after the other as a film, `pace` of them in a second. Null on a device that cannot write
/// films yet, and then nothing offers it. The film task puts the real one in.
typedef WriteFilm = Future<File> Function(List<String> frames, {required double pace, required String to});

final writeFilmProvider = Provider<WriteFilm?>((ref) => null);
