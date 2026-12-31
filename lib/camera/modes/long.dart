import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/long.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';
import 'over.dart';
import 'panels.dart';

/// The way that was chosen last, by its name.
const longWaySetting = Setting('longWay', 'smooth');

/// Seconds for each way. What nobody chose is in [_usual].
const longTimes = Setting<Map<String, Object?>>('longTimes', {});

/// Steps of a grey glass, or 0 when the time is chosen by itself.
const greyGlass = Setting<num>('greyGlass', 0);

/// The ways of the mode, with their word, what it is good for, and an icon.
const longWays = <LongWay, (String word, String says, IconData icon)>{
  LongWay.smooth: ('Smooth', 'Water like silk, and ground that stays sharp', Ph.waves),
  LongWay.lights: ('Lights', 'Cars and sparklers draw their way', Ph.carProfile),
  LongWay.empty: ('Empty', 'Who walks by is not in the picture', Ph.personSimpleWalk),
  LongWay.stars: ('Stars', 'Stars stay points. Put the phone on something', Ph.moonStars),
  LongWay.trails: ('Star trails', 'The sky turns. Put the phone on something', Ph.spiral),
  LongWay.storm: ('Storm', 'Waits for lightning and fireworks', Ph.lightning),
};

const _usual = {
  LongWay.smooth: 4,
  LongWay.lights: 15,
  LongWay.empty: 15,
  LongWay.stars: 120,
  LongWay.trails: 600,
  LongWay.storm: 300,
};

/// The times to choose from. A sky needs minutes, and nobody waits for lightning for a second.
List<int> timesOf(LongWay w) => switch (w) {
  LongWay.stars || LongWay.trails => const [30, 60, 120, 300, 600, 1200, 1800],
  LongWay.storm => const [30, 60, 120, 300, 600, 1800],
  _ => const [1, 2, 4, 8, 15, 30, 60, 120, 300, 600, 1800],
};

LongWay longWayOf(Map<String, Object?> s) {
  final w = LongWay.values.asNameMap()[s.pick(longWaySetting)];
  return longWays.containsKey(w) ? w! : LongWay.smooth;
}

/// Seconds for the next long photo. A grey glass takes light away, and the time makes up for it: twice as long for each
/// step.
double longSeconds(Map<String, Object?> s, LongWay w, double? shutter) {
  final steps = s.pick(greyGlass).toInt();
  if (w == LongWay.smooth && steps > 0) return ((shutter ?? 1 / 100) * pow(2, steps)).clamp(0.1, 1800).toDouble();
  final t = s.pick(longTimes)[w.name];
  return ((t as num?) ?? _usual[w] ?? 4).toDouble();
}

/// `8 s`, `2 min`, `1/4 s`.
String howLong(double s) {
  if (s < 0.95) return '1/${(1 / s).round()} s';
  if (s < 60) return '${s < 10 && s != s.roundToDouble() ? s.toStringAsFixed(1) : s.round()} s';
  final m = s / 60;
  return '${m == m.roundToDouble() ? m.round() : m.toStringAsFixed(1)} min';
}

/// `0:07`, `12:30`.
String clock(double s) => '${s ~/ 60}:${'${(s % 60).floor()}'.padLeft(2, '0')}';

Future<void> pressLong(Ref ref) {
  final s = ref.read(settingsProvider);
  final way = longWayOf(s);
  return ref.read(longProvider.notifier).press(way, (now) => longSeconds(s, way, now.shutter));
}

/// What is on its way is kept, not thrown away.
void leaveLong(Ref ref) {
  final long = ref.read(longProvider);
  if (long.runs) ref.read(longProvider.notifier).end();
}

/// The ways in one row, and the times in another.
class LongPanel extends ConsumerWidget {
  const LongPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(longProvider.select((l) => l.runs))) return const LongClock();
    final settings = ref.watch(settingsProvider);
    final way = longWayOf(settings);
    final steps = settings.pick(greyGlass).toInt();
    final glass = way == LongWay.smooth && steps > 0;
    final chosen = longSeconds(settings, way, null).round();
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        ModeBar(
          children: [
            for (final MapEntry(key: w, value: (word, says, _)) in longWays.entries)
              ModeWord(word, label: '$word. $says', on: w == way, onTap: () => ref.remember(longWaySetting, w.name)),
          ],
        ),
        if (glass)
          _Grey(steps: steps)
        else
          ModeBar(
            last: [
              if (way == LongWay.smooth) ...[
                const ModeLine(),
                ModeWord(
                  'Grey glass',
                  label: 'Grey glass, for long light in the sun',
                  icon: Ph.circleHalfTilt,
                  on: false,
                  onTap: () => ref.remember(greyGlass, 6),
                ),
              ],
            ],
            children: [
              for (final t in timesOf(way))
                _InView(
                  on: t == chosen,
                  child: ModeWord(
                    howLong(t.toDouble()),
                    label: t < 60 ? '$t seconds' : '${t ~/ 60} minutes',
                    on: t == chosen,
                    onTap: () => ref.remember(longTimes, {...settings.pick(longTimes), way.name: t}),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// One to ten steps of a grey glass, and the time that comes out of them in this light.
class _Grey extends ConsumerWidget {
  const _Grey({required this.steps});
  final int steps;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // It changes with the light, but not with every flicker of it.
    final time = ref.watch(
      shooterProvider.select((s) => howLong(longSeconds({'greyGlass': steps}, LongWay.smooth, s.capture.shutter))),
    );
    return ModeBar(
      last: [
        const ModeLine(),
        Semantics(
          label: YfWords.of('That is $time'),
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: YfText(time, style: YfType.strong.copyWith(color: CameraColours.inkSoft)),
          ),
        ),
        ModeWord(
          'Grey glass',
          label: 'Without grey glass',
          icon: Ph.circleHalfTilt,
          on: true,
          onTap: () => ref.remember(greyGlass, 0),
        ),
      ],
      children: [
        for (var n = 1; n <= 10; n++)
          _InView(
            on: n == steps,
            child: ModeWord(
              '$n',
              label: '$n ${n == 1 ? 'step' : 'steps'} of grey glass',
              on: n == steps,
              onTap: () => ref.remember(greyGlass, n),
            ),
          ),
      ],
    );
  }
}

/// The word that is chosen is seen when the row comes, also when it stands far at its end.
class _InView extends StatefulWidget {
  const _InView({required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  State<_InView> createState() => _InViewState();
}

class _InViewState extends State<_InView> {
  @override
  void initState() {
    super.initState();
    if (widget.on) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Scrollable.ensureVisible(context, alignment: 0.5);
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The time that has gone by and all of it, with what was found.
class LongClock extends ConsumerWidget {
  const LongClock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(longProvider);
    final now = l.now;
    final time = min(now?.time ?? 0, l.seconds).toDouble();
    final found = switch (l.way) {
      LongWay.storm => '${now?.caught ?? 0} caught',
      LongWay.stars || LongWay.trails when (now?.stars ?? 0) > 0 => '${now!.stars} stars',
      _ => null,
    };
    return Glass(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          YfText(
            l.seconds < 10
                ? '${time.toStringAsFixed(1)} of ${howLong(l.seconds)}'
                : '${clock(time)} of ${clock(l.seconds)}',
            style: YfType.number.copyWith(color: CameraColours.ink, fontSize: 15),
          ),
          if (found != null) YfText(found, style: YfType.strong.copyWith(color: CameraColours.lamp)),
        ],
      ),
    );
  }
}

/// A word that helps the hand, and the point that the sky turns around.
class LongOver extends ConsumerWidget {
  const LongOver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(longProvider);
    final now = l.now;
    final sky = l.way == LongWay.stars || l.way == LongWay.trails;
    final (text, lit) = switch (now) {
      null => (longWays[longWayOf(ref.watch(settingsProvider))]!.$2, false),
      _ when now.lost => ('Hold it as you did at the start', true),
      _ when now.quick => ('A little calmer', true),
      _ when sky && now.time > 8 && now.stars == 0 => ('No stars are seen here', true),
      _ => ('', false),
    };
    final pole = sky && now?.pole != null ? _onPicture(ref.read(shooterProvider), now!.pole![0], now.pole![1]) : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (pole != null) CustomPaint(painter: _PolePainter(pole)),
        Align(
          alignment: const Alignment(0, -0.82),
          child: AnimatedOpacity(
            opacity: text.isEmpty ? 0 : 1,
            duration: pace(context, 180),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: text.isEmpty ? const SizedBox() : Hint(text, lit: lit),
            ),
          ),
        ),
      ],
    );
  }

  /// From the whole upright frame to the part of it that the picture shows, 0 to 1. Null when it is outside.
  static Offset? _onPicture(Shooting s, double x, double y) {
    final c = s.capture;
    final feed = c.quarters.isOdd ? c.high / c.wide : c.wide / c.high;
    var (w, h) = s.ratio < feed ? (s.ratio / feed, 1.0) : (1.0, feed / s.ratio);
    w /= max(1, c.cut);
    h /= max(1, c.cut);
    final at = Offset(0.5 + (x - 0.5) / w, 0.5 + (y - 0.5) / h);
    return at.dx < 0 || at.dy < 0 || at.dx > 1 || at.dy > 1 ? null : at;
  }
}

class _PolePainter extends CustomPainter {
  const _PolePainter(this.at);
  final Offset at;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(at.dx * size.width, at.dy * size.height);
    final line = Paint()
      ..color = CameraColours.lamp
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas
      ..drawCircle(c, 9, line)
      ..drawCircle(c, 1.6, Paint()..color = CameraColours.lamp);
    // It turns.
    canvas.drawArc(Rect.fromCircle(center: c, radius: 15), -0.6, 1.2, false, line);
    canvas.drawArc(Rect.fromCircle(center: c, radius: 15), pi - 0.6, 1.2, false, line);
  }

  @override
  bool shouldRepaint(_PolePainter old) => old.at != at;
}

/// What helps the hand while a photo of the night is joined in the usual mode.
class NightOver extends ConsumerWidget {
  const NightOver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(longProvider);
    if (l.way != LongWay.night) return const SizedBox();
    final (text, lit) = switch (l.now) {
      final n? when n.lost => ('Hold it as you did at the start', true),
      final n? when n.quick => ('A little calmer', true),
      _ => ('Hold still', false),
    };
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0, -0.82),
        child: Hint(text, lit: lit),
      ),
    );
  }
}

/// The time that a photo of the night takes, in the top bar. A tap switches it off, and another one on again.
class NightWord extends ConsumerWidget {
  const NightWord({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seconds = ref.watch(nightProvider);
    final on = ref.setting(nightSetting);
    return Tap(
      label: on ? 'Night, ${seconds.round()} seconds' : 'Night is off',
      value: on ? 'Tap to switch it off' : 'Tap to switch it on',
      tip: false,
      onTap: () => ref.remember(nightSetting, !on),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 3,
        children: [
          Icon(Ph.moon, size: 16, color: on ? CameraColours.lamp : CameraColours.inkSoft),
          YfText(
            on ? '${seconds.round()} s' : 'off',
            style: YfType.caption.copyWith(color: on ? CameraColours.lamp : CameraColours.inkSoft),
          ),
        ],
      ),
    );
  }
}
