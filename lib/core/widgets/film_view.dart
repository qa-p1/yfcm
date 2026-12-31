import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../film/choices.dart' show clockWords;
import '../film/plays.dart';
import '../shots.dart';
import 'glass.dart';

/// The picture of a film: the one that stands for it until it plays, then the film. A tap on the button plays it.
class FilmPicture extends ConsumerWidget {
  const FilmPicture(this.shot, {super.key, required this.still});
  final Shot shot;

  /// What is seen before it plays.
  final Widget still;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(filmPlayProvider(shot.id));
    final p = context.yf;
    final moves = now.player != null && (now.now.on || now.now.at > 0);
    return Stack(
      alignment: Alignment.center,
      fit: StackFit.expand,
      children: [
        still,
        if (moves) now.player!.view,
        if (now.trouble case final t?)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(YfSpace.l),
              child: Glass(
                padding: const EdgeInsets.all(YfSpace.m),
                child: YfText(
                  '${t.what} ${t.out}',
                  textAlign: TextAlign.center,
                  style: YfType.caption.copyWith(color: p.ink),
                ),
              ),
            ),
          )
        else
          Center(
            child: IgnorePointer(
              ignoring: now.now.on,
              child: AnimatedOpacity(
                duration: pace(context, 180),
                opacity: now.now.on ? 0 : 1,
                child: Tap(
                  label: 'Play',
                  tip: false,
                  onTap: () => unawaited(ref.read(filmPlayProvider(shot.id).notifier).toggle()),
                  child: SizedBox.square(
                    dimension: 72,
                    child: Glass(
                      radius: 36,
                      child: Center(
                        child: now.busy
                            ? SizedBox.square(
                                dimension: 26,
                                child: CircularProgressIndicator(strokeWidth: 2.5, color: p.ink),
                              )
                            : Icon(PhFill.play, size: 30, color: p.ink),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Under a film: play, a line to pull, the time, the sound, and for a film with many pictures the part that is slow.
class FilmBar extends ConsumerWidget {
  const FilmBar(this.shot, {super.key});
  final Shot shot;

  /// From here on there are enough pictures to show them slowly.
  static bool canSlow(Shot s) => ((s.rest['fps'] as num?) ?? 0) >= 48 && s.rest['lapse'] == null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(filmPlayProvider(shot.id));
    final play = ref.read(filmPlayProvider(shot.id).notifier);
    final p = context.yf;
    final long = now.now.seconds > 0 ? now.now.seconds : shot.filmSeconds;
    final part = long <= 0 ? 0.0 : (now.now.at / long).clamp(0.0, 1.0);
    final style = YfType.numberSmall.copyWith(color: p.ink, fontSize: 13);
    return Glass(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _Icon(
                icon: now.now.on ? PhFill.pause : PhFill.play,
                label: now.now.on ? 'Pause' : 'Play',
                onTap: () => unawaited(play.toggle()),
              ),
              YfText(clockWords(now.now.at), style: style),
              const SizedBox(width: 8),
              Expanded(
                child: FilmLine(
                  part: part,
                  says: (v) => '${clockWords(v * long)} of ${clockWords(long)}',
                  onChanged: (v) => unawaited(play.seek(v)),
                ),
              ),
              const SizedBox(width: 8),
              YfText(clockWords(long), style: style.copyWith(color: p.inkSoft)),
              _Icon(
                icon: now.quiet ? Ph.speakerSlash : Ph.speakerHigh,
                label: now.quiet ? 'Sound on' : 'Sound off',
                onTap: () => unawaited(play.quiet(on: !now.quiet)),
              ),
            ],
          ),
          if (canSlow(shot)) _SlowBar(shot),
        ],
      ),
    );
  }
}

class _Icon extends StatelessWidget {
  const _Icon({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    label: label,
    onTap: onTap,
    child: SizedBox.square(dimension: 44, child: Icon(icon, size: 19, color: context.yf.ink)),
  );
}

/// Where the film stands. A finger pulls it, and arrows do too.
class FilmLine extends StatelessWidget {
  const FilmLine({super.key, required this.part, required this.says, required this.onChanged});
  final double part;
  final String Function(double) says;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      void to(Offset at) => onChanged((at.dx / box.maxWidth).clamp(0.0, 1.0));
      return Semantics(
        slider: true,
        label: YfWords.of('Place in the film'),
        value: YfWords.of(says(part)),
        increasedValue: says(min(1, part + 0.05)),
        decreasedValue: says(max(0, part - 0.05)),
        onIncrease: () => onChanged(min(1, part + 0.05)),
        onDecrease: () => onChanged(max(0, part - 0.05)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => to(d.localPosition),
          onHorizontalDragUpdate: (d) => to(d.localPosition),
          child: SizedBox(
            height: 44,
            child: CustomPaint(painter: _LinePainter(part, context.yf.ink, context.yf.ink.withValues(alpha: 0.25))),
          ),
        ),
      );
    },
  );
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.part, this.ink, this.rest);
  final double part;
  final Color ink;
  final Color rest;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2, x = size.width * part;
    final line = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(Offset(2, y), Offset(size.width - 2, y), line..color = rest)
      ..drawLine(Offset(2, y), Offset(max(2, x), y), line..color = ink)
      ..drawCircle(Offset(x.clamp(6, max(6, size.width - 6)), y), 7, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.part != part || old.ink != ink;
}

/// Which part of a film is slow, and how slow. The film itself is not changed.
class _SlowBar extends ConsumerStatefulWidget {
  const _SlowBar(this.shot);
  final Shot shot;

  @override
  ConsumerState<_SlowBar> createState() => _SlowBarState();
}

class _SlowBarState extends ConsumerState<_SlowBar> {
  /// While a finger pulls, before it is kept.
  Slow? _now;
  int _hand = 0;

  double get _long => max(0.1, widget.shot.filmSeconds);

  /// As slow as the pictures allow without a jerk.
  List<int> get _times {
    final fps = (widget.shot.rest['fps'] as num).toDouble();
    return [
      1,
      for (final t in const [2, 4, 8])
        if (fps / t >= 23) t,
    ];
  }

  Slow _slow(double times) {
    final s = widget.shot.slow;
    return s == null ? (from: _long * 0.25, to: _long * 0.75, times: times) : (from: s.from, to: s.to, times: times);
  }

  void _put(Slow? s, {required bool keep}) {
    setState(() => _now = keep ? null : s);
    unawaited(ref.read(filmPlayProvider(widget.shot.id).notifier).slow(s, keep: keep));
  }

  void _pull(double x, double wide, {bool first = false}) {
    final s = _now ?? widget.shot.slow;
    if (s == null) return;
    final at = (x / wide).clamp(0.0, 1.0) * _long;
    if (first) _hand = (at - s.from).abs() < (at - s.to).abs() ? 0 : 1;
    const least = 0.2;
    final next = _hand == 0
        ? (from: min(at, s.to - least).clamp(0.0, _long), to: s.to, times: s.times)
        : (from: s.from, to: max(at, s.from + least).clamp(0.0, _long), times: s.times);
    setState(() => _now = next);
  }

  void _step(int hand, double by) {
    final s = widget.shot.slow;
    if (s == null) return;
    _hand = hand;
    _pull((hand == 0 ? s.from : s.to) + by, _long);
    _put(_now, keep: true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final s = _now ?? widget.shot.slow;
    final times = s?.times ?? 1;
    return Row(
      children: [
        for (final t in _times)
          Tap(
            label: t == 1 ? 'As it was' : '$t times slower',
            selected: times == t,
            round: 14,
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              _put(t == 1 ? null : _slow(t.toDouble()), keep: true);
            },
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: YfText(
                  t == 1 ? '1×' : '1/$t',
                  style: YfType.numberSmall.copyWith(fontSize: 14, color: times == t ? p.accentText : p.ink),
                ),
              ),
            ),
          ),
        const SizedBox(width: 6),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth;
              final line = CustomPaint(
                size: Size(wide, 44),
                painter: _SlowPainter(
                  s == null ? null : (s.from / _long, s.to / _long),
                  times.toDouble(),
                  p.ink,
                  p.accentText,
                ),
              );
              if (s == null) return ExcludeSemantics(child: SizedBox(height: 44, child: line));
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (d) => _pull(d.localPosition.dx, wide, first: true),
                onHorizontalDragUpdate: (d) => _pull(d.localPosition.dx, wide),
                onHorizontalDragEnd: (_) => _put(_now, keep: true),
                child: Stack(
                  children: [
                    SizedBox(height: 44, child: line),
                    for (final (i, at) in [(0, s.from), (1, s.to)])
                      Positioned(
                        left: (at / _long * wide - 22).clamp(0, max(0, wide - 44)),
                        width: 44,
                        height: 44,
                        child: Semantics(
                          slider: true,
                          label: YfWords.of(i == 0 ? 'Slow from' : 'Slow until'),
                          value: YfWords.of('${at.toStringAsFixed(1)} seconds'),
                          increasedValue: '${(at + 0.1).toStringAsFixed(1)} seconds',
                          decreasedValue: '${(at - 0.1).toStringAsFixed(1)} seconds',
                          onIncrease: () => _step(i, 0.1),
                          onDecrease: () => _step(i, -0.1),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 14),
      ],
    );
  }
}

/// Lines that stand close where time runs as ever, and far apart where it is slow, between two handles.
class _SlowPainter extends CustomPainter {
  _SlowPainter(this.part, this.times, this.ink, this.accent);
  final (double, double)? part;
  final double times;
  final Color ink;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final fine = Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (var x = 1.0; x < size.width;) {
      final at = x / size.width;
      final inside = part != null && at >= part!.$1 && at <= part!.$2;
      canvas.drawLine(Offset(x, y - 6), Offset(x, y + 6), fine..color = inside ? accent : ink.withValues(alpha: 0.4));
      x += inside ? 3 + times * 1.5 : 4;
    }
    if (part case (final a, final b)) {
      for (final at in [a, b]) {
        final box = Rect.fromCenter(
          center: Offset((at * size.width).clamp(3, size.width - 3), y),
          width: 5,
          height: 24,
        );
        canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(2.5)), Paint()..color = accent);
      }
    }
  }

  @override
  bool shouldRepaint(_SlowPainter old) => old.part != part || old.times != times || old.ink != ink;
}

/// A photo with the moment around it: it moves as long as a finger rests on it, and once when its button is pressed.
class MomentPicture extends ConsumerWidget {
  const MomentPicture(this.shot, {super.key, required this.still});
  final Shot shot;
  final Widget still;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(filmPlayProvider(shot.id));
    return Stack(
      fit: StackFit.expand,
      children: [
        still,
        if (now.player case final player?)
          IgnorePointer(
            child: AnimatedOpacity(duration: pace(context, 180), opacity: now.now.on ? 1 : 0, child: player.view),
          ),
      ],
    );
  }
}
