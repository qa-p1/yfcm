import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/film/films.dart';
import '../../core/film/stop.dart';
import '../../core/modes.dart';
import 'over.dart';
import 'panel.dart';

Future<void> _press(Ref ref) => ref.read(filmsProvider.notifier).press();

void _leave(Ref ref) => unawaited(ref.read(filmsProvider.notifier).leave());

/// The ways to film, in the order of the strip.
final filmModes = <ShootMode>[
  ShootMode(
    id: 'video',
    name: 'video',
    icon: Ph.videoCamera,
    films: true,
    press: _press,
    leave: _leave,
    says: (run) => run.busy ? 'Stop filming' : 'Film',
    panel: (_) => const FilmPanel(),
    over: (_) => const FilmOver(),
  ),
  ShootMode(
    id: 'slow',
    name: 'slow',
    icon: Ph.timer,
    films: true,
    press: _press,
    leave: _leave,
    says: (run) => run.busy ? 'Stop filming' : 'Film in slow motion',
    panel: (_) => const SlowPanel(),
    over: (_) => const FilmOver(),
    // Two times slower at least, or it is no slow motion.
    here: (now) => now.here.any((l) => l.fastest >= 60),
  ),
  ShootMode(
    id: 'lapse',
    name: 'lapse',
    icon: Ph.clockCountdown,
    films: true,
    press: _press,
    leave: _leave,
    says: (run) => run.busy ? 'End the time lapse' : 'Begin a time lapse',
    panel: (_) => const LapsePanel(),
    over: (_) => const FilmOver(),
  ),
  ShootMode(
    id: 'stop',
    name: 'animate',
    icon: Ph.filmStrip,
    films: true,
    press: (ref) => ref.read(stopMotionProvider.notifier).press(),
    leave: (ref) => unawaited(ref.read(stopMotionProvider.notifier).end()),
    says: (run) => run.have == 0 ? 'Take the first picture' : 'Take picture ${run.have + 1}',
    panel: (_) => const StopPanel(),
    over: (_) => const StopOver(),
  ),
  ShootMode(
    id: 'cinema',
    name: 'cinema',
    icon: Ph.filmSlate,
    films: true,
    press: _press,
    leave: _leave,
    says: (run) => run.busy ? 'Stop filming' : 'Film with a soft background',
    panel: (_) => const FilmPanel(),
    over: (_) => const FilmOver(),
    here: (now) => now.here.any((l) => l.cinema),
  ),
  ShootMode(
    id: 'before',
    name: 'just now',
    icon: Ph.clockClockwise,
    films: true,
    press: _press,
    leave: _leave,
    says: (run) => 'Keep the last seconds',
    panel: (_) => const BeforePanel(),
    over: (_) => const FilmOver(),
  ),
];
