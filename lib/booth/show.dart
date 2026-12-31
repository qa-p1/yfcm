import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/cutting.dart' as cut show pageExport, showExport;
import '../core/bridge/api/depth.dart' as deep;
import '../core/bridge/api/many.dart' as rust;
import '../core/bridge/api/photo.dart' as photo;
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/files/places.dart';
import '../core/files/share.dart';
import '../core/files/whole.dart';
import '../core/film/job_view.dart';
import '../core/film/jobs.dart';
import '../core/film/room.dart';
import '../core/film/writer.dart';
import '../core/log.dart';
import '../core/moving.dart';
import '../core/rust.dart';
import '../core/shots.dart';

/// Small shows of what a camera did to a photo.
enum ShowKind {
  slide('Before and after', 'before-and-after'),
  grow('The look goes on', 'the-look-goes-on'),
  side('A step to the side', 'a-step-aside');

  const ShowKind(this.word, this.file);
  final String word;
  final String file;
}

const _longest = 900;

/// Writes the GIF, or finds the one that was made for this photo already.
Future<File> makeShow(WidgetRef ref, Shot shot, ShowKind kind) async {
  final to = File(
    p.join(
      ref.read(placesProvider).cache.path,
      'shows',
      '${shot.id}-${shot.seen}-${shot.rest['cooked'] ?? 0}',
      'yfcm-${shot.id}-${kind.file}.gif',
    ),
  );
  if (to.existsSync()) return to;
  await to.parent.create(recursive: true);
  await Rust.ready();
  final d = developOf(shot, await shot.recipe(), longest: _longest);
  final part = '${to.path}.part';
  await switch (kind) {
    ShowKind.slide => rust.beforeAfter(d: d, to: part),
    ShowKind.grow => rust.makingOf(d: d, to: part),
    ShowKind.side => deep.depthMoving(d: d, kind: 'side', much: 0.6, to: part),
  };
  return File(part).rename(to.path);
}

/// Shows it while it moves, and then it goes where the person wants.
Future<void> openShow(BuildContext context, Shot shot, ShowKind kind) =>
    showYfSheet<void>(context, builder: (_) => _Show(shot, kind));

class _Show extends ConsumerStatefulWidget {
  const _Show(this.shot, this.kind);
  final Shot shot;
  final ShowKind kind;

  @override
  ConsumerState<_Show> createState() => _ShowState();
}

class _ShowState extends ConsumerState<_Show> {
  File? _file;
  Trouble? _trouble;
  bool _kept = false;

  /// As a film, or as a GIF for places that take none.
  bool _film = true;
  int? _job;

  /// The film is written anew in a larger size: a GIF has few colours.
  Future<void> _makeFilm() async {
    setState(() => _trouble = null);
    try {
      final shot = widget.shot;
      final d = developOf(shot, await shot.recipe(), longest: 1440);
      if (widget.kind == ShowKind.side) return await _aside(d);
      final to = File(
        p.join(
          ref.read(placesProvider).cache.path,
          'films',
          '${DateTime.now().millisecondsSinceEpoch}',
          'yfcm-${shot.id}-${widget.kind.file}.${await FilmWriter.ending()}',
        ),
      );
      final job = await ref
          .read(filmJobsProvider.notifier)
          .start(
            'Film',
            to,
            (path) => cut.showExport(
              kind: widget.kind.name,
              d: d,
              to: path,
              pack: cutPack(taken: shot.taken, camera: shot.camera),
            ),
          );
      if (mounted) setState(() => _job = job.id);
    } on YfTrouble catch (e) {
      if (mounted) setState(() => _trouble = e.trouble);
    }
  }

  /// Two seconds there and back, twice, and it begins anew without a jump.
  Future<void> _aside(photo.Develop d) async {
    final at = p.join(ref.read(placesProvider).cache.path, 'films', '${DateTime.now().millisecondsSinceEpoch}');
    setState(() => _writing = true);
    try {
      final one = await deep.depthFrames(d: d, kind: 'side', much: 0.6, count: 48, folder: p.join(at, 'frames'));
      final f = await writeFilm(
        [...one, ...one],
        pace: 24,
        to: p.join(at, 'yfcm-${widget.shot.id}-${widget.kind.file}.mov'),
      );
      if (mounted) await shareFiles([f.path]);
    } on Object catch (e) {
      Log.say('aside', e);
      if (mounted) setState(() => _trouble = isFull(e) ? Trouble.diskFull : Trouble.exportFailed);
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  bool _writing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_make());
  }

  Future<void> _make() async {
    try {
      final f = await makeShow(ref, widget.shot, widget.kind);
      if (mounted) setState(() => _file = f);
    } on Object catch (e) {
      final t = e is YfTrouble ? e.trouble : YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.shareFailed, e).trouble;
      if (mounted) setState(() => _trouble = t);
    }
  }

  Future<void> _do(Future<void> Function(File f) what) async {
    try {
      await what(_file!);
    } on YfTrouble catch (e) {
      if (mounted) setState(() => _trouble = e.trouble);
    } on Object catch (e) {
      final t = YfTrouble(Trouble.saveFailed, e).trouble;
      if (mounted) setState(() => _trouble = t);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_job case final id?) return JobView(id);
    final c = context.yf;
    final f = _file;
    final ratio = widget.shot.ratio;
    final high = MediaQuery.sizeOf(context).height * 0.5;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        YfText(widget.kind.word, style: YfType.heading.copyWith(color: c.ink)),
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: high),
            child: AspectRatio(
              aspectRatio: ratio,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: ColoredBox(
                  color: c.raised,
                  child: f != null
                      ? Image.file(f, fit: BoxFit.contain, gaplessPlayback: true, semanticLabel: widget.kind.word)
                      : _trouble != null
                      ? Icon(Ph.imageBroken, size: 28, color: c.inkFaint)
                      : Center(
                          child: CircularProgressIndicator(color: c.accent, semanticsLabel: 'Being made'),
                        ),
                ),
              ),
            ),
          ),
        ),
        if (_trouble case final t?)
          YfText(
            '${t.what} ${t.out}',
            textAlign: TextAlign.center,
            style: YfType.body.copyWith(color: c.inkSoft),
          ),
        YfSegmented<bool>(
          values: const [true, false],
          labels: const ['Film', 'GIF'],
          value: _film,
          onChanged: (v) => setState(() => _film = v),
        ),
        if (_film)
          YfPrimaryButton(
            label: _writing ? 'Making the film' : 'Make the film',
            icon: Ph.filmStrip,
            onTap: _writing ? null : () => unawaited(_makeFilm()),
          )
        else ...[
          YfPrimaryButton(
            label: 'Share',
            icon: Ph.export,
            onTap: f == null ? null : () => unawaited(_do((f) => shareFiles([f.path]))),
          ),
          YfQuietButton(
            label: _kept ? 'It is with your photos' : 'Put it with your photos',
            onTap: f == null || _kept
                ? null
                : () => unawaited(
                    _do((f) async {
                      await ref.read(handOverProvider)(f, p.basename(f.path));
                      if (mounted) setState(() => _kept = true);
                    }),
                  ),
          ),
        ],
      ],
    );
  }
}

/// A wiggle or a page that moves as a film. How far it is stands in a sheet, and it goes on without it.
Future<void> shareFilm(BuildContext context, WidgetRef ref, Shot shot) async {
  final cache = ref.read(placesProvider).cache.path;
  final folder = p.join(cache, 'films', '${DateTime.now().millisecondsSinceEpoch}');
  try {
    final room = ref.read(filmRoomProvider), jobs = ref.read(filmJobsProvider.notifier);
    final to = File(p.join(folder, 'yfcm-${shot.id}.${await FilmWriter.ending()}'));
    final FilmJob job;
    if (shot.isPage) {
      job = await jobs.start('Film', to, (to) => room.exportPage(shot, to));
    } else {
      await Rust.ready();
      final some = Directory(p.join(folder, 'views'));
      final frames = await rust.movingFrames(d: developOf(shot, await shot.recipe(), longest: 1920), folder: some.path);
      // A page with one window, in which the views are shown there and back.
      final page = jsonEncode({
        'ratio': shot.ratio,
        'ground': {'paper': 0.0},
        'cells': [
          {
            'files': [for (final f in frames) p.basename(f)],
          },
        ],
      });
      job = await jobs.start(
        'Film',
        to,
        (to) => cut.pageExport(
          page: page,
          folder: some.path,
          to: to,
          pace: ((shot.rest['pace'] as num?) ?? 8).toDouble(),
          round: true,
          pack: cutPack(longest: 1920, taken: shot.taken, camera: shot.camera),
        ),
        finish: (film) async {
          await some.delete(recursive: true);
          return (film, null);
        },
      );
    }
    if (context.mounted) await showJob(context, job.id);
  } on Object catch (e) {
    final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.exportFailed, e).trouble;
    if (context.mounted) showYfToast(context, '${t.what} ${t.out}');
  }
}
