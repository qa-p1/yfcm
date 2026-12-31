import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/capture/capture.dart';
import '../../core/closet.dart';
import '../../core/looks.dart';
import '../../core/pro/scope.dart';
import '../../core/shooter.dart';

/// Gives the buttons of the device to the shutter while the camera page is in front, and back when another page or
/// another app is. It also hears the sliders of a camera button, and keeps the guard of white awake.
class ShutterButtons extends ConsumerStatefulWidget {
  const ShutterButtons({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<ShutterButtons> createState() => _ShutterButtonsState();
}

class _ShutterButtonsState extends ConsumerState<ShutterButtons> {
  StreamSubscription<ButtonTurn>? _turns;
  bool? _on;

  ProCapture? get _capture => switch (ref.read(captureProvider)) {
    final ProCapture c => c,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    _turns = _capture?.turns.listen(_turned);
    // The list on the camera button has the favourites, and the camera in use when it is none of them.
    ref
      ..listenManual(heartsProvider, (_, _) => _offer())
      ..listenManual(chosenProvider, (_, _) => _offer(), fireImmediately: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // This is built again when another page comes over this one or goes away.
    _keys(on: ModalRoute.isCurrentOf(context) ?? true);
  }

  @override
  void dispose() {
    unawaited(_turns?.cancel());
    unawaited(_capture?.keys(on: false));
    super.dispose();
  }

  void _keys({required bool on}) {
    if (_on == on) return;
    _on = on;
    unawaited(_capture?.keys(on: on));
  }

  List<String> get _names => [for (final c in ref.read(heartsProvider)) c.name];

  void _offer() {
    final now = ref.read(chosenProvider);
    if (now == null) return;
    final names = _names;
    final i = names.indexOf(now.name);
    unawaited(_capture?.offer(i < 0 ? [now.name, ...names] : names, i < 0 ? 0 : i));
  }

  void _turned(ButtonTurn t) {
    if (!mounted) return;
    final shooter = ref.read(shooterProvider.notifier);
    switch (t.what) {
      case 'light':
        shooter.light(t.value);
      case 'zoom':
        shooter.zoom(t.value);
      case 'camera':
        final hearts = ref.read(heartsProvider), now = ref.read(chosenProvider);
        final shift = now != null && !hearts.contains(now) ? 1 : 0;
        final i = t.value.round() - shift;
        if (i >= 0 && i < hearts.length) ref.read(chosenProvider.notifier).use(hearts[i]);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(guardProvider);
    return widget.child;
  }
}
