import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/darkroom.dart';
import '../../core/log.dart';
import '../../core/shots.dart';
import 'errand_pages.dart';

/// The camera over the lock and the one for other apps run beside the app, with a list of shots of their own. When the person
/// comes back here, their photos are looked for on the disk.
final afterErrandProvider = Provider<Future<void> Function()>((ref) {
  Future<void> look() async {
    try {
      if (await errandDoor.invokeMethod<bool>('tookPhotos') != true) return;
      await ref.read(shotsProvider.notifier).again();
      await ref.read(darkroomProvider.notifier).resume();
    } on MissingPluginException {
      // Only Android has such errands.
    } on Object catch (e) {
      Log.say('errand', e);
    }
  }

  final life = AppLifecycleListener(onResume: () => unawaited(look()));
  ref.onDispose(life.dispose);
  return look;
});
