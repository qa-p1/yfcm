import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/capture/fake.dart';
import '../../core/log.dart';

/// What can press the shutter without a finger.
enum Sense { smile, hand, word }

/// What to look and listen for. An empty word is none.
@immutable
class SenseWish {
  const SenseWish({this.smile = false, this.hand = false, this.word = '', this.language = ''});
  final bool smile;
  final bool hand;
  final String word;

  /// Of the word, as `en` or `hi`. Empty is the one of the device.
  final String language;

  bool get nothing => !smile && !hand && word.isEmpty;

  @override
  bool operator ==(Object o) =>
      o is SenseWish && o.smile == smile && o.hand == hand && o.word == word && o.language == language;
  @override
  int get hashCode => Object.hash(smile, hand, word, language);
}

/// What was seen in one look, or heard.
@immutable
class Sensed {
  const Sensed({this.faces = 0, this.smiling = 0, this.hand = false, this.word = false});
  final int faces;
  final int smiling;

  /// An open hand that is held up.
  final bool hand;

  /// The word was said. Nothing else that was said leaves the part of the system that listens.
  final bool word;
}

/// Eyes and ears of the device. Everything is understood on the device and forgotten at once.
abstract class Senses {
  Future<Set<Sense>> here();

  /// Works as long as somebody listens to it. An error with the code `refused` says that a right is missing.
  Stream<Sensed> feel(SenseWish wish);
}

/// `Senses.swift` on iPhones and Macs, `Senses.kt` on Android, `ears.cpp` on Windows.
class NativeSenses implements Senses {
  static const door = MethodChannel('yfcm/senses');
  static const _felt = EventChannel('yfcm/senses/felt');

  @override
  Future<Set<Sense>> here() async {
    try {
      final said = await door.invokeListMethod<String>('here') ?? const [];
      return {for (final s in said) ?Sense.values.asNameMap()[s]};
    } on MissingPluginException {
      return const {};
    } on PlatformException catch (e) {
      Log.say('senses', e);
      return const {};
    }
  }

  @override
  Stream<Sensed> feel(SenseWish wish) => _felt
      .receiveBroadcastStream({'smile': wish.smile, 'hand': wish.hand, 'word': wish.word, 'language': wish.language})
      .map((e) {
        final m = (e as Map<Object?, Object?>).cast<String, Object?>();
        return Sensed(
          faces: m['faces'] as int? ?? 0,
          smiling: m['smiling'] as int? ?? 0,
          hand: m['hand'] == true,
          word: m['word'] == true,
        );
      });
}

/// With the fake camera: `YFCM_SENSES=smile:3,hand:8,word:14` smiles after three seconds and so on, each for two seconds.
class FakeSenses implements Senses {
  FakeSenses(String said)
    : _at = {
        for (final s in said.split(','))
          if (s.split(':') case [final what, final at]) ?Sense.values.asNameMap()[what]: ?int.tryParse(at),
      };
  final Map<Sense, int> _at;

  static String get wanted => kDebugMode && FakeCapture.wanted ? Platform.environment['YFCM_SENSES'] ?? '' : '';

  @override
  Future<Set<Sense>> here() async => _at.keys.toSet();

  @override
  Stream<Sensed> feel(SenseWish wish) {
    final began = Stopwatch()..start();
    bool now(Sense s) {
      final at = _at[s];
      final t = began.elapsed.inSeconds;
      return at != null && t >= at && t < at + 2;
    }

    return Stream.periodic(
      const Duration(milliseconds: 150),
      (_) => Sensed(
        faces: 2,
        smiling: wish.smile && now(Sense.smile) ? 2 : 1,
        hand: wish.hand && now(Sense.hand),
        word: wish.word.isNotEmpty && now(Sense.word),
      ),
    );
  }
}

final sensesProvider = Provider<Senses>(
  (ref) => FakeSenses.wanted.isEmpty ? NativeSenses() : FakeSenses(FakeSenses.wanted),
);

/// What this device has. Empty until it was asked.
final sensesHereProvider = FutureProvider<Set<Sense>>((ref) => ref.watch(sensesProvider).here());
