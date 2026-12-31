import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/capture/hands.dart';
import '../../core/film/choices.dart';
import '../../core/film/films.dart';
import '../../core/film/pull.dart';
import '../../core/film/stop.dart';
import '../../core/film/reel.dart';
import '../../core/looks.dart';
import '../../core/settings.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';
import '../modes/panels.dart';
import 'over.dart' show stopPlaysProvider;
import 'sheet.dart';

/// Which row of choices is open over the panel of a film mode.
enum _Row { none, size, speed, steady, sound, pull }

/// Size, speed, steadiness and sound of a film. A tap on one lets its choices grow out above it.
class FilmPanel extends ConsumerStatefulWidget {
  const FilmPanel({super.key});

  @override
  ConsumerState<FilmPanel> createState() => _FilmPanelState();
}

class _FilmPanelState extends ConsumerState<FilmPanel> {
  _Row _open = _Row.none;

  void _toggle(_Row r) => setState(() => _open = _open == r ? _Row.none : r);

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(filmsProvider.select((f) => (on: f.on, can: f.can)));
    if (now.on) return const PullWhile();
    final settings = ref.watch(settingsProvider);
    final c = ref.watch(chosenProvider);
    final can = now.can;
    final size = settings.pick(filmSize).toInt();
    final short = can.fastest.keys.where((k) => k <= size).fold(0, (a, b) => a > b ? a : b);
    final steady = settings.pick(filmSteady);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: pace(context, 220),
          curve: YfMotion.curve,
          alignment: Alignment.bottomCenter,
          child: AnimatedSwitcher(
            duration: pace(context, 160),
            child: _open == _Row.none
                ? const SizedBox(width: double.infinity)
                : Padding(
                    key: ValueKey(_open),
                    padding: const EdgeInsets.only(bottom: 6),
                    child: ModeBar(children: _choices(settings, can)),
                  ),
          ),
        ),
        ModeBar(
          last: [
            const ModeLine(),
            ModeWord(
              'More',
              label: 'More about the film',
              icon: Ph.slidersHorizontal,
              on: false,
              onTap: () => unawaited(showFilmSheet(context)),
            ),
          ],
          children: [
            ModeWord(
              sizes[short] ?? '${short}p',
              label: 'Size, ${sizes[short] ?? '${short}p'}',
              on: _open == _Row.size,
              onTap: () => _toggle(_Row.size),
            ),
            ModeWord(
              '${fpsOf(c, settings).round()}',
              label: 'Speed, ${fpsOf(c, settings).round()} pictures a second',
              on: _open == _Row.speed,
              onTap: () => _toggle(_Row.speed),
            ),
            ModeWord(
              'Steady',
              label: 'Steadiness, ${steadyWords[steady]}',
              icon: steady == 'hand' ? Ph.vibrate : Ph.handPalm,
              on: _open == _Row.steady,
              onTap: () => _toggle(_Row.steady),
            ),
            _Ears(on: _open == _Row.sound, onTap: () => _toggle(_Row.sound)),
            if (can.pulls)
              ModeWord(
                'Focus',
                label: 'Pull the focus',
                icon: Ph.crosshair,
                on: _open == _Row.pull,
                onTap: () => _toggle(_Row.pull),
              ),
          ],
        ),
      ],
    );
  }

  List<Widget> _choices(Map<String, Object?> settings, FilmCan can) => switch (_open) {
    _Row.size => [
      for (final s in sizes.entries)
        if (can.fastest.containsKey(s.key))
          ModeWord(
            s.value,
            label: s.value,
            on: settings.pick(filmSize) == s.key,
            onTap: () => ref.remember(filmSize, s.key),
          ),
    ],
    _Row.speed => [
      ModeWord(
        'Camera',
        label: 'As the camera does',
        on: settings.pick(filmSpeed) == 0,
        onTap: () => ref.remember(filmSpeed, 0),
      ),
      for (final v in speeds)
        if (v <= (can.fastest[settings.pick(filmSize)] ?? 60))
          ModeWord(
            '$v',
            label: '$v pictures a second',
            on: settings.pick(filmSpeed) == v,
            onTap: () => ref.remember(filmSpeed, v),
          ),
    ],
    _Row.steady => [
      for (final s in steadyWords.entries)
        if (s.key == 'hand' || can.steady.contains(s.key))
          ModeWord(
            s.value,
            label: s.value,
            on: settings.pick(filmSteady) == s.key,
            onTap: () => ref.remember(filmSteady, s.key),
          ),
    ],
    _Row.sound => [
      ModeWord(
        'Camera',
        label: 'The sound of the camera in use',
        on: settings.pick(filmVoice) == 'camera',
        onTap: () => ref.remember(filmVoice, 'camera'),
      ),
      for (final v in voices.entries)
        ModeWord(
          v.value,
          label: v.value,
          on: settings.pick(filmVoice) == v.key,
          onTap: () => ref.remember(filmVoice, v.key),
        ),
    ],
    _Row.pull => pullChoices(ref),
    _Row.none => const [],
  };
}

/// Two marks, the time between them, and the pull itself.
List<Widget> pullChoices(WidgetRef ref) {
  final now = ref.watch(focusPullProvider);
  final pull = ref.read(focusPullProvider.notifier);
  final seconds = ref.setting(pullSeconds);
  return [
    for (final i in const [0, 1])
      ModeWord(
        now.marks[i] == null ? 'Set ${i + 1}' : 'Mark ${i + 1}',
        label: now.marks[i] == null ? 'Set mark ${i + 1} where the focus is' : 'Go to mark ${i + 1}',
        on: now.at == i,
        onTap: () => unawaited(now.marks[i] == null ? pull.mark(i) : pull.to(i)),
      ),
    if (now.marks.any((m) => m != null))
      ModeWord('Clear', label: 'Clear the marks', icon: Ph.eraser, on: false, onTap: pull.clear),
    const ModeLine(),
    for (final s in const [0.5, 1, 2, 4, 8])
      ModeWord('$s s', label: 'In $s seconds', on: seconds == s, onTap: () => ref.remember(pullSeconds, s)),
  ];
}

/// While it films: the two marks, when they are set.
class PullWhile extends ConsumerWidget {
  const PullWhile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(focusPullProvider);
    if (!now.ready || !ref.watch(filmsProvider.select((f) => f.can.pulls))) return const SizedBox.shrink();
    return ModeBar(
      children: [
        for (final i in const [0, 1])
          ModeWord(
            'Focus ${i + 1}',
            label: 'Pull the focus to mark ${i + 1}',
            on: now.at == i,
            onTap: () => unawaited(ref.read(focusPullProvider.notifier).to(i)),
          ),
      ],
    );
  }
}

/// How slow, and what the camera does for it.
class SlowPanel extends ConsumerWidget {
  const SlowPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(filmsProvider.select((f) => (on: f.on, can: f.can)));
    if (now.on) return const PullWhile();
    final most = now.can.fastest.values.fold(0, max);
    final here = [
      for (final t in const [2, 4, 8])
        if (most >= 30 * t) t,
    ];
    final want = ref.setting(slowTimes).toInt();
    final times = here.contains(want) ? want : (here.lastOrNull ?? 2);
    final size = now.can.fastest.entries
        .where((e) => e.value >= 30 * times && e.key <= ref.setting(filmSize))
        .fold(0, (a, e) => max(a, e.key));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Say(
          '${30 * times} pictures a second${size == 0 ? '' : ' in ${sizes[size] ?? '${size}p'}'}. '
          'Which part is slow is chosen afterwards.',
        ),
        const SizedBox(height: 6),
        ModeBar(
          children: [
            for (final t in here)
              ModeWord('$t× slower', label: '$t times slower', on: times == t, onTap: () => ref.remember(slowTimes, t)),
          ],
        ),
      ],
    );
  }
}

/// A film of single pictures: its speed and how much is seen of the last picture, and while it grows what it has.
class StopPanel extends ConsumerWidget {
  const StopPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(stopMotionProvider);
    final stop = ref.read(stopMotionProvider.notifier);
    final fps = ref.setting(stopSpeed), skin = ref.setting(stopSkin);
    final words = [
      for (final v in const [4, 6, 8, 10, 12, 15, 18, 24, 30])
        ModeWord('$v', label: '$v pictures a second', on: fps == v, onTap: () => ref.remember(stopSpeed, v)),
    ];
    final skins = ModeWord(
      'Skin',
      label: 'The last picture, ${skin == 0 ? 'not seen' : '${(skin * 100).round()} percent'}',
      icon: skin == 0 ? Ph.squaresFour : Ph.stack,
      on: skin > 0,
      onTap: () => ref.remember(stopSkin, switch (skin) {
        0 => 0.25,
        < 0.3 => 0.4,
        < 0.5 => 0.6,
        _ => 0,
      }),
    );
    if (now == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _Say('Press, move a thing a little, press again. The last picture shines through.'),
          const SizedBox(height: 6),
          ModeBar(last: [const ModeLine(), skins], children: words),
        ],
      );
    }
    final n = now.pictures.length;
    final plays = ref.watch(stopPlaysProvider);
    return ModeBar(
      last: [
        const ModeLine(),
        ModeWord('Done', label: 'Make the film', icon: Ph.check, on: true, onTap: () => unawaited(stop.end())),
      ],
      children: [
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: YfText(
              '$n, ${(n / fps).toStringAsFixed(1)} s',
              semanticsLabel: '$n pictures, ${(n / fps).toStringAsFixed(1)} seconds',
              style: YfType.strong.copyWith(color: CameraColours.ink),
            ),
          ),
        ),
        ModeWord(
          'Play',
          label: plays ? 'Stop' : 'Play what is there',
          icon: plays ? Ph.pause : Ph.play,
          on: plays,
          onTap: () => ref.read(stopPlaysProvider.notifier).put(on: !plays),
        ),
        ModeWord(
          'Back',
          label: 'Take the last picture back',
          icon: Ph.arrowUUpLeft,
          on: false,
          onTap: () => unawaited(stop.back()),
        ),
        skins,
        const ModeLine(),
        ...words,
      ],
    );
  }
}

const steadyWords = {'off': 'Off', 'normal': 'Normal', 'strong': 'Strong', 'hand': 'Shaky hand'};

/// The microphone with its level beside it.
class _Ears extends ConsumerWidget {
  const _Ears({required this.on, required this.onTap});
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voice = ref.setting(filmVoice);
    final ink = on ? CameraColours.lamp : CameraColours.ink;
    return Tap(
      label: 'Sound, ${voices[voice] ?? 'as the camera'}',
      round: 14,
      tip: false,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Icon(voice == 'none' ? Ph.microphoneSlash : Ph.microphone, size: 20, color: ink),
            if (voice != 'none') const SizedBox(width: 34, height: 12, child: SoundLevel()),
          ],
        ),
      ),
    );
  }
}

/// Two bars for the left and the right side, with what was loudest a moment ago. Red is too loud.
class SoundLevel extends ConsumerStatefulWidget {
  const SoundLevel({super.key, this.quiet = CameraColours.line, this.loud = CameraColours.ink});

  /// The bar behind and the sound on it. On a sheet they are those of the page.
  final Color quiet;
  final Color loud;

  @override
  ConsumerState<SoundLevel> createState() => _SoundLevelState();
}

class _SoundLevelState extends ConsumerState<SoundLevel> {
  late final Timer _timer;
  final _now = ValueNotifier<EarsNow?>(null);

  @override
  void initState() {
    super.initState();
    final reel = ref.read(reelProvider);
    _timer = Timer.periodic(const Duration(milliseconds: 60), (_) => _now.value = reel.ears());
  }

  @override
  void dispose() {
    _timer.cancel();
    _now.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(size: Size.infinite, painter: _LevelPainter(_now, widget.quiet, widget.loud)),
    ),
  );
}

class _LevelPainter extends CustomPainter {
  _LevelPainter(this.now, this.quiet, this.loud) : super(repaint: now);
  final ValueNotifier<EarsNow?> now;
  final Color quiet;
  final Color loud;

  /// The ear hears in steps of the same factor, so quiet sound is seen too: -48 decibels is the left end.
  static double _part(double v) => v <= 0 ? 0 : (1 + 20 * log(v) / ln10 / 48).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final n = now.value;
    final high = (size.height - 2) / 2;
    for (final (i, mean, peak) in [
      (0, n?.meanLeft ?? 0, n?.peakLeft ?? 0),
      (1, n?.meanRight ?? 0, n?.peakRight ?? 0),
    ]) {
      final box = Rect.fromLTWH(0, i * (high + 2), size.width, high);
      final round = Radius.circular(high / 2);
      canvas.drawRRect(RRect.fromRectAndRadius(box, round), Paint()..color = quiet);
      final wide = size.width * _part(mean);
      final colour = n?.clipped ?? false ? CameraColours.record : loud;
      if (wide > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(0, box.top, wide, high), round),
          Paint()..color = colour,
        );
      }
      final x = size.width * _part(peak);
      if (x > 1) canvas.drawRect(Rect.fromLTWH(x - 1.5, box.top, 1.5, high), Paint()..color = colour);
    }
  }

  @override
  bool shouldRepaint(_LevelPainter old) => old.now != now || old.loud != loud;
}

/// How much quicker a time lapse runs, and what that means.
class LapsePanel extends ConsumerWidget {
  const LapsePanel({super.key});

  static const _times = [2, 5, 10, 15, 30, 60, 120, 240, 480, 1000];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(filmingProvider)) return const SizedBox.shrink();
    final times = ref.setting(lapseTimes);
    final fps = fpsOf(ref.watch(chosenProvider), ref.watch(settingsProvider));
    final seconds = 600 / times;
    final long = ref.setting(lapseLong);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Say(
          'Ten minutes become ${seconds < 10 ? seconds.toStringAsFixed(1) : seconds.round()} seconds. '
          'A picture each ${_each(times / fps)}${long == 0 ? '' : ', with the light of $long s'}.',
        ),
        const SizedBox(height: 6),
        ModeBar(
          last: [
            const ModeLine(),
            ModeWord(
              'Light',
              label: long == 0 ? 'Long light, off' : 'Long light, $long seconds',
              icon: Ph.moonStars,
              on: long > 0,
              // For the night: nothing, or half a second up to eight.
              onTap: () => ref.remember(lapseLong, switch (long) {
                0 => 0.5,
                0.5 => 1,
                1 => 2,
                2 => 4,
                4 => 8,
                _ => 0,
              }),
            ),
          ],
          children: [
            for (final t in _times)
              ModeWord('${t}x', label: '$t times as fast', on: times == t, onTap: () => ref.remember(lapseTimes, t)),
          ],
        ),
      ],
    );
  }

  static String _each(double s) => s < 0.95 ? '${(s * 1000).round()} ms' : '${s.toStringAsFixed(s < 10 ? 1 : 0)} s';
}

/// How many seconds before the press are kept.
class BeforePanel extends ConsumerWidget {
  const BeforePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seconds = ref.setting(holdUp).toInt().clamp(5, 30);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Say('Wait for the moment, then press. What came before is kept.'),
        const SizedBox(height: 6),
        ModeBar(
          children: [
            for (final s in const [5, 10, 20, 30])
              ModeWord('$s s', label: 'The last $s seconds', on: seconds == s, onTap: () => ref.remember(holdUp, s)),
          ],
        ),
      ],
    );
  }
}

/// One sentence over the controls of a mode.
class _Say extends StatelessWidget {
  const _Say(this.words);
  final String words;

  @override
  Widget build(BuildContext context) => YfText(
    words,
    textAlign: TextAlign.center,
    style: YfType.caption.copyWith(
      color: CameraColours.ink,
      shadows: const [Shadow(color: CameraColours.shade, blurRadius: 8)],
    ),
  );
}
