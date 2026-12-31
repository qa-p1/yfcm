import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/burst.dart';
import '../../core/film/choices.dart';
import '../../core/film/films.dart';
import '../../core/film/stop.dart';
import '../../core/looks.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';
import 'panel.dart';
import 'reading_over.dart';

/// What lies on the picture while a film mode is on: the time, what was lost, and the words of a recorder when they are
/// only for the eye.
class FilmOver extends ConsumerWidget {
  const FilmOver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(filmsProvider);
    final settings = ref.watch(settingsProvider);
    final c = ref.watch(chosenProvider);
    final turned = ref.watch(shooterProvider.select((s) => s.capture.turned));
    final code = now.on ? now.code : codeAt(DateTime.now(), fpsOf(c, settings), settings);
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          if (tapeOf(c, settings) == 'shown') const Positioned.fill(child: _TapeWords()),
          Positioned(
            // Under the words that somebody reads.
            top: 12 + readingHigh(settings, box.maxHeight),
            left: 12,
            right: 12,
            child: Center(
              child: AnimatedOpacity(
                duration: pace(context, 200),
                opacity: now.on || now.closing || code != null ? 1 : 0,
                child: Turned(
                  quarters: turned,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      if (now.on || now.closing) FilmClock(now),
                      if (code != null) _Code(now, first: code, fps: fpsOf(c, settings)),
                      if (now.on && now.hears) const SizedBox(width: 90, height: 8, child: SoundLevel()),
                      if (now.lost > 0) _Small('${now.lost} ${now.lost == 1 ? 'picture' : 'pictures'} lost'),
                      if (now.minutes case final m? when m < 10)
                        _Small('Room for ${m < 1 ? 'less than one' : m.floor()} min'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Whether the pictures of a film that grows are shown one after the other.
class StopPlays extends Notifier<bool> {
  @override
  bool build() {
    // The next picture is taken of what the camera sees, so that comes back.
    ref.listen(stopMotionProvider, (a, b) {
      if (a?.pictures.length != b?.pictures.length) state = false;
    });
    return false;
  }

  void put({required bool on}) => state = on;
}

final stopPlaysProvider = NotifierProvider<StopPlays, bool>(StopPlays.new);

/// The last picture of a film that grows, see-through over the live one, or all of them as they will be seen.
class StopOver extends ConsumerWidget {
  const StopOver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(stopMotionProvider);
    final skin = ref.watch(settingsProvider.select((s) => s.pick(stopSkin))).toDouble();
    if (now == null || now.pictures.isEmpty) return const SizedBox.shrink();
    if (ref.watch(stopPlaysProvider)) {
      return _Flick(now, fps: ref.watch(settingsProvider.select((s) => s.pick(stopSpeed))).toDouble());
    }
    if (skin == 0) return const SizedBox.shrink();
    return Opacity(
      opacity: skin,
      child: Image.file(File(now.at(now.pictures.length - 1)), fit: BoxFit.cover, gaplessPlayback: true),
    );
  }
}

class _Flick extends StatefulWidget {
  const _Flick(this.now, {required this.fps});
  final StopNow now;
  final double fps;

  @override
  State<_Flick> createState() => _FlickState();
}

class _FlickState extends State<_Flick> {
  late final Timer _timer;
  int _at = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(Duration(microseconds: (1e6 / widget.fps).round()), (_) => setState(() => _at++));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Image.file(
    File(widget.now.at(_at % widget.now.pictures.length)),
    fit: BoxFit.cover,
    cacheWidth: 720,
    gaplessPlayback: true,
  );
}

/// How many photos a burst has. It stands where the time of a film does.
class BurstCount extends ConsumerWidget {
  const BurstCount({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(burstProvider);
    if (n == null) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Semantics(
          liveRegion: true,
          label: '$n photos',
          excludeSemantics: true,
          child: Turned(
            quarters: ref.watch(shooterProvider.select((s) => s.capture.turned)),
            child: DecoratedBox(
              decoration: BoxDecoration(color: CameraColours.shade, borderRadius: BorderRadius.circular(999)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text('$n', style: YfType.numberSmall.copyWith(color: CameraColours.lamp, fontSize: 22)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The time of a film, with the red point of a recorder.
class FilmClock extends StatelessWidget {
  const FilmClock(this.now, {super.key});
  final FilmNow now;

  @override
  Widget build(BuildContext context) => Semantics(
    label: now.paused ? 'Paused at ${clockWords(now.seconds)}' : 'Filming, ${clockWords(now.seconds)}',
    excludeSemantics: true,
    child: AnimatedContainer(
      duration: pace(context, 200),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: now.paused || now.closing ? CameraColours.shade : CameraColours.record,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          if (now.paused) const Icon(Ph.pause, size: 14, color: CameraColours.ink),
          Text(
            clockWords(now.seconds),
            maxLines: 1,
            style: YfType.numberSmall.copyWith(color: CameraColours.ink, fontSize: 16),
          ),
        ],
      ),
    ),
  );
}

/// The time code. Before a film it runs with the clock that was chosen, and in a film with its pictures.
class _Code extends ConsumerStatefulWidget {
  const _Code(this.now, {required this.first, required this.fps});
  final FilmNow now;
  final int first;
  final double fps;

  @override
  ConsumerState<_Code> createState() => _CodeState();
}

class _CodeState extends ConsumerState<_Code> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (!widget.now.on) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = widget.now.on
        ? widget.first + (widget.now.seconds * widget.fps).round()
        : codeAt(DateTime.now(), widget.fps, ref.read(settingsProvider)) ?? widget.first;
    return ExcludeSemantics(child: _Small(codeWords(at, widget.fps)));
  }
}

class _Small extends StatelessWidget {
  const _Small(this.words);
  final String words;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: CameraColours.shade, borderRadius: BorderRadius.circular(999)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Text(words, maxLines: 1, style: YfType.small.copyWith(color: CameraColours.lamp)),
    ),
  );
}

/// The words of a recorder that are only on the screen, and not in the film.
class _TapeWords extends ConsumerWidget {
  const _TapeWords();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(filmsProvider);
    final style = YfType.numberSmall.copyWith(
      color: CameraColours.ink,
      fontSize: 15,
      shadows: const [Shadow(color: CameraColours.shade, blurRadius: 3)],
    );
    final t = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    final seconds = now.seconds.floor();
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 48, 16, 44),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              spacing: 6,
              children: [
                if (now.on && !now.paused)
                  Container(
                    width: 9,
                    height: 9,
                    decoration: const BoxDecoration(color: CameraColours.record, shape: BoxShape.circle),
                  ),
                Text(now.on ? (now.paused ? 'PAUSE' : 'REC') : 'STBY', style: style),
                const Spacer(),
                Text('${two(seconds ~/ 3600)}:${two(seconds ~/ 60 % 60)}:${two(seconds % 60)}', style: style),
              ],
            ),
            const Spacer(),
            Text('${two(t.day)}.${two(t.month)}.${t.year}  ${two(t.hour)}:${two(t.minute)}', style: style),
          ],
        ),
      ),
    );
  }
}
