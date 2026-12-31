import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/desk.dart' as rust;
import '../core/errors.dart';
import '../core/files/bring.dart';
import '../core/links.dart';
import '../core/film/room.dart' show filmEndings;
import '../core/log.dart';
import '../core/rust.dart';
import '../core/slots.dart';
import 'batch.dart';

/// Why the camera is closed for yfcm, and what opens it on this system.
String refusedWords() => Platform.isMacOS
    ? 'yfcm may not use the camera. Allow it in the settings of the Mac, under Privacy.'
    : Platform.isWindows
    ? 'yfcm may not use the camera. Allow desktop apps to use it in the settings of Windows, under Privacy.'
    : 'Your account may not use the camera. Add it to the group video, then sign in again.';

/// Files on their way into yfcm, however they came: dropped, opened, chosen, or behind the name of the program.
class Files {
  Files(this._ref);
  final Ref _ref;

  /// The shell puts it in. It is above all pages.
  GoRouter? router;
  GlobalKey<ScaffoldMessengerState>? words;

  BuildContext? get _context => router?.routerDelegate.navigatorKey.currentContext;
  String get _page => router?.routerDelegate.currentConfiguration.last.matchedLocation ?? '/';

  void say(String s) {
    words?.currentState
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(content: YfText(s), duration: const Duration(seconds: 4)));
  }

  /// One photo goes into the roll and opens. Many, or a folder, get a look together.
  Future<void> take(List<String> paths) async {
    if (paths.isEmpty) return;
    final links = [
      for (final path in paths)
        if (path.startsWith('yfcm:')) path,
    ];
    if (links.isNotEmpty) {
      for (final l in links) {
        await _link(l);
      }
      return take([
        for (final path in paths)
          if (!path.startsWith('yfcm:')) path,
      ]);
    }
    try {
      await Rust.ready();
    } on YfTrouble catch (e) {
      return say('${e.trouble.what} ${e.trouble.out}');
    }
    final photos = <String>[], others = <String>[];
    var many = _page == '/batch';
    for (final path in paths) {
      if (FileSystemEntity.isDirectorySync(path)) {
        many = true;
        try {
          photos.addAll(await rust.photosIn(folder: path, deep: true));
        } on Object catch (e) {
          Log.say('folder', e);
        }
      } else {
        (rust.isPhoto(path: path) ? photos : others).add(path);
      }
    }
    if (photos.isEmpty) return _other(others);
    if (photos.length == 1 && !many) return _open(photos.first);
    _ref.read(batchProvider.notifier).add(photos);
    if (_page != '/batch') unawaited(router?.push('/batch'));
  }

  /// A link from a browser or another program.
  Future<void> _link(String link) async {
    final to = router;
    if (to != null && await _ref.read(followLinkProvider)(to, link)) return;
    final open = _ref.read(openLinkProvider), context = _context;
    if (open == null || context == null || !context.mounted || !await open(context, link)) {
      say('This link holds no camera of yfcm.');
    }
  }

  Future<void> _open(String path) async {
    try {
      final shot = await _ref.read(bringProvider).photo(path);
      final to = '/roll/${shot.id}';
      // A photo that is open already makes way for the new one.
      unawaited(_page.startsWith('/roll') ? router?.pushReplacement(to) : router?.push(to));
    } on YfTrouble catch (e) {
      say('${e.trouble.what} ${e.trouble.out}');
    }
  }

  Future<void> _other(List<String> paths) async {
    final openers = _ref.read(openersProvider);
    for (final path in paths) {
      final open = openers[p.extension(path).replaceFirst('.', '').toLowerCase()];
      final context = _context;
      if (open != null && context != null && context.mounted) return open(context, path);
    }
    say(
      paths.isEmpty
          ? 'There are no photos in it.'
          : 'yfcm cannot open ${paths.length == 1 ? p.basename(paths.first) : 'these files'}. Try a photo.',
    );
  }

  static const _kinds = XTypeGroup(
    label: 'Photos and films',
    extensions: [
      'jpg', 'jpeg', 'png', 'heic', 'heif', 'avif', 'webp', 'tif', 'tiff', //
      'dng', 'arw', 'cr2', 'cr3', 'nef', 'nrw', 'orf', 'pef', 'raf', 'rw2', 'srw', ...filmEndings,
    ],
    mimeTypes: ['image/*', 'video/*'],
    uniformTypeIdentifiers: ['public.image', 'public.movie'],
  );

  /// The window of the system for choosing photos.
  Future<void> ask() async => take([
    for (final f in await openFiles(acceptedTypeGroups: const [_kinds])) f.path,
  ]);

  Future<void> askFolder() async {
    final f = await getDirectoryPath();
    if (f != null) await take([f]);
  }
}

final filesProvider = Provider(Files.new);

/// A quiet line under a heading.
class Hint extends StatelessWidget {
  const Hint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => YfText(text, style: YfType.caption.copyWith(color: context.yf.inkSoft));
}
