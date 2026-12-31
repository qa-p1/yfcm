import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/fake.dart';
import '../settings.dart';

/// After the press the shutter waits for the calmest moment of the hand.
const steadySetting = Setting('steady', false);

bool steadies(Map<String, Object?> settings) => settings.pick(steadySetting);

/// How fast the device turns, in degrees a second, while somebody listens. Computers have no sensor for it.
final swayProvider = Provider<Stream<double>>((ref) {
  if (FakeCapture.wanted) {
    // A hand that comes to rest every 1.2 seconds.
    return Stream.periodic(const Duration(milliseconds: 20), (i) => ((i % 60) - 42).abs() / 6 + 0.2);
  }
  return const EventChannel('yfcm/steady').receiveBroadcastStream().cast<double>().handleError((Object _) {});
});

/// Finds the calmest moment in a stream of movements: a low point that is calm enough, and the longer it waits the less it
/// asks for. It never waits longer than [longest], so a press always becomes a photo.
class CalmMoment {
  CalmMoment({this.longest = const Duration(milliseconds: 1500), this.still = 0.6});
  final Duration longest;

  /// Degrees a second that no photo shows.
  final double still;
  final _heard = <double>[];
  double? _last;
  double _least = double.infinity;

  /// True when the photo is to be taken now, `after` the press.
  bool now(double speed, Duration after) {
    // The middle of three, because one wrong number of the sensor is no calm.
    _heard.add(speed);
    if (_heard.length > 3) _heard.removeAt(0);
    final sorted = [..._heard]..sort();
    final now = _heard.length < 3 ? sorted.last : sorted[1];
    final before = _last;
    _last = now;
    if (after >= longest || now <= still) return true;
    if (after < const Duration(milliseconds: 120)) {
      if (now < _least) _least = now;
      return false;
    }
    // It was slowing down and gets quicker again: this was the low point.
    final turned = before != null && now > before;
    final part = after.inMilliseconds / longest.inMilliseconds;
    final good = turned && before <= _least * (1 + part) + still * part * 4;
    if (now < _least) _least = now;
    return good;
  }
}

/// What is shown while the shutter waits.
class Waiting extends Notifier<bool> {
  @override
  bool build() => false;
  void put({required bool on}) => state = on;
}

final calmingProvider = NotifierProvider<Waiting, bool>(Waiting.new);

/// Done at the calmest moment after now.
final calmProvider = Provider<Future<void> Function()>(
  (ref) => () {
    final done = Completer<void>();
    final began = Stopwatch()..start();
    final moment = CalmMoment();
    ref.read(calmingProvider.notifier).put(on: true);
    late final StreamSubscription<double> heard;
    void end() {
      if (done.isCompleted) return;
      unawaited(heard.cancel());
      if (ref.mounted) ref.read(calmingProvider.notifier).put(on: false);
      done.complete();
    }

    heard = ref.read(swayProvider).listen((v) {
      if (moment.now(v, began.elapsed)) end();
    }, onDone: end);
    // A sensor that says nothing must not hold the shutter.
    Timer(moment.longest, end);
    return done.future;
  },
);
