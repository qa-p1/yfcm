import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'cameras.dart';
import 'errors.dart';
import 'files/places.dart';
import 'files/whole.dart';
import 'log.dart';
import 'look/extras.dart';

/// A camera of the person: stolen from a photo, built, made of an edit or received. One small JSON file each in the folder
/// `cameras`, with the words of a recipe and of a line of `assets/cameras.jsonl`.
@immutable
class Own {
  const Own(this.id, this.json);

  final String id;
  final Map<String, Object?> json;

  String get name => json['name'] is String ? (json['name']! as String).trim() : '';

  /// Its colours stand in a table, which is too large for a code.
  bool get hasTable => json['table'] != null;

  static const usualBody = ['compact', 'gloss', '#D8543A', '#2A2A2E', ''];

  Camera get camera {
    final body = json['body'];
    BodyLook? look;
    try {
      if (body is List && body.length == 5) look = BodyLook.read(body);
    } on Object catch (e) {
      // It came from somebody else, and its colours are no colours.
      Log.say('body', e);
    }
    // Everything is asked for its kind, because a file can come from anybody.
    T? get<T extends Object>(String k) => switch (json[k]) {
      final T v => v,
      _ => null,
    };
    return Camera(
      id: id,
      name: name.isEmpty ? 'Unnamed' : name,
      group: Camera.ownGroup,
      year: int.tryParse(get<String>('made')?.split('-').first ?? '') ?? 0,
      note: get<String>('note') ?? 'Your own camera.',
      body: look ?? BodyLook.read(usualBody),
      p: get<Map<String, dynamic>>('p') ?? const {},
      flash: get<String>('flash') ?? 'none',
      aspect: RegExp(r'^[1-9]\d*(\.\d+)?(:[1-9]\d*(\.\d+)?)?$').hasMatch(get<String>('aspect') ?? '')
          ? get<String>('aspect')
          : null,
      more: {
        for (final k in const ['look', 'edit', 'glass', 'texture', 'stamp', 'frame']) k: ?get<Map<String, Object?>>(k),
        'table': ?get<String>('table'),
        'strength': ?get<num>('strength'),
      },
    );
  }

  /// A camera as the beginning of an own one, with the date, paper and glass that belong to it.
  static Map<String, Object?> from(Camera c) => {
    'name': c.own ? c.name : 'My ${c.name}',
    'note': c.own ? c.note : 'Made from ${c.name}.',
    'body': c.body.write(),
    'p': c.p,
    'flash': c.flash,
    'aspect': ?c.aspect,
    'strength': ?c.more['strength'],
    for (final k in const ['look', 'table', 'edit']) k: ?c.more[k],
    for (final e in Extra.values)
      if (e != Extra.flash) e.name: ?Usual.of(c, e),
  };

  String write() => jsonEncode(json);

  Own copyWith(Map<String, Object?> changes) => Own(id, {
    for (final e in json.entries)
      if (!changes.containsKey(e.key)) e.key: e.value,
    for (final e in changes.entries) e.key: ?e.value,
  });
}

/// All own cameras, the newest first.
class OwnCameras extends Notifier<List<Own>> {
  Directory get _folder => Directory(p.join(ref.read(placesProvider).data.path, 'cameras'));

  @override
  List<Own> build() {
    final all = <(DateTime, Own)>[];
    try {
      if (_folder.existsSync()) {
        for (final f in _folder.listSync().whereType<File>()) {
          if (p.extension(f.path) != '.json') continue;
          try {
            all.add((
              f.lastModifiedSync(),
              Own(p.basenameWithoutExtension(f.path), jsonDecode(f.readAsStringSync()) as Map<String, Object?>),
            ));
          } on Object catch (e) {
            // One broken file does not take the others with it.
            Log.say('own camera', e);
          }
        }
      }
    } on Object catch (e) {
      Log.say('own cameras', e);
    }
    all.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, o) in all) o];
  }

  /// Keeps a new camera and hands it back with its id.
  Future<Own> add(Map<String, Object?> json) async {
    final now = DateTime.now();
    final id = 'own-${now.millisecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1296).toRadixString(36)}';
    final o = Own(id, {...json, 'made': now.toIso8601String().substring(0, 10)});
    await _write(o);
    state = [o, ...state];
    return o;
  }

  Future<void> put(Own o) async {
    await _write(o);
    state = [for (final s in state) s.id == o.id ? o : s];
  }

  /// Old shots keep their look, because its numbers stand in their recipes.
  Future<void> remove(Own o) async {
    state = [
      for (final s in state)
        if (s.id != o.id) s,
    ];
    try {
      await File(p.join(_folder.path, '${o.id}.json')).delete();
    } on Object catch (e) {
      Log.say('own camera', e);
    }
  }

  Future<void> bringBack(Own o) async {
    await _write(o);
    state = [o, ...state];
  }

  Future<void> _write(Own o) async {
    try {
      await writeWhole(File(p.join(_folder.path, '${o.id}.json')), utf8.encode(jsonEncode(o.json)));
    } on Object catch (e) {
      throw YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.saveFailed, e);
    }
  }
}

final ownCamerasProvider = NotifierProvider<OwnCameras, List<Own>>(OwnCameras.new);
