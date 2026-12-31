import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/capture/hands.dart';
import '../../core/film/choices.dart';
import '../../core/film/films.dart';
import '../../core/film/reel.dart';
import '../../core/film/writer.dart';
import '../../core/looks.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/widgets/rail.dart';
import 'clapper.dart';
import 'panel.dart' show SoundLevel;
import 'reading_over.dart';

/// Everything about a film that is not needed at each shot.
Future<void> showFilmSheet(BuildContext context) => showYfSheet<void>(context, builder: (_) => const _FilmSheet());

/// The ways to pack a film that this system has.
final filmKindsProvider = FutureProvider<List<String>>((ref) => ref.watch(reelProvider).kinds());

final _earsProvider = FutureProvider.autoDispose<List<Ear>>((ref) => ref.watch(handsProvider).ears());

/// Millions of bits in a second that the next film takes.
final _mbitProvider = FutureProvider.autoDispose<double>((ref) async {
  final settings = ref.watch(settingsProvider);
  final own = settings.pick(filmRate).toDouble();
  if (own > 0) return own;
  final c = ref.watch(chosenProvider);
  final s = ref.read(shooterProvider);
  final size = FilmSize.of(s.ratio, settings.pick(filmSize));
  return ref
      .watch(reelProvider)
      .mbit(filmPlan(wide: size.wide, high: size.high, fps: fpsOf(c, settings), kind: settings.pick(filmPack)));
});

const _packs = {
  FilmKind.usual: 'Usual',
  FilmKind.avc: 'H.264, plays anywhere',
  FilmKind.hevc: 'HEVC, half the size',
  FilmKind.hevc10: 'HEVC, 10 bit',
  FilmKind.proRes: 'ProRes, very large',
  FilmKind.jpeg: 'Single pictures, large',
};

/// More than 8 bits, which only the system can write.
const _deep = {FilmKind.hevc10, FilmKind.proRes};

class _FilmSheet extends ConsumerWidget {
  const _FilmSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final settings = ref.watch(settingsProvider);
    final can = ref.watch(filmsProvider.select((f) => f.can));
    final kinds = ref.watch(filmKindsProvider).value ?? const <String>[];
    final ears = ref.watch(_earsProvider).value ?? const <Ear>[];
    final mbit = ref.watch(_mbitProvider).value;
    // Two films are written when the plain one is kept too.
    final minute = mbit == null ? null : mbit / 8 * 60e6 * (settings.pick(filmKeep) ? 2 : 1);
    Widget group(String name, List<Widget> children, {String? says}) => YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.s,
        children: [
          YfText(name, style: YfType.strong.copyWith(color: p.ink)),
          if (says != null) YfText(says, style: YfType.caption.copyWith(color: p.inkSoft)),
          ...children,
        ],
      ),
    );
    Widget choice<T extends Object>(Setting<T> s, Map<T, String> words) => YfChips<T>(
      inCard: true,
      choices: [for (final e in words.entries) YfChoice(e.key, e.value)],
      value: settings.pick(s),
      onChanged: (v) => ref.remember(s, v),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      spacing: YfSpace.m,
      children: [
        YfText('Film', style: YfType.title.copyWith(color: p.ink)),
        group('Words of a recorder', says: 'Date, time, counter and battery.', [
          choice(filmTape, const {
            'camera': 'As the camera',
            'saved': 'In the film',
            'shown': 'On the screen only',
            'off': 'Off',
          }),
        ]),
        group('File', says: minute == null ? null : 'One minute takes about ${bytesWords(minute)}.', [
          if (kinds.length > 1)
            choice(filmPack, {
              for (final e in _packs.entries)
                if (e.key == FilmKind.usual ||
                    (_deep.contains(e.key) ? can.deep.contains(e.key) : kinds.contains(e.key)))
                  e.key: e.value,
            }),
          Rail(
            label: 'Bit rate',
            value: settings.pick(filmRate).toDouble().clamp(0, 200),
            max: 200,
            says: (v) => v < 1 ? 'Suits the size' : '${v.round()} Mbit',
            onChanged: (v) => ref.remember(filmRate, v < 1 ? 0 : v.round()),
          ),
          if (can.deep.contains(settings.pick(filmPack)) || (can.log && settings.pick(filmTone) == 'log'))
            YfSwitchRow(
              icon: Ph.stack,
              title: 'A second film with the look',
              detail: 'Without it the look is only on the screen.',
              value: settings.pick(filmLookToo),
              onChanged: (v) => ref.remember(filmLookToo, v),
            )
          else
            YfSwitchRow(
              icon: Ph.stack,
              title: 'Keep the plain film too',
              detail: 'The look can be changed later.',
              value: settings.pick(filmKeep),
              onChanged: (v) => ref.remember(filmKeep, v),
            ),
          if (can.log)
            YfSwitchRow(
              icon: Ph.sun,
              title: 'Log',
              detail: 'Flat colours for grading. The look is on the screen and beside it.',
              value: settings.pick(filmTone) == 'log',
              onChanged: (v) => ref.remember(filmTone, v ? 'log' : 'plain'),
            ),
        ]),
        group('Sound', [
          SizedBox(
            height: 14,
            child: SoundLevel(quiet: p.line, loud: p.ink),
          ),
          if (ears.length > 1) choice(filmEar, {for (final e in ears) e.id: e.name}),
          Rail(
            label: 'Louder or quieter',
            value: settings.pick(filmGain).toDouble().clamp(-20, 20),
            min: -20,
            max: 20,
            says: (v) => '${v > 0 ? '+' : ''}${v.round()} dB',
            onChanged: (v) => ref.remember(filmGain, v.round()),
          ),
          YfSwitchRow(
            icon: Ph.wind,
            title: 'Less wind',
            value: settings.pick(filmWind),
            onChanged: (v) => ref.remember(filmWind, v),
          ),
          if (can.listens)
            YfSwitchRow(
              icon: Ph.headphones,
              title: 'Listen with a headset',
              value: settings.pick(filmListen),
              onChanged: (v) => ref.remember(filmListen, v),
            ),
        ]),
        group('Zoom while filming', says: 'How long a tap on a lens takes.', [
          choice<num>(glideSeconds, {0: 'At once', 0.6: 'Quick', 1.5: 'Calm', 4: 'Slow'}),
        ]),
        group('Time code', [
          choice(filmCode, const {'none': 'Off', 'clock': 'Time of day', 'free': 'Runs on', 'zero': 'From zero'}),
          if (settings.pick(filmCode) == 'free')
            YfQuietButton(
              label: 'Start it now',
              onTap: () => ref.remember(filmCodeFrom, DateTime.now().millisecondsSinceEpoch),
            ),
          YfQuietButton(label: 'Show the clapper', onTap: () => unawaited(showClapper(context))),
        ]),
        group('Words to read', says: 'They run under the lens while you film.', [
          YfQuietButton(
            label: settings.pick(readText).trim().isEmpty ? 'Write them' : 'Change them',
            onTap: () => unawaited(showReadingSheet(context)),
          ),
          if (settings.pick(readText).trim().isNotEmpty)
            YfSwitchRow(
              icon: Ph.textAlignCenter,
              title: 'Show them',
              value: settings.pick(readOn),
              onChanged: (v) => ref.remember(readOn, v),
            ),
        ]),
        if (can.disk)
          group(
            'Where films go',
            says: settings.pick(filmDisk).isEmpty ? 'Into the roll on this device.' : settings.pick(filmDisk),
            [
              Row(
                spacing: YfSpace.s,
                children: [
                  Expanded(
                    child: YfQuietButton(
                      label: 'Choose a disk',
                      onTap: () => unawaited(() async {
                        final to = await ref.read(handsProvider).chooseDisk();
                        if (to != null && context.mounted) ref.remember(filmDisk, to);
                      }()),
                    ),
                  ),
                  if (settings.pick(filmDisk).isNotEmpty)
                    Expanded(
                      child: YfQuietButton(label: 'This device', onTap: () => ref.remember(filmDisk, '')),
                    ),
                ],
              ),
            ],
          ),
      ],
    );
  }
}
