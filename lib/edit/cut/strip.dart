import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/bridge/api/cutting.dart' as rust;
import '../../core/log.dart';
import '../../core/look/paper_view.dart' show imageOf;
import '../../core/recipe.dart';

/// Small pictures of films for the line, made one after the other, those that are on the screen first. While a new look is
/// made, the old picture stays.
class FilmStrip extends ChangeNotifier {
  FilmStrip(this.folder);
  final String folder;

  static const _most = 240;
  static const longest = 112;

  final _done = LinkedHashMap<String, (String, ui.Image)>();
  final _wanted = <String, (String, double, Recipe)>{};
  final _sounds = <String, Float32List>{};
  final _asked = <String>{};
  final _texts = Expando<String>();
  bool _busy = false;
  bool _over = false;

  ui.Image? ask(String film, double time, Recipe look) {
    final key = '$film ${(time * 100).round()}';
    final text = _texts[look] ??= look.write();
    final had = _done.remove(key);
    if (had != null) _done[key] = had;
    if (had == null || had.$1 != text) {
      _wanted
        ..remove(key)
        ..[key] = (film, time, look);
      // The page moved on from what was asked long ago.
      while (_wanted.length > 60) {
        _wanted.remove(_wanted.keys.first);
      }
      unawaited(_work());
    }
    return had?.$2;
  }

  /// How loud a stretch of a film or of music is. Null until it is known.
  Float32List? sound(String file, double from, double to, int parts) {
    final key = '$file $from $to $parts';
    final had = _sounds[key];
    if (had == null && _asked.add(key)) {
      unawaited(
        rust.soundPeaks(path: p.join(folder, file), from: from, to: to, parts: parts).then((v) {
          _sounds[key] = v;
          if (!_over) notifyListeners();
        }, onError: (Object e) => Log.say('peaks', e)),
      );
    }
    return had;
  }

  Future<void> _work() async {
    if (_busy || _over) return;
    _busy = true;
    // The page asks for all of them while it is drawn.
    await Future<void>.delayed(Duration.zero);
    while (_wanted.isNotEmpty && !_over) {
      final key = _wanted.keys.last;
      final (film, time, look) = _wanted.remove(key)!;
      try {
        final image = await imageOf(
          await rust.filmLook(
            path: p.join(folder, film),
            recipe: look.write(),
            time: time,
            longest: longest,
            exact: false,
          ),
        );
        if (_over) {
          image.dispose();
          break;
        }
        _done.remove(key)?.$2.dispose();
        _done[key] = (_texts[look] ??= look.write(), image);
        while (_done.length > _most) {
          _done.remove(_done.keys.first)!.$2.dispose();
        }
        notifyListeners();
      } on Object catch (e) {
        if (!_over) Log.say('strip', e);
      }
    }
    _busy = false;
  }

  @override
  void dispose() {
    _over = true;
    for (final (_, i) in _done.values) {
      i.dispose();
    }
    super.dispose();
  }
}
