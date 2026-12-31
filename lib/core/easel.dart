import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'bridge/api/easel.dart' as rust;
import 'bridge/api/photo.dart' show Develop;
import 'log.dart';
import 'look/paper_view.dart' show imageOf;
import 'recipe.dart';
import 'rust.dart';

/// A photo that lies open to be worked on. Its light stays in the engine, so a new recipe is only drawn. What is asked for
/// while it draws waits, and only the last of it is drawn: a finger is never behind a queue.
class Easel extends ChangeNotifier {
  Easel(this.develop, {this.enough = 2600});

  /// The original and how the shot was framed.
  final Develop develop;

  /// The longest side of the light that is kept. Enough for a screen; [full] opens all of it.
  final int enough;

  rust.EaselFacts? _facts;
  Future<rust.EaselFacts>? _opening;
  int? _whole;
  bool _over = false;

  ui.Image? _image;
  (Recipe, int)? _next;
  Timer? _finer;
  bool _busy = false;

  /// The picture as it was drawn last.
  ui.Image? get image => _image;

  /// Known when it is open.
  rust.EaselFacts? get facts => _facts;
  double get ratio => _facts == null ? 0.75 : _facts!.wide / _facts!.high;

  /// The last drawing went wrong.
  bool failed = false;

  /// Milliseconds that the last drawing took.
  int took = 0;

  Future<rust.EaselFacts> open() => _opening ??= () async {
    await Rust.ready();
    final f = await rust.easelOpen(d: develop, enough: enough);
    if (_over) {
      await rust.easelClose(id: f.id);
      throw StateError('closed');
    }
    _facts = f;
    return f;
  }();

  /// Shows [recipe], quick and small at first when [moving], and as large as [longest] when the finger rests.
  void show(Recipe recipe, {required int longest, bool moving = false}) {
    _finer?.cancel();
    if (moving && longest > 900) {
      _next = (recipe, 820);
      _finer = Timer(const Duration(milliseconds: 220), () {
        _next = (recipe, longest);
        unawaited(_draw());
      });
    } else {
      _next = (recipe, longest);
    }
    unawaited(_draw());
  }

  Future<void> _draw() async {
    if (_busy || _over) return;
    _busy = true;
    try {
      final id = (await open()).id;
      while (_next != null && !_over) {
        final (recipe, longest) = _next!;
        _next = null;
        final clock = Stopwatch()..start();
        final image = await imageOf(await rust.easelDraw(id: id, recipe: recipe.write(), longest: longest));
        took = clock.elapsedMilliseconds;
        if (_over) {
          image.dispose();
          return;
        }
        final old = _image;
        _image = image;
        failed = false;
        notifyListeners();
        // The last frame may still be painting it.
        if (old != null) unawaited(Future<void>.delayed(const Duration(milliseconds: 100), old.dispose));
      }
    } on Object catch (e) {
      if (_over) return;
      Log.say('easel', e);
      failed = true;
      notifyListeners();
    } finally {
      _busy = false;
    }
  }

  /// One picture for something else than the page: a small camera in a row, or the picture before.
  Future<ui.Image> picture(Recipe recipe, int longest) async =>
      imageOf(await rust.easelDraw(id: (await open()).id, recipe: recipe.write(), longest: longest));

  /// Every pixel, for a very close look.
  Future<ui.Image> full(Recipe recipe) async {
    await open();
    _whole ??= (await rust.easelOpen(d: develop, enough: 0)).id;
    final id = _whole!;
    final image = await imageOf(await rust.easelDraw(id: id, recipe: recipe.write(), longest: 8000));
    if (_over) unawaited(rust.easelClose(id: id));
    return image;
  }

  rust.EaselShape? shape(Recipe recipe) =>
      _facts == null ? null : rust.easelShape(id: _facts!.id, recipe: recipe.write());

  @override
  void dispose() {
    _over = true;
    _finer?.cancel();
    if (_facts != null) unawaited(rust.easelClose(id: _facts!.id));
    if (_whole != null) unawaited(rust.easelClose(id: _whole!));
    _image?.dispose();
    super.dispose();
  }
}

/// The way between a place in the picture and a place in the upright negative, both from 0 to 1.
@immutable
class Ground {
  Ground(List<double> toNegative) : _to = Float64List.fromList(toNegative), _back = _turned(toNegative);
  static final same = Ground(const [1, 0, 0, 0, 1, 0, 0, 0, 1]);

  final Float64List _to;
  final Float64List _back;

  static Float64List _turned(List<double> m) {
    double c(int i, int j) {
      final a = (i + 1) % 3, b = (i + 2) % 3, d = (j + 1) % 3, e = (j + 2) % 3;
      return m[a * 3 + d] * m[b * 3 + e] - m[a * 3 + e] * m[b * 3 + d];
    }

    final det = m[0] * c(0, 0) + m[1] * c(0, 1) + m[2] * c(0, 2);
    return Float64List.fromList([
      for (var i = 0; i < 3; i++)
        for (var j = 0; j < 3; j++) c(j, i) / det,
    ]);
  }

  static ui.Offset _on(Float64List m, ui.Offset p) {
    final w = m[6] * p.dx + m[7] * p.dy + m[8];
    return ui.Offset((m[0] * p.dx + m[1] * p.dy + m[2]) / w, (m[3] * p.dx + m[4] * p.dy + m[5]) / w);
  }

  ui.Offset toNegative(ui.Offset p) => _on(_to, p);
  ui.Offset toPicture(ui.Offset p) => _on(_back, p);

  /// Paints a picture of the whole negative of [from] so that its cut fills [into].
  Float64List paint(ui.Size from, ui.Rect into) {
    // Column by column, as the canvas wants it.
    final b = _back;
    double row(int r, int c) {
      final k = c == 0 ? 1 / from.width : (c == 1 ? 1 / from.height : 1.0);
      final at = switch (r) {
        0 => b[c] * into.width + b[6 + c] * into.left,
        1 => b[3 + c] * into.height + b[6 + c] * into.top,
        _ => b[6 + c],
      };
      return at * k;
    }

    return Float64List.fromList([
      row(0, 0), row(1, 0), 0, row(2, 0), //
      row(0, 1), row(1, 1), 0, row(2, 1), //
      0, 0, 1, 0, //
      row(0, 2), row(1, 2), 0, row(2, 2),
    ]);
  }
}
