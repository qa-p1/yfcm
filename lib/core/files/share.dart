import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../errors.dart';

/// Hands files to other apps: with the sheet of the system on phones and the Mac, with the folder on other computers.
Future<void> shareFiles(List<String> paths) async {
  if (paths.isEmpty) return;
  try {
    if (Platform.isLinux) {
      await Process.start('xdg-open', [p.dirname(paths.first)], mode: ProcessStartMode.detached);
    } else if (Platform.isWindows) {
      await Process.start('explorer', ['/select,${paths.first}'], mode: ProcessStartMode.detached);
    } else {
      await const MethodChannel('yfcm/capture').invokeMethod<void>('share', {'paths': paths});
    }
  } on Object catch (e) {
    throw YfTrouble(Trouble.shareFailed, e);
  }
}
