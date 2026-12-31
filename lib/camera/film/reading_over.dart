import 'dart:async';
import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/capture/hands.dart';
import '../../core/film/choices.dart';
import '../../core/film/films.dart';
import '../../core/film/reading.dart';
import '../../core/settings.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/rail.dart';
import '../colours.dart';

/// Whether this device understands speech by itself, without asking anybody else.
final hearsWordsProvider = FutureProvider<bool>((ref) => ref.watch(handsProvider).understands());

/// The text that is read while the film runs. It stands right under the lens, so that the eyes look into it, and runs at a
/// chosen speed or with the voice. It is not in the film.
class ReadingOver extends ConsumerStatefulWidget {
  const ReadingOver({super.key});

  @override
  ConsumerState<ReadingOver> createState() => _ReadingOverState();
}

/// How much of the picture it takes from above.
double readingHigh(Map<String, Object?> settings, double picture) =>
    settings.pick(readOn) && settings.pick(readText).trim().isNotEmpty
    ? min(settings.pick(readSize) * 1.35 * 4, picture * 0.4) + 24
    : 0;

class _ReadingOverState extends ConsumerState<ReadingOver> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _scroll = ScrollController();
  late Reading _reading = Reading(ref.read(settingsProvider).pick(readText));
  StreamSubscription<String>? _voice;
  Duration _last = Duration.zero;

  /// Set by hand, it waits for a moment before it goes on.
  bool _held = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(ref.read(filmsProvider)));
  }

  @override
  void dispose() {
    unawaited(_voice?.cancel());
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _on = false, _filmed = false;
  void _follow(FilmNow now) {
    if (!mounted) return;
    final on = now.on && !now.paused && !now.closing;
    // The next film begins at the start of the text.
    if (_filmed && !now.on && _scroll.hasClients) {
      _reading.at = 0;
      unawaited(_scroll.animateTo(0, duration: pace(context, 400), curve: YfMotion.curve));
      setState(() {});
    }
    _filmed = now.on;
    if (on == _on) return;
    _on = on;
    if (!on) {
      _ticker.stop();
      unawaited(_voice?.cancel());
      _voice = null;
      return;
    }
    if (ref.read(settingsProvider).pick(readPace) == 0) {
      _voice = ref.read(handsProvider).words().listen((said) {
        _reading.hear(said);
        if (mounted) setState(() {});
        _toWord();
      });
    } else {
      _last = Duration.zero;
      unawaited(_ticker.start());
    }
  }

  void _tick(Duration now) {
    final by = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (_held || !_scroll.hasClients) return;
    final long = _reading.seconds(ref.read(settingsProvider).pick(readPace));
    final all = _scroll.position.maxScrollExtent;
    if (long <= 0 || _scroll.offset >= all) return;
    _scroll.jumpTo(min(all, _scroll.offset + all / long * by));
  }

  /// The word that comes next stands in the second line.
  void _toWord() {
    if (!_scroll.hasClients) return;
    final text = ref.read(settingsProvider).pick(readText);
    final high = (_painter(
      text,
    )..layout(maxWidth: _wide)).getOffsetForCaret(TextPosition(offset: _reading.place), Rect.zero);
    final to = (high.dy - _size * 0.4).clamp(0.0, _scroll.position.maxScrollExtent);
    unawaited(_scroll.animateTo(to, duration: pace(context, 350), curve: Curves.easeOut));
  }

  double _wide = 300;
  double get _size => ref.read(settingsProvider).pick(readSize).toDouble();

  TextStyle get _style => YfType.strong.copyWith(fontSize: _size, height: 1.35, color: CameraColours.ink);
  TextPainter _painter(String text) => TextPainter(
    text: TextSpan(text: text, style: _style),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(filmsProvider, (_, now) => _follow(now));
    ref.listen(settingsProvider.select((s) => s.pick(readText)), (_, t) => setState(() => _reading = Reading(t)));
    final settings = ref.watch(settingsProvider);
    final text = settings.pick(readText);
    if (text.trim().isEmpty) return const SizedBox.shrink();
    final read = _reading.place;
    return LayoutBuilder(
      builder: (context, box) {
        _wide = box.maxWidth - 40;
        // Four lines, and never more than two fifths of the picture.
        final high = min(_size * 1.35 * 4, box.maxHeight * 0.4);
        return Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: DecoratedBox(
              decoration: BoxDecoration(color: CameraColours.shade, borderRadius: BorderRadius.circular(16)),
              child: SizedBox(
                height: high + 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Listener(
                    onPointerDown: (_) => _held = true,
                    onPointerUp: (_) => _held = false,
                    onPointerCancel: (_) => _held = false,
                    child: SingleChildScrollView(
                      controller: _scroll,
                      padding: EdgeInsets.fromLTRB(12, 8, 12, high * 0.7),
                      child: SizedBox(
                        width: _wide,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: text.substring(0, read),
                                style: TextStyle(color: CameraColours.ink.withValues(alpha: 0.45)),
                              ),
                              TextSpan(text: text.substring(read)),
                            ],
                          ),
                          textAlign: TextAlign.center,
                          // Its size is chosen for this text alone.
                          textScaler: TextScaler.noScaling,
                          style: _style,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Writing the text, and how it runs.
Future<void> showReadingSheet(BuildContext context) =>
    showYfSheet<void>(context, builder: (_) => const _ReadingSheet());

class _ReadingSheet extends ConsumerStatefulWidget {
  const _ReadingSheet();

  @override
  ConsumerState<_ReadingSheet> createState() => _ReadingSheetState();
}

class _ReadingSheetState extends ConsumerState<_ReadingSheet> {
  late final TextEditingController _text;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: ref.read(settingsProvider).pick(readText));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final settings = ref.watch(settingsProvider);
    final hears = ref.watch(hearsWordsProvider).value ?? false;
    final voice = settings.pick(readPace) == 0 && hears;
    final seconds = Reading(settings.pick(readText)).seconds(voice ? 130 : max(60, settings.pick(readPace)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: YfSpace.m,
      children: [
        YfText('Words to read', style: YfType.title.copyWith(color: p.ink)),
        YfField(
          controller: _text,
          hint: 'Write or paste what you want to say.',
          lines: 8,
          onChanged: (v) {
            ref
              ..remember(readText, v)
              ..remember(readOn, v.trim().isNotEmpty);
          },
        ),
        if (seconds > 0)
          YfText('About ${clockWords(seconds)} to read.', style: YfType.caption.copyWith(color: p.inkSoft)),
        YfSwitchRow(
          icon: Ph.textAlignCenter,
          title: 'Show it over the picture',
          detail: 'It is not in the film.',
          value: settings.pick(readOn),
          onChanged: (v) => ref.remember(readOn, v),
        ),
        if (hears)
          YfSwitchRow(
            icon: Ph.waveform,
            title: 'Follow my voice',
            detail: 'Your words are understood on this device and go nowhere.',
            value: voice,
            onChanged: (v) => ref.remember(readPace, v ? 0 : 130),
          ),
        if (!voice)
          Rail(
            label: 'Words a minute',
            value: settings.pick(readPace).toDouble().clamp(60, 240),
            min: 60,
            max: 240,
            usual: 130,
            says: (v) => '${v.round()}',
            onChanged: (v) => ref.remember(readPace, v.round()),
          ),
        Rail(
          label: 'Size',
          value: settings.pick(readSize).toDouble().clamp(16, 56),
          min: 16,
          max: 56,
          usual: 26,
          says: (v) => '${v.round()}',
          onChanged: (v) => ref.remember(readSize, v.round()),
        ),
      ],
    );
  }
}
