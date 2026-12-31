import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'fake.dart';

/// Each time the device is shaken: how strong, 0 to 1. The sensor runs only while somebody listens. Computers have none,
/// and the camera for tests has a key.
final shakeProvider = Provider<Stream<double>>((ref) {
  if (!FakeCapture.wanted) {
    return const EventChannel('yfcm/shake').receiveBroadcastStream().cast<double>().handleError((Object _) {});
  }
  final keys = StreamController<double>.broadcast();
  bool heard(KeyEvent e) {
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.keyQ) keys.add(0.8);
    return false;
  }

  HardwareKeyboard.instance.addHandler(heard);
  ref.onDispose(() {
    HardwareKeyboard.instance.removeHandler(heard);
    unawaited(keys.close());
  });
  return keys.stream;
});
