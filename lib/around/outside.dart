import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/log.dart';
import '../core/words.dart';

/// Opens a page in the browser of the person. yfcm itself never goes online.
Future<void> openOutside(BuildContext context, String address) async {
  try {
    if (Platform.isLinux) {
      await Process.start('xdg-open', [address], mode: ProcessStartMode.detached);
    } else {
      await const MethodChannel('yfcm/around').invokeMethod<void>('open', address);
    }
  } on Object catch (e) {
    Log.say('open', e);
    if (!context.mounted) return;
    await Clipboard.setData(ClipboardData(text: address));
    if (context.mounted) showYfToast(context, 'No browser was found. The address is copied.'.t);
  }
}
