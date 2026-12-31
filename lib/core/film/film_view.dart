import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../errors.dart';
import '../live.dart' show LiveView;
import '../log.dart';
import '../paper.dart';
import '../shots.dart';
import '../widgets/glass.dart';
import 'player.dart';
import 'room.dart';

/// A film of the roll in its place on a page: a picture with a button, and after a tap it plays with its look, its cut and
/// its sound. Nothing is opened before.
class FilmView extends ConsumerStatefulWidget {
  const FilmView(this.shot, {super.key, required this.still});
  final Shot shot;

  /// What stands there until it plays.
  final Widget still;

  @override
  ConsumerState<FilmView> createState() => _FilmViewState();
}

class _FilmViewState extends ConsumerState<FilmView> {
  CutPlayer? _player;
  bool _busy = false;
  bool _strange = false;
  AppLifecycleListener? _life;

  @override
  void didUpdateWidget(FilmView old) {
    super.didUpdateWidget(old);
    // It was cut in the meantime.
    if (old.shot.seen != widget.shot.seen || old.shot.rest['cooked'] != widget.shot.rest['cooked']) _close();
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  void _close() {
    _life?.dispose();
    _life = null;
    final p = _player;
    _player = null;
    p?.dispose();
  }

  Future<void> _start(Size box) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final make = ref.read(cutPlayerProvider);
      final size = CutPlayer.sizeFor(box, MediaQuery.devicePixelRatioOf(context));
      final (cut, base) = await ref.read(filmRoomProvider).playing(widget.shot);
      if (!mounted) return;
      _life = AppLifecycleListener(onHide: () => _player?.pause());
      _player = make(folder: widget.shot.folder, base: base)
        ..show(cut, size)
        ..play();
    } on Object catch (e) {
      Log.say('play', e);
      _strange = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final player = _player;
      if (_strange) return _words(context, box);
      if (player == null) {
        return Stack(
          fit: StackFit.expand,
          children: [
            widget.still,
            Center(child: _button(context, 'Play', PhFill.play, _busy ? null : () => unawaited(_start(box.biggest)))),
          ],
        );
      }
      return ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          if (player.trouble != null) return _words(context, box);
          return Stack(
            fit: StackFit.expand,
            children: [
              // Until its first picture is there.
              if (player.picture == null || player.long == 0) widget.still else LiveView(player.picture!),
              if (player.long > 0) Positioned(left: 8, right: 8, bottom: 8, child: _bar(context, player)),
            ],
          );
        },
      );
    },
  );

  Widget _words(BuildContext context, BoxConstraints box) => Stack(
    fit: StackFit.expand,
    children: [
      widget.still,
      Center(
        child: Glass(
          padding: const EdgeInsets.all(14),
          child: YfText(
            Trouble.filmStrange.what,
            textAlign: TextAlign.center,
            style: YfType.body.copyWith(color: context.yf.ink),
          ),
        ),
      ),
    ],
  );

  Widget _button(BuildContext context, String label, IconData icon, VoidCallback? onTap) =>
      GlassButton(icon: icon, label: label, size: 64, onTap: onTap);

  /// Its time as a line that a finger moves, and a button to stand still.
  Widget _bar(BuildContext context, CutPlayer player) => Row(
    children: [
      GlassButton(
        icon: player.playing ? PhFill.pause : PhFill.play,
        label: player.playing ? 'Stand still' : 'Play on',
        size: 44,
        onTap: player.toggle,
      ),
      Expanded(
        child: Semantics(
          slider: true,
          label: YfWords.of('Moment of the film'),
          value: YfWords.of('${player.at.round()} of ${player.long.round()} seconds'),
          increasedValue: 'a second later',
          decreasedValue: 'a second earlier',
          onIncrease: () => player.seek(player.at + 1),
          onDecrease: () => player.seek(player.at - 1),
          child: LayoutBuilder(
            builder: (context, box) {
              void to(double x) => player.seek((x - 14) / (box.maxWidth - 28) * player.long);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onHorizontalDragStart: (d) {
                  player.pause();
                  to(d.localPosition.dx);
                },
                onHorizontalDragUpdate: (d) => to(d.localPosition.dx),
                onTapUp: (d) => to(d.localPosition.dx),
                child: SizedBox(height: 44, child: CustomPaint(painter: _Time(player.at / player.long))),
              );
            },
          ),
        ),
      ),
    ],
  );
}

class _Time extends CustomPainter {
  const _Time(this.part);
  final double part;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2, wide = size.width - 28;
    final x = 14 + wide * part.clamp(0, 1);
    final line = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(14, y), Offset(14 + wide, y), line..color = Paper.black.withValues(alpha: 0.35))
      ..drawLine(Offset(14, y), Offset(14 + wide, y), line..color = Paper.white.withValues(alpha: 0.4))
      ..drawLine(Offset(14, y), Offset(x, y), line..color = Paper.white)
      ..drawCircle(Offset(x, y), 7, Paint()..color = Paper.white);
  }

  @override
  bool shouldRepaint(_Time old) => old.part != part;
}
