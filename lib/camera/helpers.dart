import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/beside.dart';
import '../core/bridge/api/photo.dart' as rust;
import '../core/closet.dart';
import '../core/darkroom.dart';
import '../core/log.dart';
import '../core/looks.dart';
import '../core/recipe.dart';
import '../core/rust.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/waiting.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';

/// The photo whose lines lie over the picture (`shot`), and how clear they are (`much`).
const linesSetting = Setting<Map<String, Object?>>('lines', {});

/// The last photo over the picture: `off`, `small` in a corner, or `whole`.
const ghostSetting = Setting('ghost', 'off');

/// What helps to find the right place for a photo, on top of the live picture.
class HelpLayer extends ConsumerWidget {
  const HelpLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ghost = ref.setting(ghostSetting), lines = ref.setting(linesSetting);
    final id = lines['shot'];
    final roll = id == null && ghost == 'off' ? const <Shot>[] : ref.watch(rollProvider);
    final from = roll.where((s) => s.id == id).firstOrNull;
    // An instant photo that still comes would be given away.
    final coming = ref.watch(fadingProvider.select((f) => f.keys.join(' '))).split(' ');
    final last = ghost == 'off'
        ? null
        : roll.where((s) => s.seen > 0 && !s.isFilm && !coming.contains(s.id)).firstOrNull;
    if (from == null && last == null) return const SizedBox();
    Widget photo(Shot s, BoxFit fit) => Image.file(
      File(s.viewPath),
      key: ValueKey('${s.id}-${s.seen}'),
      fit: fit,
      cacheWidth: 900,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox(),
    );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, box) => Stack(
            fit: StackFit.expand,
            children: [
              if (last != null && ghost == 'whole') Opacity(opacity: 0.38, child: photo(last, BoxFit.contain)),
              if (last != null && ghost == 'small')
                Positioned(
                  left: 12,
                  top: 12,
                  width: box.maxWidth * 0.3,
                  child: Opacity(
                    opacity: 0.62,
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8)),
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: CameraColours.ink),
                      ),
                      child: AspectRatio(aspectRatio: last.ratio, child: photo(last, BoxFit.cover)),
                    ),
                  ),
                ),
              if (from != null)
                PhotoLines(from, key: ValueKey(from.id), much: ((lines['much'] as num?) ?? 0.8).toDouble()),
            ],
          ),
        ),
      ),
    );
  }
}

/// The edges of a photo, drawn by the engine from its original.
class PhotoLines extends StatefulWidget {
  const PhotoLines(this.shot, {super.key, required this.much});
  final Shot shot;
  final double much;

  @override
  State<PhotoLines> createState() => _PhotoLinesState();
}

class _PhotoLinesState extends State<PhotoLines> {
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    unawaited(_draw());
  }

  Future<void> _draw() async {
    try {
      await Rust.ready();
      final said = await widget.shot.recipe();
      // Only how it was cut and turned counts, not how it looks.
      final plain = Recipe(
        camera: 'none',
        p: const {},
        seed: 1,
        strength: 0,
        rest: {
          for (final k in const ['shape', 'mirror', 'cut'])
            if (said.rest[k] != null) k: said.rest[k],
        },
      );
      final d = await rust.photoLines(d: developOf(widget.shot, plain, longest: 900));
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(d.rgba, d.wide, d.high, ui.PixelFormat.rgba8888, done.complete);
      final i = await done.future;
      if (!mounted) return i.dispose();
      setState(() => _image = i);
    } on Object catch (e) {
      Log.say('lines', e);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: _image == null ? 0 : widget.much,
    duration: pace(context, 240),
    // White on a dark edge, so that they show on a bright wall and at night.
    child: Stack(
      fit: StackFit.expand,
      children: [
        for (final by in const [Offset(1, 1), Offset(-1, 1), Offset(1, -1), Offset(-1, -1)])
          Transform.translate(offset: by * 0.8, child: _drawn(CameraColours.shade)),
        _drawn(CameraColours.ink),
      ],
    ),
  );

  Widget _drawn(Color colour) => RawImage(
    image: _image,
    fit: BoxFit.contain,
    color: colour,
    colorBlendMode: BlendMode.srcIn,
    filterQuality: FilterQuality.medium,
  );
}

/// The line between two looks, with a name on each side.
class BesideLayer extends ConsumerWidget {
  const BesideLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(besideProvider);
    if (!s.open) return const SizedBox();
    final beside = ref.read(besideProvider.notifier);
    // The camera in use, with the second one when there are two on the shot.
    final left = [?ref.watch(chosenProvider)?.name, ?ref.watch(secondProvider)?.camera.name].join(' + ');
    final other = ref.watch(cameraByIdProvider)[s.other];
    return LayoutBuilder(
      builder: (context, box) {
        final x = s.at * box.maxWidth;
        Widget name(String text) => Glass(
          radius: 12,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: YfText(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: YfType.small.copyWith(color: CameraColours.ink),
          ),
        );
        return Stack(
          children: [
            Positioned(
              left: 10,
              top: 10,
              width: box.maxWidth / 2 - 40,
              child: AnimatedOpacity(
                opacity: x > 70 ? 1 : 0,
                duration: pace(context, 160),
                child: Align(alignment: Alignment.topLeft, child: name(left)),
              ),
            ),
            Positioned(
              right: 54,
              top: 10,
              width: box.maxWidth / 2 - 64,
              child: AnimatedOpacity(
                opacity: x < box.maxWidth - 110 ? 1 : 0,
                duration: pace(context, 160),
                child: Align(alignment: Alignment.topRight, child: name(other?.name ?? 'No look')),
              ),
            ),
            Positioned(
              left: x - 26,
              top: 0,
              bottom: 0,
              width: 52,
              child: Semantics(
                slider: true,
                label: YfWords.of('Line between the two looks'),
                value: YfWords.of('${(s.at * 100).round()}%'),
                increasedValue: '${((s.at + 0.1).clamp(0, 1) * 100).round()}%',
                decreasedValue: '${((s.at - 0.1).clamp(0, 1) * 100).round()}%',
                onIncrease: () => beside.to(s.at + 0.1),
                onDecrease: () => beside.to(s.at - 0.1),
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeLeftRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: (d) => beside.to(ref.read(besideProvider).at + d.delta.dx / box.maxWidth),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 2,
                          decoration: const BoxDecoration(
                            color: CameraColours.ink,
                            boxShadow: [BoxShadow(color: CameraColours.shade, blurRadius: 5, spreadRadius: 0.5)],
                          ),
                        ),
                        Container(
                          width: 40,
                          height: 40,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: CameraColours.ink,
                            boxShadow: [BoxShadow(color: CameraColours.shade, blurRadius: 10)],
                          ),
                          child: const Icon(Ph.arrowsHorizontal, size: 20, color: CameraColours.ground),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 4,
              top: 4,
              child: GlassButton(icon: Ph.x, label: 'Stop comparing', size: 44, onTap: beside.close),
            ),
          ],
        );
      },
    );
  }
}
