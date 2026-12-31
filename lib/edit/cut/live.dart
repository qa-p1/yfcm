import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/bridge/api/cutting.dart' as rust;
import '../../core/errors.dart';
import '../../core/film/cut.dart';
import '../../core/film/jobs.dart';
import '../../core/film/room.dart';
import 'work.dart';

/// A live photo is so long, and its photo stands in the middle.
const liveLong = 3.0;

/// The part of a cut film from one moment to another, as a cut of its own.
Cut partOf(Cut cut, double from, double to) {
  var c = cut;
  // Behind first, so that the times before it stay.
  for (final (t, behind) in [(to, true), (from, false)]) {
    if (rust.cutSplit(doc: c.write(), t: t) case final split?) c = Cut.read(split);
    final spans = rust.cutLine(doc: c.write()).spans;
    final keep = {
      for (final s in spans)
        if (behind ? s.begins + s.lead < t - 0.03 : s.begins + s.long > t + 0.03) s.piece,
    };
    if (keep.isEmpty) continue;
    c = c.withPieces([
      for (final (i, e) in c.pieces.indexed)
        if (keep.contains(i)) e,
    ]);
  }
  if (from > 0.03) c = c.withPiece(0, (e) => e.withJoin(const (kind: JoinKind.cut, long: 0.5)));
  return c
      .withEnd(
        open: from > 0.03 ? const (kind: JoinKind.cut, long: 0.5) : null,
        close: const (kind: JoinKind.cut, long: 0.5),
      )
      .withMusic([
        for (final m in c.music)
          if (m.at < to) m.at >= from ? m.put('at', m.at - from) : m.put('at', 0.0).put('from', m.from + from - m.at),
      ]);
}

/// Two files that belong together for an iPhone. Others get one file.
bool get _two => Platform.isIOS || Platform.isMacOS;

/// Begins to make a live photo of the moments around `at`.
Future<FilmJob> makeLive(Ref ref, CutState s, File to, {required double at, required int longest}) async {
  final long = rust.cutLine(doc: s.now.write()).long;
  final from = (at - liveLong / 2).clamp(0.0, max(0.0, long - liveLong)).toDouble();
  final cut = partOf(s.now, from, min(long, from + liveLong));
  final id = _uuid();
  final film = File('${p.withoutExtension(to.path)}.film${p.extension(to.path) == '.mp4' ? '.mp4' : '.mov'}');
  final still = at - from;
  return ref
      .read(filmJobsProvider.notifier)
      .start(
        'Live photo',
        film,
        (path) => rust.cutExport(
          folder: s.shot.folder,
          doc: cut.write(),
          recipe: s.base.write(),
          to: path,
          pack: cutPack(longest: longest, taken: s.shot.taken, liveId: id, liveStill: still),
        ),
        finish: (film) async {
          final photo = File('${film.path}.jpg');
          final t = s.shot.taken;
          String two(int n) => '$n'.padLeft(2, '0');
          await rust.cutView(
            folder: s.shot.folder,
            doc: cut.write(),
            recipe: s.base.write(),
            t: still,
            longest: longest,
            to: photo.path,
            quality: 95,
            taken: '${t.year}:${two(t.month)}:${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}',
          );
          final ready = File('${p.withoutExtension(to.path)}.jpg');
          if (_two) {
            final ok = await const MethodChannel('yfcm/film')
                .invokeMethod<bool>('markLive', {'photo': photo.path, 'to': ready.path, 'id': id});
            if (ok != true) throw YfTrouble(Trouble.exportFailed, 'mark');
            await photo.delete();
            return (ready, film);
          }
          await rust.aliveJoin(photo: photo.path, film: film.path, still: still, to: ready.path);
          await photo.delete();
          await film.delete();
          return (ready, null);
        },
      );
}

String _uuid() {
  final r = Random.secure();
  final b = [for (var i = 0; i < 16; i++) r.nextInt(256)];
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = [for (final v in b) v.toRadixString(16).padLeft(2, '0')].join().toUpperCase();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

final liveMakerProvider = Provider(
  (ref) =>
      (CutState s, File to, {required double at, required int longest}) =>
          makeLive(ref, s, to, at: at, longest: longest),
);
