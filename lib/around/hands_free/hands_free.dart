import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/capture/capture.dart';
import '../../core/log.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/words.dart';
import 'senses.dart';

const smileSetting = Setting('smile', false);
const handSetting = Setting('hand', false);
const wordOnSetting = Setting('wordOn', false);
const wordSetting = Setting('word', 'cheese');

/// Decides out of many looks when there is a reason to shoot. The finder of the system is wrong now and then, so one look
/// alone means nothing.
class Judge {
  final _smile = _Held(up: const Duration(milliseconds: 300), down: const Duration(milliseconds: 700));
  final _hand = _Held(up: const Duration(milliseconds: 350), down: const Duration(seconds: 1));
  Duration? _heard;

  Sense? look(Sensed s, Duration at) {
    if (s.word) {
      final before = _heard;
      _heard = at;
      if (before == null || at - before > const Duration(seconds: 2)) return Sense.word;
      return null;
    }
    // Both are always asked, because they remember.
    final smiles = _smile.look(s.faces > 0 && s.smiling >= s.faces, at), hand = _hand.look(s.hand, at);
    return hand
        ? Sense.hand
        : smiles
        ? Sense.smile
        : null;
  }
}

/// True once, when something was there for `up`. After that it has to be away for `down` first.
class _Held {
  _Held({required this.up, required this.down});
  final Duration up;
  final Duration down;
  Duration? _since;
  Duration? _away;
  var _armed = true;

  bool look(bool there, Duration at) {
    if (!there) {
      _since = null;
      _away ??= at;
      if (at - _away! >= down) _armed = true;
      return false;
    }
    _away = null;
    _since ??= at;
    if (!_armed || at - _since! < up) return false;
    _armed = false;
    return true;
  }
}

@immutable
class HandsFreeState {
  const HandsFreeState({this.on = const {}, this.word = '', this.deaf = false});

  /// What yfcm looks and listens for at this moment.
  final Set<Sense> on;
  final String word;

  /// It may not listen, because the person or the system says no.
  final bool deaf;
}

/// What to look and listen for now: what the person turned on and the device has, while the camera runs.
final _wishProvider = Provider<SenseWish>((ref) {
  final here = ref.watch(sensesHereProvider).value ?? const {};
  final runs = ref.watch(shooterProvider.select((s) => s.capture.status == CaptureStatus.running));
  final wish = ref.watch(
    settingsProvider.select((s) {
      final word = here.contains(Sense.word) && s.pick(wordOnSetting) ? s.pick(wordSetting).trim() : '';
      return SenseWish(
        smile: here.contains(Sense.smile) && s.pick(smileSetting),
        hand: here.contains(Sense.hand) && s.pick(handSetting),
        word: word,
        language: word.isEmpty ? '' : s.pick(languageSetting),
      );
    }),
  );
  return runs ? wish : const SenseWish();
});

/// Looks and listens, and presses the shutter.
class HandsFree extends Notifier<HandsFreeState> {
  StreamSubscription<Sensed>? _feels;
  final _clock = Stopwatch()..start();

  @override
  HandsFreeState build() {
    ref
      ..onDispose(() => unawaited(_feels?.cancel()))
      ..listen(_wishProvider, (_, now) {
        state = _of(now);
        _start(now);
      });
    final now = ref.read(_wishProvider);
    _start(now);
    return _of(now);
  }

  static HandsFreeState _of(SenseWish w) => HandsFreeState(
    on: {if (w.smile) Sense.smile, if (w.hand) Sense.hand, if (w.word.isNotEmpty) Sense.word},
    word: w.word,
  );

  void _start(SenseWish wish) {
    unawaited(_feels?.cancel());
    _feels = null;
    if (wish.nothing) return;
    final judge = Judge();
    _feels = ref
        .read(sensesProvider)
        .feel(wish)
        .listen(
          (s) {
            final why = judge.look(s, _clock.elapsed);
            if (why != null) _press(why);
          },
          onError: (Object e) {
            Log.say('senses', e);
            if (e is PlatformException && e.code == 'refused' && ref.mounted) {
              state = HandsFreeState(on: state.on, word: state.word, deaf: true);
            }
          },
        );
  }

  void _press(Sense why) {
    final s = ref.read(shooterProvider);
    // It never stops what a finger began, as a second press of the shutter would.
    if (s.countdown > 0 || s.taking > 0) return;
    Log.say('hands free', why.name);
    ref.read(shooterProvider.notifier).press(after: why == Sense.hand ? 3 : 0);
  }
}

/// Works only while somebody shows it: the sign on the page of the camera, and not a page that lies over it.
final handsFreeProvider = NotifierProvider.autoDispose<HandsFree, HandsFreeState>(HandsFree.new);
