import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/darkroom.dart';
import '../core/film/film_view.dart';
import '../core/film/plays.dart';
import '../core/moving.dart';
import '../core/shots.dart';
import '../core/widgets/film_view.dart';
import '../core/widgets/glass.dart';

extension Spoken on Shot {
  /// For screen readers.
  String get spoken => '${isFilm ? 'Film' : 'Photo'}${camera == 'none' ? '' : ' with $camera'}';
}

/// The small picture of a shot in a grid or strip.
class SmallPhoto extends StatelessWidget {
  const SmallPhoto(this.shot, {super.key, this.size = 120, this.fit = BoxFit.cover});
  final Shot shot;
  final double size;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return ColoredBox(
      color: p.raised,
      child: shot.seen == 0
          ? Center(
              child: Icon(Ph.hourglassMedium, size: 20, color: p.inkFaint, semanticLabel: 'Being developed'),
            )
          : Image.file(
              File(shot.viewPath),
              key: ValueKey('${shot.id}-${shot.seen}'),
              cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
              fit: fit,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => Center(child: Icon(Ph.imageBroken, size: 20, color: p.inkFaint)),
            ),
    );
  }
}

/// One shot, large. Two fingers or two taps bring it closer, and then the full size is developed.
class LargePhoto extends ConsumerStatefulWidget {
  const LargePhoto(this.shot, {super.key, required this.onZoom, required this.onTap, required this.onPinchOut});
  final Shot shot;

  /// Whether it is closer than usual, so that the pages stay still.
  final ValueChanged<bool> onZoom;
  final VoidCallback onTap;

  /// Two fingers made it smaller than the page.
  final VoidCallback onPinchOut;

  @override
  ConsumerState<LargePhoto> createState() => _LargePhotoState();
}

class _LargePhotoState extends ConsumerState<LargePhoto> with SingleTickerProviderStateMixin {
  final _at = TransformationController();
  late final _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 280));
  Animation<Matrix4>? _way;
  Offset _tap = Offset.zero;
  bool _close = false;
  File? _full;

  @override
  void initState() {
    super.initState();
    _move.addListener(() => _at.value = _way!.value);
    _at.addListener(_look);
  }

  @override
  void didUpdateWidget(LargePhoto old) {
    super.didUpdateWidget(old);
    if (old.shot.seen != widget.shot.seen) _full = null;
  }

  @override
  void dispose() {
    _move.dispose();
    _at.dispose();
    super.dispose();
  }

  void _look() {
    final close = _at.value.getMaxScaleOnAxis() > 1.02;
    if (close == _close) return;
    _close = close;
    widget.onZoom(close);
    if (close && _full == null && !widget.shot.moves && !widget.shot.isFilm) _develop();
  }

  Future<void> _develop() async {
    final shot = widget.shot;
    try {
      final f = await ref.read(darkroomProvider.notifier).finished(shot);
      if (!mounted) return;
      await precacheImage(FileImage(f), context);
      if (mounted && widget.shot.seen == shot.seen) setState(() => _full = f);
    } on Object {
      // The smaller one stays. The darkroom wrote down why.
    }
  }

  void _twice() {
    final near = _at.value.getMaxScaleOnAxis() > 1.02;
    final to = near
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(-_tap.dx * 1.6, -_tap.dy * 1.6, 0, 1)
            ..scaleByDouble(2.6, 2.6, 2.6, 1));
    if (context.yfCalm) {
      _at.value = to;
      return;
    }
    _way = Matrix4Tween(begin: _at.value, end: to).animate(CurvedAnimation(parent: _move, curve: YfMotion.curve));
    _move.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final shot = widget.shot;
    return Semantics(
      image: true,
      label: YfWords.of(shot.spoken),
      child: GestureDetector(
        onTap: widget.onTap,
        onDoubleTapDown: shot.isFilm ? null : (d) => _tap = d.localPosition,
        // A film would wait a moment for the second tap before it plays.
        onDoubleTap: shot.isFilm ? null : _twice,
        onLongPressStart: !shot.lives
            ? null
            : (_) {
                unawaited(HapticFeedback.mediumImpact());
                unawaited(ref.read(filmPlayProvider(shot.id).notifier).once());
              },
        onLongPressEnd: !shot.lives ? null : (_) => unawaited(ref.read(filmPlayProvider(shot.id).notifier).stop()),
        child: ExcludeSemantics(
          child: InteractiveViewer(
            transformationController: _at,
            minScale: 0.5,
            maxScale: 12,
            panEnabled: _close,
            onInteractionUpdate: (d) {
              if (d.pointerCount > 1 && !_close && d.scale < 0.72) widget.onPinchOut();
            },
            onInteractionEnd: (_) {
              if (_at.value.getMaxScaleOnAxis() < 1) _at.value = Matrix4.identity();
            },
            child: Center(
              child: AspectRatio(
                aspectRatio: shot.ratio,
                child: Hero(
                  tag: 'shot-${shot.id}',
                  child: AnimatedSwitcher(
                    duration: pace(context, 160),
                    child: shot.isFilm
                        ? shot.asFilmed
                              ? FilmPicture(shot, still: SmallPhoto(shot, size: 720, fit: BoxFit.contain))
                              : FilmView(shot, still: SmallPhoto(shot, size: 720, fit: BoxFit.contain))
                        : shot.lives && _full == null
                        ? MomentPicture(shot, still: SmallPhoto(shot, size: 720, fit: BoxFit.contain))
                        : _full == null
                        ? (shot.moves && shot.seen > 0
                              ? _Moving(shot)
                              : SmallPhoto(shot, size: 720, fit: BoxFit.contain))
                        : Image.file(
                            _full!,
                            key: ValueKey(_full!.path),
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Views from side to side, or a page whose photos move. With reduced motion it stands still.
class _Moving extends StatelessWidget {
  const _Moving(this.shot);
  final Shot shot;

  @override
  Widget build(BuildContext context) => context.yfCalm
      ? SmallPhoto(shot, size: 720, fit: BoxFit.contain)
      : Image.file(
          File(shot.movingPath),
          key: ValueKey('${shot.id}-${shot.seen}-moves'),
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => SmallPhoto(shot, size: 720, fit: BoxFit.contain),
        );
}
