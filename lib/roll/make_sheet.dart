import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/errors.dart';
import '../core/give.dart';
import '../core/look/pieces.dart';
import '../core/moving.dart';
import '../core/paper.dart';
import '../core/seen.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';
import 'actions.dart';
import 'photo.dart';

/// What can become of photos: they go to another app, as they are or in a shape for it, or something is made of them.
Future<void> openMake(BuildContext context, WidgetRef ref, List<Shot> shots, {required String title}) async {
  final chosen = await showYfSheet<Future<void> Function()>(
    context,
    builder: (sheet) => _Share(
      shots,
      title: title,
      onTool: (t) =>
          () => t.run(context, ref, shots),
    ),
  );
  if (chosen != null && context.mounted) await chosen();
}

/// Only the photo library of phones and the Mac have a sheet of the system for this. The others get their folder.
final bool _sends = !Platform.isLinux && !Platform.isWindows;

class _Share extends ConsumerStatefulWidget {
  const _Share(this.shots, {required this.title, required this.onTool});
  final List<Shot> shots;
  final String title;
  final Future<void> Function() Function(ShotTool) onTool;

  @override
  ConsumerState<_Share> createState() => _ShareState();
}

class _ShareState extends ConsumerState<_Share> {
  late var _w = GiveWish.read(ref.read(settingsProvider).pick(giveSetting));

  /// How many files are made. Null while nothing is.
  int? _done;

  List<Shot> get _shots => widget.shots;

  void _put(GiveWish w) {
    setState(() => _w = w);
    ref.remember(giveSetting, w.write());
  }

  Future<void> _send() async {
    setState(() => _done = 0);
    try {
      final files = await ref
          .read(photoGiverProvider)
          .files(
            _shots,
            _w,
            goOn: (n) {
              if (mounted) setState(() => _done = n);
              // The sheet was pulled away.
              return mounted;
            },
          );
      if (files.isEmpty || !mounted) return;
      await ref.read(sharerProvider)([for (final f in files) f.path]);
      if (mounted) Navigator.pop(context);
    } on Object catch (e) {
      if (mounted) sayTrouble(context, e, or: Trouble.shareFailed);
    } finally {
      if (mounted) setState(() => _done = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final n = _shots.length;
    // Films and pictures that move go as they are.
    final still = [
      for (final s in _shots)
        if (!s.isFilm && !s.moves) s,
    ];
    final spotOf = ref.watch(spotOfProvider);
    final placed = still.any((s) => spotOf(s) != null);
    final originals = still.any(PhotoGiver.hasOriginal);
    final original = _w.original && originals;
    final busy = _done != null;
    final what = still.length == n ? 'photo' : (still.isEmpty && _shots.every((s) => s.isFilm) ? 'film' : 'file');
    final small = MediaQuery.sizeOf(context).height < 700;
    final tools = [
      for (final t in ref.watch(shotToolsProvider))
        if (t.can(_shots)) t,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: YfText(widget.title, style: YfType.heading.copyWith(color: p.ink)),
        ),
        const SizedBox(height: 12),
        AbsorbPointer(
          absorbing: busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Preview(_shots, wish: original ? const GiveWish() : _w, high: small ? 116 : 176),
              if (still.isNotEmpty) ...[
                if (!original) ...[
                  Named(
                    label: 'Shape, nothing is cut off',
                    child: Chips<double>(
                      label: 'Shape',
                      values: giveShapes,
                      selected: _w.shape,
                      onTap: (v) => _put(_w.copyWith(shape: v)),
                    ),
                  ),
                  AnimatedSize(
                    duration: pace(context, 220),
                    curve: YfMotion.curve,
                    alignment: Alignment.topCenter,
                    child: _w.shape == 0
                        ? const SizedBox(width: double.infinity)
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Named(
                                label: 'Around it',
                                child: Chips<String>(
                                  label: 'Around it',
                                  values: const {
                                    'blur': 'Blurred photo',
                                    '#ffffff': 'White',
                                    '#000000': 'Black',
                                    '#f3ead6': 'Cream',
                                  },
                                  selected: _w.around,
                                  onTap: (v) => _put(_w.copyWith(around: v)),
                                ),
                              ),
                              Rail(
                                label: 'Border',
                                value: _w.rim,
                                max: 0.15,
                                says: (v) => '${(v * 100).round()}',
                                onChanged: (v) => _put(_w.copyWith(rim: v)),
                              ),
                            ],
                          ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (originals)
                      SwitchChip(
                        'Without the look',
                        on: _w.original,
                        onTap: (v) => _put(_w.copyWith(original: v)),
                      ),
                    if (!original)
                      SwitchChip(
                        'Small file',
                        on: _w.small,
                        onTap: (v) => _put(_w.copyWith(small: v)),
                      ),
                    SwitchChip(
                      'Camera data',
                      on: _w.data,
                      onTap: (v) => _put(_w.copyWith(data: v)),
                    ),
                    if (placed)
                      SwitchChip(
                        'Place',
                        on: _w.place,
                        onTap: (v) => _put(_w.copyWith(place: v)),
                      ),
                  ],
                ),
              ],
              if (still.length < n && _shots.any((s) => s.isFilm))
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: YfText(
                    'A film goes as it is, with what is written in it.',
                    style: YfType.caption.copyWith(color: p.inkSoft),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        YfPrimaryButton(
          label: busy && n > 1
              ? '${_done! + 1} of $n'
              : '${_sends ? 'Send' : 'Show'} ${n == 1 ? 'the ${_sends ? what : 'file'}' : '$n ${_sends ? '${what}s' : 'files'}'}',
          icon: _sends ? Ph.export : Ph.folderOpen,
          busy: busy,
          onTap: busy ? null : () => unawaited(_send()),
        ),
        if (tools.isNotEmpty) const SizedBox(height: 10),
        for (final t in tools)
          YfRow(
            icon: t.icon,
            title: t.name,
            detail: t.says,
            onTap: busy ? null : () => Navigator.pop(context, widget.onTool(t)),
          ),
      ],
    );
  }
}

/// How the first photo will look in another app, with the others behind it.
class _Preview extends StatelessWidget {
  const _Preview(this.shots, {required this.wish, required this.high});
  final List<Shot> shots;
  final GiveWish wish;
  final double high;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final s = shots.first;
    final shaped = wish.shape > 0 && !s.isFilm && !s.moves;
    final ratio = shaped ? wish.shape : s.ratio;
    final longer = ratio > 1 ? high * ratio : high;
    final sheets = shots.length.clamp(1, 3);
    return Semantics(
      image: true,
      label: YfWords.of(shots.length == 1 ? 'How it will look' : 'How the first one will look'),
      child: SizedBox(
        height: high + 8,
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                for (var i = sheets - 1; i > 0; i--)
                  AnimatedContainer(
                    duration: pace(context, 260),
                    curve: YfMotion.curve,
                    margin: EdgeInsets.only(left: i * 14, bottom: i * 8),
                    width: high * ratio,
                    height: high,
                    decoration: BoxDecoration(
                      color: Color.lerp(p.raised, p.line, i / 3),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.surface, width: 1.5),
                    ),
                  ),
                AnimatedContainer(
                  duration: pace(context, 260),
                  curve: YfMotion.curve,
                  width: high * ratio,
                  height: high,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: shaped && wish.around != 'blur' ? Paper.read(wish.around) : p.raised,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.line, width: 0.5),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (shaped && wish.around == 'blur')
                        ImageFiltered(
                          imageFilter: ImageFilter.blur(sigmaX: 14, sigmaY: 14, tileMode: TileMode.clamp),
                          child: SmallPhoto(s, size: high),
                        ),
                      Padding(
                        padding: EdgeInsets.all(shaped ? wish.rim * longer : 0),
                        child: Center(
                          child: AspectRatio(
                            aspectRatio: s.ratio,
                            child: SmallPhoto(s, size: high * 1.4),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
