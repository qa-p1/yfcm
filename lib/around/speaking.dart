import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/errand.dart';
import '../core/settings.dart';
import '../core/words.dart';
import 'errand/after.dart';
import 'glance.dart';
import 'remote/watch.dart';

/// Reads the words before the first page, so that nothing is ever seen in the wrong language.
Future<void> speakFirst(Map<String, Object?> settings) => _speak(settings.pick(languageSetting));

Future<void> _speak(String said) async {
  final system = WidgetsBinding.instance.platformDispatcher.locales;
  final to = Words.choose(said, system, await Words.here());
  if (to != Words.now.language) Words.now = await Words.read(to);
}

/// Stands around the app and follows the language of the person or of the system, also while the app is open.
class Speaking extends ConsumerStatefulWidget {
  const Speaking({super.key, required this.builder});
  final Widget Function(BuildContext context, Locale locale) builder;

  @override
  ConsumerState<Speaking> createState() => _SpeakingState();
}

class _SpeakingState extends ConsumerState<Speaking> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Linux has nothing that shows it: the entries behind its icon stand in a file that never changes.
    // An errand sees only a part of what is here, so it must not tell the widgets about it.
    if (ref.read(errandProvider).closed) return;
    if (!Platform.isLinux) ref.read(glanceProvider);
    if (Platform.isIOS) ref.read(watchProvider);
    if (Platform.isAndroid) ref.read(afterErrandProvider);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) => unawaited(_again());

  Future<void> _again() async {
    final was = Words.now;
    await _speak(ref.read(settingsProvider).pick(languageSetting));
    if (mounted && !identical(was, Words.now)) setState(() => rebuildAll(context as Element));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider.select((s) => s.pick(languageSetting)), (_, _) => unawaited(_again()));
    return widget.builder(context, Locale(Words.now.language));
  }
}
