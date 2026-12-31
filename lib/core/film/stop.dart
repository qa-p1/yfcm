import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../albums.dart';
import '../bridge/api/page.dart' show photoSize;
import '../darkroom.dart';
import '../errors.dart';
import '../log.dart';
import '../modes.dart';
import '../recipe.dart';
import '../settings.dart';
import '../shooter.dart';
import '../shots.dart';
import 'choices.dart';
import 'reel.dart';
import 'writer.dart';

/// A film of single pictures that is growing.
@immutable
class StopNow {
  const StopNow({required this.folder, required this.pictures, this.busy = false});

  /// Where its shot lies already, so that nothing is lost when the app ends.
  final Directory folder;

  /// Names of the pictures with their look, in their order. The plain ones are called the same with `-plain`.
  final List<String> pictures;
  final bool busy;

  String at(int i) => p.join(folder.path, pictures[i]);
  static String plainOf(String name) => '${p.withoutExtension(name)}-plain.jpg';
}

/// Takes one picture with each press, and makes a film of them. Dolls, clay, paper: whatever is moved by hand.
class StopMotion extends Notifier<StopNow?> {
  static const folderName = 'stop';

  @override
  StopNow? build() => null;

  Recipe? _recipe;
  DateTime _at = DateTime(0);
  Future<void> _turn = Future.value();

  /// Presses wait for each other, so a quick finger loses none.
  Future<void> _inTurn(Future<void> Function() what) => _turn = _turn
      .then((_) => what())
      .onError((e, _) => ref.read(shooterProvider.notifier).say(e, Trouble.photoFailed));

  void _tell() {
    final have = state?.pictures.length ?? 0;
    ref.read(runProvider.notifier).put(ModeRun(have: have));
  }

  /// One more picture: what stands on the stage now.
  Future<void> press() => _inTurn(() async {
    final live = ref.read(shooterProvider).live?.id;
    final shooter = ref.read(shooterProvider.notifier), shots = ref.read(shotsProvider.notifier);
    if (live == null) return;
    var now = state;
    if (now == null) {
      _at = DateTime.now();
      final recipe = _recipe = shooter.recipeNow(at: _at);
      if (recipe == null) return;
      final folder = shots.folder(at: _at);
      await shots.noteDown(folder, recipe);
      await Directory(p.join(folder.path, folderName)).create();
      now = StopNow(folder: folder, pictures: const []);
    }
    // Numbers go on after one was taken back, so no picture gets the name of another.
    final last = now.pictures.isEmpty ? 0 : int.parse(p.basenameWithoutExtension(now.pictures.last));
    final name = p.join(folderName, '${last + 1}.jpg'.padLeft(8, '0'));
    state = StopNow(folder: now.folder, pictures: now.pictures, busy: true);
    try {
      await ref
          .read(reelProvider)
          .picture(
            live,
            looked: p.join(now.folder.path, name),
            plain: p.join(now.folder.path, StopNow.plainOf(name)),
            longest: 1920,
          );
      state = StopNow(folder: now.folder, pictures: [...now.pictures, name]);
      shooter.blink();
    } on Object {
      state = now.pictures.isEmpty ? null : now;
      rethrow;
    } finally {
      _tell();
    }
  });

  /// The last picture was not good.
  Future<void> back() => _inTurn(() async {
    final now = state;
    if (now == null) return;
    final name = now.pictures.last;
    for (final n in [name, StopNow.plainOf(name)]) {
      final f = File(p.join(now.folder.path, n));
      if (f.existsSync()) await f.delete();
    }
    final rest = now.pictures.sublist(0, now.pictures.length - 1);
    if (rest.isEmpty) {
      await now.folder.delete(recursive: true);
      state = null;
    } else {
      state = StopNow(folder: now.folder, pictures: rest);
    }
    _tell();
  });

  /// Makes the film and puts it into the roll. With one picture there is nothing to show.
  Future<Shot?> end() async {
    Shot? made;
    await _inTurn(() async {
      final now = state, recipe = _recipe;
      if (now == null || recipe == null) return;
      state = StopNow(folder: now.folder, pictures: now.pictures, busy: true);
      try {
        made = await filmOf(
          now.folder,
          now.pictures,
          recipe: recipe,
          at: _at,
          fps: ref.read(settingsProvider).pick(stopSpeed).toDouble(),
          album: ref.read(albumProvider)?.name,
        );
        await ref.read(shotsProvider.notifier).add(made!);
        if (ref.mounted) ref.read(darkroomProvider.notifier).develop(made!.id);
      } finally {
        if (ref.mounted) {
          // When it failed the pictures are still there, and the next press tries it again.
          state = made == null ? StopNow(folder: now.folder, pictures: now.pictures) : null;
          _tell();
        }
      }
    });
    return made;
  }

  /// Writes both films out of the pictures in a folder. The start of the app uses it too, for pictures that were left.
  static Future<Shot> filmOf(
    Directory folder,
    List<String> pictures, {
    required Recipe recipe,
    required DateTime at,
    required double fps,
    String? album,
  }) async {
    final ending = await FilmWriter.ending();
    final shape = ((recipe.rest['shape'] as num?) ?? 0.5625).toDouble();
    // A film is never larger than its pictures. The plain ones show more, and are cut to the same shape.
    Future<FilmSize> sizeOf(String name) async {
      final own = await photoSize(path: p.join(folder.path, name));
      if (own == null) throw YfTrouble(Trouble.openFailed, name);
      final wide = min(own.$1.toDouble(), own.$2 * shape);
      return FilmSize.of(shape, min(1080, shape < 1 ? wide : wide / shape).floor() ~/ 2 * 2);
    }

    Future<FilmMade> write(String name, String Function(String) of) async {
      final size = await sizeOf(of(pictures.first));
      final film = await FilmWriter.begin(
        p.join(folder.path, name),
        filmPlan(wide: size.wide, high: size.high, fps: fps, taken: at, camera: recipe.camera),
      );
      try {
        for (final (i, n) in pictures.indexed) {
          await film.picture(p.join(folder.path, of(n)), i / fps);
        }
        return await film.end();
      } on Object {
        await film.drop();
        rethrow;
      }
    }

    final size = await sizeOf(pictures.first);
    final made = await write('film.$ending', (n) => n);
    var plain = true;
    try {
      await write('original.$ending', StopNow.plainOf);
    } on Object catch (e) {
      Log.say('plain stop motion', e);
      plain = false;
    }
    final view = File(p.join(folder.path, 'view.jpg'));
    await File(p.join(folder.path, pictures.first)).copy(view.path);
    return Shot(
      id: p.basename(folder.path),
      folder: folder.path,
      taken: at,
      original: plain ? 'original.$ending' : 'film.$ending',
      camera: recipe.camera,
      albums: [?album],
      ratio: shape,
      seen: 1,
      rest: {
        'seconds': (made.seconds * 1000).round() / 1000,
        'fps': fps,
        'wide': size.wide,
        'high': size.high,
        'bytes': made.bytes.toInt(),
        'stop': pictures.length,
        if (plain) 'looked': 'film.$ending',
      },
    );
  }
}

final stopMotionProvider = NotifierProvider<StopMotion, StopNow?>(StopMotion.new);
