import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../errors.dart';
import '../files/places.dart';
import 'room.dart';

/// Kinds of music that yfcm plays by itself, on every system.
const musicEndings = ['mp3', 'wav', 'flac', 'm4a', 'aac', 'ogg', 'aif', 'aiff'];

/// Lets the person choose films, from the photos of a phone or from files, and hands back files that yfcm may read. A test
/// puts another one in.
typedef PickFilms = Future<List<File>> Function({required bool library, int most});

final pickFilmsProvider = Provider<PickFilms>(
  (ref) => ({required library, most = 0}) async {
    try {
      if (library) {
        final folder = Directory(p.join(ref.read(placesProvider).cache.path, 'in'));
        await folder.create(recursive: true);
        final got = await const MethodChannel('yfcm/photos')
            .invokeListMethod<String>('pickPhotos', {'most': most, 'kind': 'films', 'folder': folder.path});
        return [for (final g in got ?? const <String>[]) File(g)];
      }
      final kinds = [
        XTypeGroup(
          label: 'Films',
          extensions: [...filmEndings, for (final e in filmEndings) e.toUpperCase()],
          mimeTypes: const ['video/*'],
          uniformTypeIdentifiers: const ['public.movie'],
        ),
      ];
      final got = most == 1 ? [?await openFile(acceptedTypeGroups: kinds)] : await openFiles(acceptedTypeGroups: kinds);
      return [for (final g in got) File(g.path)];
    } on Object catch (e) {
      throw YfTrouble(Trouble.openFailed, e);
    }
  },
);

/// One file with music. Null when the person chose none.
final pickMusicProvider = Provider<Future<File?> Function()>(
  (ref) => () async {
    try {
      final got = await openFile(
        acceptedTypeGroups: [
          XTypeGroup(
            label: 'Music',
            extensions: [...musicEndings, for (final e in musicEndings) e.toUpperCase()],
            mimeTypes: const ['audio/*'],
            uniformTypeIdentifiers: const ['public.audio'],
          ),
        ],
      );
      return got == null ? null : File(got.path);
    } on Object catch (e) {
      throw YfTrouble(Trouble.openFailed, e);
    }
  },
);
