import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/film/films.dart';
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
    id: 'lapse',
    name: 'time lapse',
    icon: Ph.clockCountdown,
    films: true,
    press: _press,
    leave: _leave,
    says: (run) => run.busy ? 'End the time lapse' : 'Begin a time lapse',
    panel: (_) => const LapsePanel(),
    over: (_) => const FilmOver(),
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
