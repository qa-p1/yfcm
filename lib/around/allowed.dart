import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/log.dart';
import '../core/words.dart';

/// What the app may be allowed to use.
enum Right {
  camera('Camera', 'For the picture you see and take.', Ph.camera),
  microphone('Microphone', 'For the sound of films, and for the word that shoots.', Ph.microphone),
  photos('Photos', 'To put finished photos there.', Ph.images),
  place('Place', 'To write into photos where they were taken.', Ph.mapPin);

  const Right(this.title, this.why, this.icon);
  final String title;
  final String why;
  final IconData icon;
}

/// What the person said. `later` is before the first question.
enum Answer {
  yes('Allowed'),
  some('In part'),
  no('Not allowed'),
  later('Not asked yet');

  const Answer(this.words);
  final String words;
}

/// Asks the system what yfcm may use, without a question to the person, and opens the page where that is changed.
class Allowed {
  static const _door = MethodChannel('yfcm/around');

  /// Only what this system has a say in. Empty where nobody asks, as on Linux.
  Future<Map<Right, Answer>> ask() async {
    try {
      final said = await _door.invokeMapMethod<String, String>('allowed') ?? const {};
      return {for (final r in Right.values) r: ?Answer.values.asNameMap()[said[r.name]]};
    } on MissingPluginException {
      return const {};
    } on PlatformException catch (e) {
      Log.say('allowed', e);
      return const {};
    }
  }

  Future<void> open(Right r) async {
    try {
      await _door.invokeMethod<void>('openAllowed', r.name);
    } on Exception catch (e) {
      Log.say('allowed', e);
    }
  }
}

final allowedProvider = Provider((ref) => Allowed());

/// Said again each time the person comes back from the page of the system.
final answersProvider = FutureProvider.autoDispose<Map<Right, Answer>>((ref) {
  final life = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(life.dispose);
  return ref.watch(allowedProvider).ask();
});

/// The words of an answer for a row.
String answerSaid(Answer a) => a.words.t;
