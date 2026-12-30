import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/live.dart';
import '../../core/modes.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';
import 'sweeping.dart';

/// A short word on the picture that helps the hand.
class Hint extends StatelessWidget {
  const Hint(this.text, {super.key, this.lit = false});
  final String text;
  final bool lit;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: AnimatedSwitcher(
      duration: pace(context, 180),
      child: DecoratedBox(
        key: ValueKey(text),
        decoration: BoxDecoration(color: CameraColours.shade, borderRadius: BorderRadius.circular(14)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: YfType.strong.copyWith(color: lit ? CameraColours.lamp : CameraColours.ink),
          ),
        ),
      ),
    ),
  );
}

/// The long picture as it grows, with the line that the hand should follow.
class WideOver extends ConsumerWidget {
  const WideOver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sweepProvider);
    final up = s.kind.isEmpty ? ref.setting(wideUp) : s.kind == 'up';
    final now = s.now;
    final off = (now?.across ?? 0).clamp(-0.4, 0.4);
    final (text, lit) = switch (now) {
      null => (up ? 'Press, then pull upwards' : 'Press, then pull to one side', false),
      final n when n.lost => ('Go back a little', true),
      final n when n.fast => ('Slower', true),
      _ when off.abs() > 0.07 => (_back(up, off), true),
      _ => (up ? 'Upwards, along the line' : 'Along the line', false),
    };
    final picture = s.picture;
    final live = ref.watch(shooterProvider.select((s) => s.live));
    return LayoutBuilder(
      builder: (context, box) {
        final thick = min(box.maxHeight * 0.24, box.maxWidth * 0.3);
        final long = up ? box.maxHeight * 0.8 : box.maxWidth - 16;
        final strip = SizedBox(
          width: up ? thick : long,
          height: up ? long : thick,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: CustomPaint(
              painter: _StripPainter(picture, up: up, off: off, back: (now?.along ?? 0) < 0),
              child: picture == null && live != null
                  // Before the start it shows where the first piece will stand.
                  ? Align(
                      alignment: up ? Alignment.bottomCenter : Alignment.centerLeft,
                      child: AspectRatio(
                        aspectRatio: ref.watch(shooterProvider.select((s) => s.ratio)),
                        child: LiveView(live),
                      ),
                    )
                  : null,
            ),
          ),
        );
        return Stack(
          children: [
            Align(alignment: up ? const Alignment(0.92, 0) : const Alignment(0, 0.1), child: strip),
            Align(
              alignment: up ? const Alignment(-0.7, -0.05) : Alignment(0, 0.1 - thick / box.maxHeight * 1.9),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: up ? box.maxWidth * 0.55 : box.maxWidth - 24),
                child: Hint(text, lit: lit),
              ),
            ),
          ],
        );
      },
    );
  }

  static String _back(bool up, double off) => up
      ? (off > 0 ? 'A little to the left' : 'A little to the right')
      : (off > 0 ? 'A little lower' : 'A little higher');
}

class _StripPainter extends CustomPainter {
  _StripPainter(this.picture, {required this.up, required this.off, required this.back});
  final dynamic picture;
  final bool up;
  final double off;
  final bool back;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = CameraColours.shade);
    var end = 0.0;
    final p = picture;
    if (p != null) {
      final wide = (p.width as int).toDouble(), high = (p.height as int).toDouble();
      // It grows from one end. When it is longer than its place, the newest part is seen.
      final k = up ? size.width / wide : size.height / high;
      final long = (up ? high : wide) * k, room = up ? size.height : size.width;
      final over = max(0.0, long - room * 0.92);
      final Rect to;
      if (up) {
        to = Rect.fromLTWH(0, back ? -over : room - long + over, size.width, long);
        end = back ? to.bottom : to.top;
      } else {
        to = Rect.fromLTWH(back ? room - long + over : -over, 0, long, size.height);
        end = back ? to.left : to.right;
      }
      canvas.drawImageRect(p, Rect.fromLTWH(0, 0, wide, high), to, Paint()..filterQuality = FilterQuality.medium);
    }
    // The line to follow, and an arrow that leaves it with the hand.
    final line = Paint()
      ..color = CameraColours.line
      ..strokeWidth = 1.5;
    final middle = (up ? size.width : size.height) / 2;
    if (up) {
      canvas.drawLine(Offset(middle, 0), Offset(middle, size.height), line);
    } else {
      canvas.drawLine(Offset(0, middle), Offset(size.width, middle), line);
    }
    if (p == null) return;
    final aside = middle + (up ? off : -off) * (up ? size.width : size.height);
    final way = (up ? -1.0 : 1.0) * (back ? -1 : 1);
    final tip = up ? Offset(aside, end + way * 22) : Offset(end + way * 22, aside);
    final path = Path();
    if (up) {
      path
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - 9, tip.dy - way * 16)
        ..lineTo(tip.dx + 9, tip.dy - way * 16);
    } else {
      path
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - way * 16, tip.dy - 9)
        ..lineTo(tip.dx - way * 16, tip.dy + 9);
    }
    canvas.drawPath(path..close(), Paint()..color = off.abs() > 0.07 ? CameraColours.lamp : CameraColours.ink);
  }

  @override
  bool shouldRepaint(_StripPainter old) => old.picture != picture || old.off != off || old.up != up;
}

/// Where the hand should go for views from side to side, and the point that will stand still.
class WiggleOver extends ConsumerWidget {
  const WiggleOver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sweepProvider);
    final now = s.now;
    final done = now?.done ?? 0.0;
    final text = switch (now) {
      null => 'Tap what should stand still. Press, then move to the right',
      final n when n.lost => 'Go back a little',
      final n when n.across.abs() > 0.05 => 'Keep the height',
      final n when n.along < -0.015 => 'The other way',
      _ => 'Slowly to the right',
    };
    return Align(
      alignment: const Alignment(0, -0.82),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            Hint(text, lit: now != null && text != 'Slowly to the right'),
            if (now != null)
              SizedBox(
                width: 180,
                height: 26,
                child: CustomPaint(painter: _WayPainter(done, ref.setting(wiggleViews).toInt())),
              ),
          ],
        ),
      ),
    );
  }
}

/// A line with a dot for each view. A phone goes along it.
class _WayPainter extends CustomPainter {
  _WayPainter(this.done, this.views);
  final double done;
  final int views;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    canvas.drawLine(
      Offset(8, y),
      Offset(size.width - 8, y),
      Paint()
        ..color = CameraColours.line
        ..strokeWidth = 2,
    );
    double at(double t) => 8 + (size.width - 16) * t;
    for (var i = 0; i < views; i++) {
      final t = i / (views - 1);
      canvas.drawCircle(
        Offset(at(t), y),
        4,
        Paint()..color = t <= done + 0.01 ? CameraColours.lamp : CameraColours.inkSoft,
      );
    }
    final phone = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(at(done), y), width: 13, height: 24),
      const Radius.circular(3.5),
    );
    canvas
      ..drawRRect(phone, Paint()..color = CameraColours.ink)
      ..drawRRect(phone.deflate(2), Paint()..color = CameraColours.ground);
  }

  @override
  bool shouldRepaint(_WayPainter old) => old.done != done || old.views != views;
}

/// The slit picture while time runs over it.
class SlitOver extends ConsumerWidget {
  const SlitOver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sweepProvider);
    final on = s.kind.isNotEmpty;
    final kind = on ? s.kind.split(' ').first : ref.setting(slitKind);
    final down = on ? s.kind.endsWith('down') : ref.setting(slitDown);
    final done = s.now?.done ?? 0.0;
    final runs = kind == 'line';
    final live = ref.watch(shooterProvider.select((s) => s.live));
    return LayoutBuilder(
      builder: (context, box) {
        // The line runs over the picture, the slit stands in the middle of a small live picture.
        final at = runs ? done : 0.5;
        Widget line(Size size) => Positioned(
          left: down ? 0 : size.width * at - 1,
          top: down ? size.height * at - 1 : 0,
          width: down ? size.width : 2,
          height: down ? 2 : size.height,
          child: const ColoredBox(color: CameraColours.lamp),
        );
        final picture = s.picture == null
            ? null
            : Positioned.fill(
                child: RawImage(image: s.picture, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
              );
        if (runs || !on) {
          return Stack(
            children: [
              ?picture,
              line(box.biggest),
              if (!on)
                Align(
                  alignment: const Alignment(0, -0.82),
                  child: Hint(runs ? 'What the line has passed stays as it was' : 'Time goes by behind the slit'),
                ),
            ],
          );
        }
        final small = Size(box.maxWidth * 0.3, box.maxWidth * 0.3 / (box.maxWidth / box.maxHeight));
        return Stack(
          children: [
            const Positioned.fill(child: ColoredBox(color: CameraColours.ground)),
            ?picture,
            Positioned(
              right: 10,
              top: 10,
              width: small.width,
              height: small.height,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Stack(
                  children: [
                    if (live != null) Positioned.fill(child: LiveView(live)),
                    line(small),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// How far a row of pictures is, as a thin ring of time over the picture.
class CountOver extends ConsumerWidget {
  const CountOver({super.key, required this.words});
  final String words;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final run = ref.watch(runProvider);
    return Align(
      alignment: const Alignment(0, -0.82),
      child: AnimatedOpacity(
        opacity: run.on ? 0 : 1,
        duration: pace(context, 180),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Hint(words)),
      ),
    );
  }
}
