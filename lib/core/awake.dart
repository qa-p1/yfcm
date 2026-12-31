import 'dart:io';

import 'package:flutter/services.dart';

import 'log.dart';

/// Keeps the screen of a phone on while something goes on that needs the camera.
Future<void> stayAwake({required bool on}) async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  try {
    await const MethodChannel('yfcm/paper').invokeMethod<void>('awake', {'on': on});
  } on Object catch (e) {
    // The screen goes off as it always does.
    Log.say('awake', e);
  }
}
