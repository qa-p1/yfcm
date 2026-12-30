import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/many.dart' as rust;
import 'bridge/api/page.dart' as rust;
import 'bridge/api/photo.dart' show Made;
import 'darkroom.dart' show developOf;
import 'shots.dart';

/// Longest side of a picture that moves: on the screen of the roll, and as it is shared.
const movingSmall = 640;
const movingFull = 1080;

/// Shots that are more than one still photo.
extension Moves on Shot {
  /// Its views are shown one after the other.
  bool get moves => rest['moves'] == true;
  String get movingPath => p.join(folder, 'view.gif');

  /// A page with several photos. Its document can be opened again.
  bool get isPage => rest['page'] != null;
  File get pageFile => File(p.join(folder, 'page.json'));
}

/// Makes the picture that moves as a GIF: views of a wiggle, or a page whose photos move.
Future<Made> makeMoving(Shot shot, String to, {required int longest}) async {
  if (shot.isPage) {
    final wide = shot.ratio >= 1 ? longest : (longest * shot.ratio).round();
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
