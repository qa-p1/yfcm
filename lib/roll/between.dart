import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/awake.dart';
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/files/places.dart';
import '../core/files/whole.dart';
import '../core/log.dart';
import '../core/near/near.dart';
import '../core/shots.dart';

// Photos go from one device of a person to another one, over the local network. A photo goes whole: its original, how it
// is developed, its heart and its albums. So its look can be changed there as well.
//
// The sender says `photo` with its id, what is known of it and the names of its files. The other one answers `want`,
// `have` or `no`. After `want` come the files in that order, and then the answer is `kept` or `no`.

/// The word that brings the two devices together. See `NearHost`.
const photosPurpose = 'photos';

/// Which addresses the line uses. Null is all of the local network. A test stays on its own machine.
final nearOnlyProvider = Provider<List<InternetAddress>?>((ref) => null);

enum LineStage {
  /// Nothing yet: the person chooses who sends.
  still,

  /// This device shows its code, or waits for more photos.
  waiting,

  /// This device looks for the one with the code.
  looking,
  moving,
  done,
}

@immutable
class LineState {
  const LineState({
    this.stage = LineStage.still,
    this.chosen = const [],
    this.code,
    this.other = '',
    this.at = 0,
    this.of = 0,
    this.part = 0,
    this.moved = 0,
    this.had = 0,
    this.arrived = const [],
    this.trouble,
  });

  final LineStage stage;

  /// Ids of photos that are to go from here.
  final List<String> chosen;

  /// What this device shows while it waits.
  final NearCode? code;

  /// How the other device calls itself.
  final String other;

  /// The photo that is on its way, from 0, how many there are, and how far it is.
  final int at;
  final int of;
  final double part;

  /// How many went over, and how many were there already.
  final int moved;
  final int had;

  /// Ids of photos that came here, the newest last.
  final List<String> arrived;
  final Trouble? trouble;

  LineState copyWith({
    LineStage? stage,
    List<String>? chosen,
    NearCode? Function()? code,
    String? other,
    int? at,
    int? of,
    double? part,
    int? moved,
    int? had,
    List<String>? arrived,
    Trouble? Function()? trouble,
  }) => LineState(
    stage: stage ?? this.stage,
    chosen: chosen ?? this.chosen,
    code: code == null ? this.code : code(),
    other: other ?? this.other,
    at: at ?? this.at,
    of: of ?? this.of,
    part: part ?? this.part,
    moved: moved ?? this.moved,
    had: had ?? this.had,
    arrived: arrived ?? this.arrived,
    trouble: trouble == null ? this.trouble : trouble(),
  );
}

/// One end of the line. It is open only while its page is.
class PhotoLine extends Notifier<LineState> {
  NearHost? _host;
  NearChannel? _guest;

  /// Counts up when the person leaves, so that what still runs knows that nobody waits for it.
  int _turn = 0;

  @override
  LineState build() {
    ref.onDispose(() {
      unawaited(_host?.close());
      unawaited(_guest?.close());
    });
    return const LineState();
  }

  /// The page that is open now. One that is still fading out must not close the line of the next one.
  Object? _page;

  /// What was chosen before the person went to scan a code. The page with the code goes on with it.
  List<String> _kept = const [];

  void enter(Object page) {
    _page = page;
    if (_kept.isEmpty) {
      if (state.stage != LineStage.still) unawaited(leave());
      return;
    }
    state = LineState(chosen: _kept);
    _kept = const [];
  }

  void scanning() => _kept = state.chosen;

  /// The page is closed.
  Future<void> left(Object page) async {
    if (identical(page, _page)) await leave();
  }

  /// Photos that shall go from here. Those of the booth and films as well.
  void choose(List<Shot> shots) => state = LineState(chosen: [for (final s in shots) s.id], arrived: state.arrived);

  // ---- sending

  Future<void> join(NearCode code) async {
    if (state.stage == LineStage.looking || state.stage == LineStage.moving) return;
    final turn = ++_turn;
    state = LineState(stage: LineStage.looking, chosen: state.chosen);
    NearChannel? c;
    try {
      c = await joinNear(code, purpose: photosPurpose, name: ownName(), only: ref.read(nearOnlyProvider));
      if (turn != _turn || !ref.mounted) return;
      _guest = c;
      await keepAwake(on: true);
      final all = {for (final s in ref.read(shotsProvider)) s.id: s};
      final shots = [for (final id in state.chosen) ?all[id]];
      state = state.copyWith(stage: LineStage.moving, other: c.name, of: shots.length);
      final answers = StreamIterator(c.messages);
      for (final (i, s) in shots.indexed) {
        if (turn != _turn || !ref.mounted) return;
        state = state.copyWith(at: i, part: 0);
        final went = await _send(c, answers, s, (part) {
          if (turn == _turn && ref.mounted) state = state.copyWith(part: part);
        });
        if (turn != _turn || !ref.mounted) return;
        state = went ? state.copyWith(moved: state.moved + 1) : state.copyWith(had: state.had + 1);
      }
      state = state.copyWith(stage: LineStage.done);
    } on Object catch (e) {
      if (turn != _turn || !ref.mounted) return;
      final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.nearFailed, e).trouble;
      state = LineState(chosen: state.chosen, moved: state.moved, had: state.had, trouble: t);
    } finally {
      await c?.close();
      if (identical(_guest, c)) _guest = null;
      await keepAwake(on: false);
    }
  }

  /// False when it was there already.
  static Future<bool> _send(
    NearChannel to,
    StreamIterator<NearMessage> answers,
    Shot s,
    void Function(double part) onPart,
  ) async {
    Future<String> answer() async {
      if (!await answers.moveNext()) throw YfTrouble(Trouble.nearGone);
      final m = answers.current;
      if (m.kind == 'no') {
        throw YfTrouble(m.head['why'] == Trouble.diskFull.name ? Trouble.nearFull : Trouble.nearFailed, m.head['why']);
      }
      return m.kind;
    }

    final files = <File>[];
    await for (final f in Directory(s.folder).list()) {
      final name = p.basename(f.path);
      if (f is File && name != 'shot.json' && _fine(name)) files.add(f);
    }
    var sum = 0, out = 0;
    for (final f in files) {
      sum += await f.length();
    }
    await to.send({
      'kind': 'photo',
      'id': s.id,
      'shot': s.write(),
      'files': [for (final f in files) p.basename(f.path)],
    });
    if (await answer() == 'have') return false;
    for (final f in files) {
      await sendFile(to, f, onSent: (n) => onPart(sum == 0 ? 1 : (out + n) / sum));
      out += await f.length();
    }
    if (await answer() != 'kept') throw YfTrouble(Trouble.nearFailed, 'no answer');
    return true;
  }

  // ---- receiving

  /// Shows a code and takes the photos of whoever has it.
  Future<void> wait() async {
    if (_host != null) return;
    final turn = ++_turn;
    try {
      // What was on its way when the app ended.
      if (_coming.existsSync()) await _coming.delete(recursive: true);
      final h = await NearHost.open(purpose: photosPurpose, name: ownName(), only: ref.read(nearOnlyProvider));
      if (turn != _turn || !ref.mounted) return await h.close();
      _host = h;
      void show() {
        if (turn == _turn && ref.mounted) state = state.copyWith(code: () => h.code.value);
      }

      h.code.addListener(show);
      // One after the other. Whoever comes in between waits.
      var last = Future<void>.value();
      h.guests.listen((c) => last = last.then((_) => _take(c, turn)));
      state = LineState(stage: LineStage.waiting, code: h.code.value, arrived: state.arrived);
      await keepAwake(on: true);
    } on Object catch (e) {
      if (turn != _turn || !ref.mounted) return;
      state = LineState(trouble: e is YfTrouble ? e.trouble : YfTrouble(Trouble.nearFailed, e).trouble);
    }
  }

  /// Where photos lie until they are whole. Beside the shots, so that they only change their names at the end.
  Directory get _coming => Directory(p.join(ref.read(placesProvider).data.path, 'coming'));

  Future<void> _take(NearChannel c, int turn) async {
    if (turn != _turn || !ref.mounted) return await c.close();
    final coming = _coming;
    _guest = c;
    state = state.copyWith(stage: LineStage.moving, other: c.name, at: 0, of: 0, part: 0, trouble: () => null);
    final said = StreamIterator(c.messages);
    try {
      while (await said.moveNext()) {
        if (turn != _turn || !ref.mounted) return;
        if (said.current.kind != 'photo') continue;
        final shot = await _one(c, said, coming);
        if (turn != _turn || !ref.mounted) return;
        if (shot == null) continue;
        state = state.copyWith(arrived: [...state.arrived, shot.id], at: state.at + 1, part: 0);
        ref.read(darkroomProvider.notifier).develop(shot.id);
      }
    } on Object catch (e) {
      final t = e is YfTrouble ? e.trouble : YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.nearFailed, e).trouble;
      await c.send({'kind': 'no', 'why': t.name}).onError((_, _) {});
      if (turn == _turn && ref.mounted && t != Trouble.nearGone) state = state.copyWith(trouble: () => t);
    } finally {
      await c.close();
      await coming.delete(recursive: true).then((_) {}, onError: (Object _) {});
      if (identical(_guest, c)) _guest = null;
      if (turn == _turn && ref.mounted) state = state.copyWith(stage: LineStage.waiting);
    }
  }

  static final _id = RegExp(r'^[0-9A-Za-z-]{6,60}$');

  /// A plain name of a file that is whole. The other device chose it, so it must not lead anywhere.
  static bool _fine(String name) =>
      RegExp(r'^[0-9A-Za-z][0-9A-Za-z._-]{0,80}$').hasMatch(name) && !name.endsWith('.part') && !name.contains('..');

  /// Takes one photo. Null when it is here already.
  Future<Shot?> _one(NearChannel c, StreamIterator<NearMessage> said, Directory coming) async {
    final head = said.current.head;
    final id = head['id'], files = head['files'], about = head['shot'];
    if (id is! String || files is! List || about is! Map || !_id.hasMatch(id) || files.length > 2000) {
      throw YfTrouble(Trouble.nearFailed, 'no photo');
    }
    final names = files.whereType<String>().toSet();
    final Shot shot;
    try {
      shot = Shot.read('/$id', about.cast<String, Object?>());
    } on Object catch (e) {
      throw YfTrouble(Trouble.nearFailed, 'a photo that says nothing: $e');
    }
    if (names.length != files.length ||
        !names.every(_fine) ||
        !names.contains('recipe.json') ||
        // A page is laid again out of its parts, so its picture may be missing.
        !(names.contains(shot.original) || (shot.original == 'page.jpg' && names.contains('page.json'))) ||
        [shot.raw, shot.film].any((f) => f != null && !names.contains(f))) {
      throw YfTrouble(Trouble.nearFailed, 'files that do not fit');
    }
    final shots = ref.read(shotsProvider.notifier);
    await shots.ready;
    if (shots.now(id) != null) {
      await c.send({'kind': 'have', 'id': id});
      return null;
    }
    await c.send({'kind': 'want', 'id': id});
    final fresh = Directory(p.join(coming.path, id));
    await fresh.create(recursive: true);
    var got = 0;
    for (final name in files.cast<String>()) {
      if (!await said.moveNext()) throw YfTrouble(Trouble.nearGone);
      final h = said.current.head;
      if (said.current.kind != 'file' || h['name'] != name) throw YfTrouble(Trouble.nearFailed, 'another file');
      final size = (h['size'] as num?)?.toInt() ?? 0;
      await takeFile(
        said,
        File(p.join(fresh.path, name)),
        onGot: (n) {
          if (ref.mounted) state = state.copyWith(part: (got + (size == 0 ? 1 : n / size)) / files.length);
        },
      );
      got++;
    }
    final folder = shots.folder(at: shot.taken, id: id);
    await folder.delete();
    await fresh.rename(folder.path);
    final here = Shot.read(
      folder.path,
      {
        ...shot.write(),
        // It is not among the photos of this system yet, and not in its bin.
        'saved': false,
        'gone': null,
        if (!names.contains('view.jpg')) 'seen': 0,
      }..removeWhere((k, _) => const {'waits', 'library'}.contains(k)),
    );
    await shots.add(here);
    await c.send({'kind': 'kept', 'id': id});
    return here;
  }

  /// Closes the line, and the person can choose again.
  Future<void> leave() async {
    _turn++;
    final (h, g) = (_host, _guest);
    _host = _guest = null;
    if (ref.mounted) state = const LineState();
    await g?.close();
    await h?.close();
    if (h != null) await keepAwake(on: false);
  }
}

final lineProvider = NotifierProvider<PhotoLine, LineState>(PhotoLine.new);
