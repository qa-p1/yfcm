import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/many.dart' as rust;
import '../core/bridge/api/page.dart' as rust;
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/files/places.dart';
import '../core/files/share.dart';
import '../core/files/whole.dart';
import '../core/moving.dart';
import '../core/rust.dart';
import '../core/shots.dart';

/// Small shows of what a camera did to a photo.
enum ShowKind {
  slide('Before and after', 'before-and-after'),
  grow('The look goes on', 'the-look-goes-on');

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
  await (kind == ShowKind.slide ? rust.beforeAfter(d: d, to: part) : rust.makingOf(d: d, to: part));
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
    final c = context.yf;
    final f = _file;
    final ratio = widget.shot.ratio;
    final high = MediaQuery.sizeOf(context).height * 0.5;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Text(widget.kind.word, style: YfType.heading.copyWith(color: c.ink)),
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
          Text(
            '${t.what} ${t.out}',
            textAlign: TextAlign.center,
            style: YfType.body.copyWith(color: c.inkSoft),
          ),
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
    );
  }
}

/// A wiggle or a page that moves as a film, where this device can write one.
Future<void> shareFilm(BuildContext context, WidgetRef ref, Shot shot, WriteFilm write) async {
  final cache = ref.read(placesProvider).cache.path;
  final some = Directory(p.join(cache, 'film-${shot.id}'));
  try {
    await Rust.ready();
    final pace = ((shot.rest['pace'] as num?) ?? 8).toDouble();
    final frames = shot.isPage
        ? await rust.pageFrames(
            page: await shot.pageFile.readAsString(),
            folder: shot.folder,
            wide: shot.ratio >= 1 ? 1920 : (1920 * shot.ratio).round(),
            to: some.path,
          )
        : await rust.movingFrames(d: developOf(shot, await shot.recipe(), longest: 1920), folder: some.path);
    // A film that is over in a second goes round a few times.
    final often = (3 * pace / frames.length).ceil().clamp(1, 20);
    final to = p.join(cache, 'shows', 'yfcm-${shot.id}.mp4');
    await Directory(p.dirname(to)).create(recursive: true);
    final film = await write([for (var i = 0; i < often; i++) ...frames], pace: pace, to: to);
    await shareFiles([film.path]);
  } on Object catch (e) {
    final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.shareFailed, e).trouble;
    if (context.mounted) showYfToast(context, '${t.what} ${t.out}');
  } finally {
    if (some.existsSync()) await some.delete(recursive: true).then((_) {}, onError: (Object _) {});
  }
}
