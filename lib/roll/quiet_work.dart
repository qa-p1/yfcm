import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/friends.dart';
import '../core/originals.dart';
import '../core/place.dart';
import '../core/seen.dart';
import '../core/settings.dart';

/// Around the whole app, for what goes on by itself: photos remember their place when that is on, yfcm looks at photos
/// while the device hangs on a cable, and originals go when the person said so.
class QuietWork extends ConsumerStatefulWidget {
  const QuietWork({super.key, required this.child, this.later = const Duration(seconds: 20)});
  final Widget child;

  /// The first photo is more important than all of this.
  final Duration later;

  @override
  ConsumerState<QuietWork> createState() => _QuietWorkState();
}

class _QuietWorkState extends ConsumerState<QuietWork> {
  Timer? _once;
  Timer? _again;

  /// Another yf app may have come meanwhile.
  late final AppLifecycleListener _back = AppLifecycleListener(onResume: () => ref.invalidate(friendsThereProvider));

  @override
  void initState() {
    super.initState();
    _back;
    ref.listenManual(placeKeeperProvider, (_, _) {});
    _once = Timer(widget.later, () {
      ref.read(seenProvider.notifier).watch();
      _letGo();
      _again = Timer.periodic(const Duration(hours: 6), (_) => _letGo());
    });
  }

  void _letGo() {
    if (KeepOriginals.of(ref.read(settingsProvider)) == KeepOriginals.all) return;
    unawaited(ref.read(originalsProvider.notifier).letGo());
  }

  @override
  void dispose() {
    _back.dispose();
    _once?.cancel();
    _again?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
