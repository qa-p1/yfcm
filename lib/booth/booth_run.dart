import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/bridge/api/many.dart' as rust;
import '../core/bridge/api/photo.dart' as rust;
import '../core/errors.dart';
import '../core/files/whole.dart';
import '../core/log.dart';
import '../core/recipe.dart';
import '../core/rust.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/shots.dart';
import 'arrange.dart';
import 'page_doc.dart';
import 'pages.dart';
import 'templates.dart';

const boothSize = Setting('boothSize', 'slim');
const boothSeconds = Setting<num>('boothSeconds', 3);
const boothPaper = Setting('boothPaper', '#f6f5f1');
const boothPattern = Setting('boothPattern', 'none');

/// The words at the foot of a strip. Without any it is the date.
const boothWords = Setting('boothWords', '');

/// Each photo is a second of pictures.
const boothMoves = Setting('boothMoves', false);

enum BoothPhase { ready, counting, shooting, done }

@immutable
class BoothState {
  const BoothState({this.phase = BoothPhase.ready, this.left = 0, this.taken = 0, this.doc, this.folder, this.shot});
  final BoothPhase phase;

  /// Seconds until the next photo.
  final int left;
  final int taken;

  /// The strip as it grows.
  final PageDoc? doc;
  final String? folder;
  final Shot? shot;

  bool get busy => phase == BoothPhase.counting || phase == BoothPhase.shooting;

  BoothState copyWith({BoothPhase? phase, int? left, int? taken, PageDoc? doc, Shot? shot}) => BoothState(
    phase: phase ?? this.phase,
    left: left ?? this.left,
    taken: taken ?? this.taken,
    doc: doc ?? this.doc,
    folder: folder,
    shot: shot ?? this.shot,
  );
}

/// An empty strip with the paper and the words that are chosen.
PageDoc emptyStrip(Map<String, Object?> settings, DateTime at, {int seed = 1}) {
  final paper = settings.pick(boothPaper), pattern = settings.pick(boothPattern);
  final words = settings.pick(boothWords).trim();
  var d = freshPage(
    PageKind.strip,
    const [],
    seed: seed,
    date: words.isEmpty ? dayOf(at) : words,
    made: {'size': settings.pick(boothSize)},
  );
  d = d.with_('ground', {'colour': paper, if (pattern != 'none') 'pattern': pattern});
  // Long words get smaller, so that they stay on the paper.
  final size = min(0.1, 1.75 / max(1, words.length));
  return d.with_('words', [
    for (final w in d.words) {...w, 'ink': inkOn(paper), if (words.isNotEmpty) 'size': short(size)},
  ]);
}

/// Four photos, one after the other, and the strip of them. The strip is written after each photo, so what was taken is
/// never lost.
class Booth extends Notifier<BoothState> {
  static const photos = 4;

  /// Pictures of one photo that moves, and the time between two of them.
  static const _row = 8, _every = 0.11;

  int _turn = 0;

  @override
  BoothState build() {
    ref.onDispose(() => _turn++);
    return const BoothState();
  }

  Map<String, Object?> get _settings => ref.read(settingsProvider);
  Shooter get _shooter => ref.read(shooterProvider.notifier);

  bool _gone(int turn) => turn != _turn || !ref.mounted;

  Future<void> start() async {
    if (state.busy || !ref.read(shooterProvider).capture.runs) return;
    final turn = ++_turn;
    final at = DateTime.now();
    final moves = _settings.pick(boothMoves);
    try {
      final folder = ref.read(shotsProvider.notifier).folder(at: at);
      state = BoothState(
        phase: BoothPhase.counting,
        left: _settings.pick(boothSeconds).toInt(),
        doc: emptyStrip(_settings, at, seed: at.millisecondsSinceEpoch % 100000),
        folder: folder.path,
      );
      for (var i = 0; i < photos; i++) {
        for (var s = _settings.pick(boothSeconds).toInt(); s > 0; s--) {
          state = state.copyWith(phase: BoothPhase.counting, left: s);
          await Future<void>.delayed(const Duration(seconds: 1));
          if (_gone(turn)) return await _enough(folder, at);
        }
        state = state.copyWith(phase: BoothPhase.shooting, left: 0);
        final cell = await (moves ? _second(folder, i + 1) : _one(folder, i + 1));
        final doc = state.doc!.cell(i, (c) => {...windowOf(c), ...cell});
        if (ref.mounted) state = state.copyWith(taken: i + 1, doc: doc);
        await _note(folder, doc);
        if (_gone(turn)) return await _enough(folder, at);
        // A moment to breathe, and to see what it became.
        await Future<void>.delayed(const Duration(milliseconds: 900));
        if (_gone(turn)) return await _enough(folder, at);
      }
      await _finish(folder, at);
    } on Object catch (e) {
      _shooter.say(e, Trouble.photoFailed);
      if (!ref.mounted) return;
      final folder = state.folder;
      if (folder != null) await _enough(Directory(folder), at);
    }
  }

  Future<void> _finish(Directory folder, DateTime at) async {
    final shot = await ref.read(pagesProvider).keep(state.doc!, folder: folder, at: at);
    if (ref.mounted) state = state.copyWith(phase: BoothPhase.done, shot: shot);
  }

  /// It was ended early. Photos that were taken stay, an empty folder goes.
  Future<void> _enough(Directory folder, DateTime at) async {
    final doc = state.doc;
    try {
      if (doc != null && doc.filled > 0) {
        if (ref.mounted) await ref.read(pagesProvider).keep(doc, folder: folder, at: at);
      } else if (folder.existsSync()) {
        await folder.delete(recursive: true);
      }
    } on Object catch (e) {
      Log.say('booth', e);
    }
    if (ref.mounted) state = const BoothState();
  }

  /// Not now. Also takes the finished strip away from the screen.
  void stop() {
    _turn++;
    if (!state.busy) state = const BoothState();
  }

  Future<void> _note(Directory folder, PageDoc doc) async {
    await writeWhole(File(p.join(folder.path, 'page.json')), utf8.encode(doc.write()));
    await ref
        .read(shotsProvider.notifier)
        .noteDown(folder, Recipe(camera: doc.kind.name, p: const {}, seed: doc.seed, rest: {'shape': doc.ratio}));
  }

  Recipe _recipe(int number) {
    final r = _shooter.recipeNow(at: DateTime.now());
    if (r == null) throw StateError('no camera');
    // Other dust on each.
    return r.copyWith(seed: r.seed + number * 101);
  }

  Future<Part> _one(Directory folder, int number) async {
    final recipe = _recipe(number);
    final some = Directory(p.join(folder.path, 'next-$number'));
    try {
      final taken = await _shooter.takeMore(some.path);
      final name = 'photo-$number${p.extension(taken.path)}';
      await File(taken.path).rename(p.join(folder.path, name));
      return await _cell(folder, number, [name], recipe);
    } finally {
      if (some.existsSync()) await some.delete(recursive: true);
    }
  }

  /// A second of frames out of the feed, shown there and back.
  Future<Part> _second(Directory folder, int number) async {
    final live = ref.read(shooterProvider).live;
    if (live == null) throw StateError('no live picture');
    var recipe = _recipe(number);
    // The frames are cut already.
    recipe = recipe.copyWith(
      rest: {
        for (final e in recipe.rest.entries)
          if (e.key != 'cut') e.key: e.value,
      },
    );
    final some = Directory(p.join(folder.path, 'next-$number'));
    try {
      _shooter.blink();
      await rust.watchStart(
        live: live.id,
        what: const rust.Watching(kind: 'row', count: _row, seconds: _every),
        folder: some.path,
      );
      final began = DateTime.now();
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        final now = await rust.watchNow(live: live.id);
        // A feed that stands still does not hold up the booth for ever.
        if (now == null || now.over || DateTime.now().difference(began).inSeconds > 6) break;
      }
      final frames = await rust.watchEnd(live: live.id);
      if (frames.isEmpty) throw StateError('no frames');
      final names = <String>[];
      for (final (i, f) in frames.indexed) {
        final name = 'photo-$number-${'$i'.padLeft(2, '0')}.jpg';
        await File(p.join(some.path, f.file)).rename(p.join(folder.path, name));
        names.add(name);
      }
      return await _cell(folder, number, [...names, ...names.reversed.skip(1).take(max(0, names.length - 2))], recipe);
    } finally {
      if (some.existsSync()) await some.delete(recursive: true);
    }
  }

  Future<Part> _cell(Directory folder, int number, List<String> files, Recipe recipe) async {
    final view = 'photo-$number-view.jpg';
    final r = recipe.rest;
    final shape = ((r['shape'] as num?) ?? 0).toDouble();
    await Rust.ready();
    await rust.develop(
      d: rust.Develop(
        from: p.join(folder.path, files.first),
        recipe: recipe.write(),
        shape: shape,
        mirror: r['mirror'] == true,
        zoom: ((r['cut'] as num?) ?? 1).toDouble(),
        longest: 900,
      ),
      to: p.join(folder.path, view),
      quality: 90,
    );
    return {'files': files, 'recipe': jsonDecode(recipe.write()), 'view': view, if (shape > 0) 'own': short(shape)};
  }
}

final boothProvider = NotifierProvider<Booth, BoothState>(Booth.new);
