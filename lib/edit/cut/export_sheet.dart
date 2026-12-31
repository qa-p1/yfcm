import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../../core/bridge/api/cutting.dart' as rust;
import '../../core/errors.dart';
import '../../core/files/places.dart';
import '../../core/film/job_view.dart';
import '../../core/film/jobs.dart';
import '../../core/film/room.dart';
import '../../core/film/writer.dart';
import '../../core/log.dart';
import '../../core/look/pieces.dart';
import 'line.dart' show clock;
import 'live.dart';
import 'work.dart';

/// Films that this system can write, by the names of the engine.
final filmKindsProvider = FutureProvider<List<String>>((ref) => FilmWriter.kinds());

const _kinds = <String, (String, String)>{
  FilmKind.avc: ('H.264', 'Plays everywhere'),
  FilmKind.hevc: ('HEVC', 'Half as large, for devices of the last years'),
  FilmKind.hevc10: ('HEVC, 10 bit', 'Finer colours, for devices of the last years'),
  FilmKind.proRes: ('ProRes', 'Very large, for going on in another program'),
  FilmKind.jpeg: ('Motion JPEG', 'Large. It needs no codec, so it can be cut in any program'),
};
const _gif = 'gif', _live = 'live';

enum _Quality {
  small('Small', 0.5),
  usual('Usual', 1),
  large('Large', 2.2);

  const _Quality(this.label, this.much);
  final String label;
  final double much;
}

Future<void> showFilmExport(BuildContext context, CutState s, {required double at}) =>
    showYfSheet<void>(context, builder: (_) => FilmExport(s, at: at));

/// What kind of file, how large, and what that makes, before anything is written.
class FilmExport extends ConsumerStatefulWidget {
  const FilmExport(this.state, {super.key, required this.at});
  final CutState state;

  /// Where the line stands: the photo of a live photo.
  final double at;

  @override
  ConsumerState<FilmExport> createState() => _FilmExportState();
}

class _FilmExportState extends ConsumerState<FilmExport> {
  String? _kind;
  int _longest = 0;
  double _pace = 0;
  _Quality _quality = _Quality.usual;
  rust.CutSize? _size;
  rust.CutSize? _whole;
  int _asked = 0;
  int? _job;
  bool _busy = false;

  bool get _isGif => _kind == _gif;
  bool get _isLive => _kind == _live;

  double _mbit(rust.CutSize usual) =>
      _quality == _Quality.usual || _isGif ? 0 : usual.bytes * 8 / 1e6 / max(0.1, usual.seconds) * _quality.much;

  /// Asks the engine what it will be.
  Future<void> _ask() async {
    final turn = ++_asked;
    final kind = _isLive ? FilmKind.usual : _kind!;
    final s = widget.state;
    Future<rust.CutSize> size(int longest, double pace, double mbit) =>
        rust.cutSize(folder: s.shot.folder, doc: s.now.write(), kind: kind, longest: longest, pace: pace, mbit: mbit);
    try {
      _whole ??= await size(0, 0, 0);
      final usual = await size(_longest, _pace, 0);
      final now = _quality == _Quality.usual ? usual : await size(_longest, _pace, _mbit(usual));
      if (mounted && turn == _asked) setState(() => _size = now);
    } on Object catch (e) {
      Log.say('size', e);
    }
  }

  void _take(String kind) {
    setState(() {
      final gif = kind == _gif;
      if (gif != _isGif) {
        _longest = gif ? 480 : 0;
        _pace = gif ? 12 : 0;
      }
      _kind = kind;
    });
    unawaited(_ask());
  }

  Future<void> _make() async {
    setState(() => _busy = true);
    final s = widget.state;
    try {
      final ending = _isGif ? 'gif' : await FilmWriter.ending(_isLive ? FilmKind.usual : _kind!);
      final folder = p.join(ref.read(placesProvider).cache.path, 'films', '${DateTime.now().millisecondsSinceEpoch}');
      final to = File(p.join(folder, 'yfcm-${s.shot.id}.$ending'));
      final usual = _size;
      final job = _isLive
          ? await ref.read(liveMakerProvider)(s, to, at: widget.at, longest: min(_longest == 0 ? 1920 : _longest, 1920))
          : await ref
                .read(filmJobsProvider.notifier)
                .start(
                  _isGif ? 'GIF' : 'Film',
                  to,
                  (path) => rust.cutExport(
                    folder: s.shot.folder,
                    doc: s.now.write(),
                    recipe: s.base.write(),
                    to: path,
                    pack: cutPack(
                      kind: _kind!,
                      longest: _longest,
                      pace: _pace,
                      mbit: _quality == _Quality.usual || usual == null
                          ? 0
                          : usual.bytes * 8 / 1e6 / max(0.1, usual.seconds),
                      taken: s.shot.taken,
                      camera: s.recipeOf(0).camera,
                    ),
                  ),
                );
      if (mounted) setState(() => _job = job.id);
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_job case final id?) return JobView(id);
    final c = context.yf;
    final kinds = ref.watch(filmKindsProvider).value;
    if (kinds == null) return const SizedBox(height: 200);
    if (_kind == null) {
      // The usual one stands first.
      _kind = kinds.first;
      unawaited(_ask());
    }
    final own = max(_whole?.wide ?? 0, _whole?.high ?? 0);
    final size = _size;
    final says = _isGif
        ? 'Moves in every chat, without sound'
        : _isLive
        ? 'Three seconds around the picture under the line'
        : _kinds[_kind]?.$2 ?? '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText('Export', style: YfType.heading.copyWith(color: c.ink)),
        const SizedBox(height: 12),
        Chips<String>(
          label: 'File',
          values: {for (final k in kinds) k: _kinds[k]?.$1 ?? k, _gif: 'GIF', _live: 'Live photo'},
          selected: _kind,
          onTap: _take,
        ),
        const SizedBox(height: 8),
        YfText(says, style: YfType.caption.copyWith(color: c.inkSoft)),
        Named(
          label: 'Longest side',
          child: Chips<int>(
            label: 'Longest side',
            values: _isGif
                ? const {320: '320', 480: '480', 640: '640', 800: '800'}
                : {
                    0: 'As filmed',
                    for (final v in const [3840, 2560, 1920, 1280, 720])
                      if (v < own) v: '$v',
                  },
            selected: _longest,
            onTap: (v) {
              setState(() => _longest = v);
              unawaited(_ask());
            },
          ),
        ),
        if (!_isLive)
          Named(
            label: 'Pictures in a second',
            child: Chips<double>(
              label: 'Pictures in a second',
              values: _isGif
                  ? {8: '8', 12: '12', 20: '20', 25: '25'}
                  : {0: 'As filmed', 24: '24', 25: '25', 30: '30', 60: '60'},
              selected: _pace,
              onTap: (v) {
                setState(() => _pace = v);
                unawaited(_ask());
              },
            ),
          ),
        // Their size follows from the kind alone.
        if (!_isGif && !_isLive && _kind != FilmKind.proRes)
          Named(
            label: 'Size of the file',
            child: Chips<_Quality>(
              label: 'Size of the file',
              values: {for (final q in _Quality.values) q: q.label},
              selected: _quality,
              onTap: (v) {
                setState(() => _quality = v);
                unawaited(_ask());
              },
            ),
          ),
        const SizedBox(height: 16),
        Semantics(
          liveRegion: true,
          child: YfText(
            size == null
                ? ' '
                : _isLive
                ? '${size.wide} × ${size.high}, ${clock(min(liveLong, size.seconds))}, about ${bytesWords(size.bytes / max(0.1, size.seconds) * min(liveLong, size.seconds))}'
                : '${size.wide} × ${size.high}, ${clock(size.seconds)}, about ${bytesWords(size.bytes)}',
            style: YfType.strong.copyWith(color: c.ink),
          ),
        ),
        if (_isGif && size != null && _whole != null && size.seconds < _whole!.seconds - 0.2)
          YfText(
            'A GIF holds only the first ${clock(size.seconds)} of this film.',
            style: YfType.caption.copyWith(color: c.inkSoft),
          ),
        const SizedBox(height: 14),
        YfPrimaryButton(label: 'Make it', icon: Ph.filmStrip, busy: _busy, onTap: size == null ? null : _make),
      ],
    );
  }
}
