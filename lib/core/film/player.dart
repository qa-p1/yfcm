import 'dart:async';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bridge/api/cutting.dart' as rust;
import '../bridge/api/live.dart' show LiveShape;
import '../live.dart';
import '../log.dart';
import '../recipe.dart';
import '../rust.dart';
import 'cut.dart';

typedef OpenLive = Future<LivePicture> Function(LiveShape, Recipe);

/// Plays a cut film into a picture of the engine, with its sound. The clock is the speaker; this only looks at it.
class CutPlayer extends ChangeNotifier {
  CutPlayer({required this.folder, required this.base, required this.open});

  final String folder;
  final Recipe base;
  final OpenLive open;

  LivePicture? _live;
  int? _id;
  Timer? _watch;
  Cut? _cut;
  (int, int)? _size;
  Future<void> _last = Future.value();
  bool _over = false;
  int _quiet = 0;

  LivePicture? get picture => _live;
  double at = 0;
  double long = 0;
  bool playing = false;

  /// `strange` for a film that this device cannot open, else words for the log.
  String? trouble;

  /// The picture gets as many pixels as it takes on the screen, up to `most` on its longer side.
  static (int, int) sizeFor(Size box, double pixels, {int most = 1920}) {
    final k = min(pixels, most / max(1, box.longestSide));
    int even(double v) => max(1, (v * k / 2).round()) * 2;
    return (even(box.width), even(box.height));
  }

  LiveShape _shape((int, int) s) =>
      LiveShape(wide: s.$1, high: s.$2, quarters: 0, mirror: false, zoom: 1, seed: 1, fps: 0, film: false);

  /// Shows `cut` in a picture of this size. The first call opens it, later ones only change what is new.
  void show(Cut cut, (int, int) size, {bool onlySeen = false}) {
    if (_over) return;
    final (was, before) = (_cut, _size);
    if (identical(was, cut) && before == size) return;
    _cut = cut;
    _size = size;
    if (was == null) {
      _last = _last.then((_) => _open()).onError((e, _) {
        _failed(e);
      });
      return;
    }
    _last = _last
        .then((_) async {
          final id = _id, live = _live;
          if (_over || id == null || live == null) return;
          if (before != size && _size == size) {
            await live.shape(_shape(size));
            rust.cutAgain(id: id);
          }
          if (!identical(was, cut) && identical(_cut, cut)) {
            rust.cutChange(id: id, doc: cut.write(), onlySeen: onlySeen);
            _look();
            _follow();
          }
        })
        .onError((e, _) {
          _failed(e);
        });
  }

  Future<void> _open() async {
    await Rust.ready();
    if (_over) return;
    final live = await open(_shape(_size!), Recipe.read(rust.cutPlain()));
    if (_over) return live.close();
    _live = live;
    final id = await rust.cutOpen(live: live.id, folder: folder, doc: _cut!.write(), recipe: base.write());
    if (_over) {
      await rust.cutClose(id: id);
      return live.close();
    }
    _id = id;
    if (at > 0) rust.cutSeek(id: id, to: at);
    if (playing) rust.cutPlay(id: id, on_: true, round: _round);
    _look();
    _follow();
  }

  void _failed(Object? e) {
    Log.say('player', e);
    if (_over) return;
    trouble = '$e'.contains('strange') ? 'strange' : '$e';
    playing = false;
    notifyListeners();
  }

  bool _round = false;

  /// Plays from where the line stands, or from the beginning when it stands at the end. With `round` it goes on and on.
  void play({bool round = false}) {
    if (long > 0 && at >= long - 0.05) at = 0;
    playing = true;
    _round = round;
    if (_id case final id?) {
      if (at == 0) rust.cutSeek(id: id, to: 0);
      rust.cutPlay(id: id, on_: true, round: round);
      _follow();
    }
    notifyListeners();
  }

  void pause() {
    if (!playing) return;
    playing = false;
    if (_id case final id?) {
      rust.cutPlay(id: id, on_: false, round: false);
      _look();
    }
    notifyListeners();
  }

  void toggle() => playing ? pause() : play();

  void seek(double to) {
    at = to.clamp(0, long > 0 ? long : double.infinity);
    if (_id case final id?) {
      rust.cutSeek(id: id, to: at);
      _follow();
    }
    notifyListeners();
  }

  /// Looks at the clock while it moves, and a moment longer for what goes wrong with the first picture.
  void _follow() {
    _quiet = 0;
    _watch ??= Timer.periodic(const Duration(milliseconds: 33), (_) {
      _look();
      // A slow card takes a while for the first picture, and nothing is known before it.
      if (!playing && ++_quiet > 90 && (long > 0 || trouble != null || _quiet > 1800)) {
        _watch?.cancel();
        _watch = null;
      }
    });
  }

  void _look() {
    final id = _id;
    final n = id == null ? null : rust.cutNow(id: id);
    if (n == null) return;
    final said = n.trouble;
    if (said != null && said != trouble) Log.say('film', said);
    if (n.at == at && n.long == long && n.playing == playing && said == trouble) return;
    at = n.at;
    long = n.long;
    playing = n.playing;
    trouble = said;
    notifyListeners();
  }

  @override
  void dispose() {
    _over = true;
    _watch?.cancel();
    unawaited(
      _last
          .then((_) async {
            if (_id case final id?) await rust.cutClose(id: id);
            await _live?.close();
            // Decoders are given back, so that the camera finds them free.
            await rust.filmRest();
          })
          .onError((e, _) {
            Log.say('close', e);
          }),
    );
    super.dispose();
  }
}

/// Makes players. A test puts pictures without a screen in.
final cutPlayerProvider = Provider<CutPlayer Function({required String folder, required Recipe base})>((ref) {
  final open = ref.watch(openLiveProvider);
  return ({required folder, required base}) => CutPlayer(folder: folder, base: base, open: open);
});
