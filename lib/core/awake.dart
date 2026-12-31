import 'dart:io';

import 'package:flutter/services.dart';

import 'log.dart';

/// The screen stays bright, for a device that stands somewhere alone. Computers have their own setting for that.
Future<void> keepAwake({required bool on}) async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  try {
    await const MethodChannel('yfcm/paper').invokeMethod<void>('awake', {'on': on});
  } on Object catch (e) {
    Log.say('awake', e);
  }
}
