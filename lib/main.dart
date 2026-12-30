import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/files/places.dart';
import 'core/log.dart';
import 'core/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final show = FlutterError.onError;
  FlutterError.onError = (d) {
    Log.say('error', '${d.exceptionAsString()}\n${d.stack.toString().split('\n').take(8).join('\n')}');
    show?.call(d);
  };
  PlatformDispatcher.instance.onError = (e, s) {
    Log.say('error', '$e\n${s.toString().split('\n').take(8).join('\n')}');
    return !kDebugMode;
  };
  // The camera page turns its icons by itself, as the system's camera does.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final places = await Places.find();
  final settings = await Settings.read(places);
  runApp(
    ProviderScope(
      overrides: [placesProvider.overrideWithValue(places), settingsProvider.overrideWith(() => Settings(settings))],
      child: const YfcmApp(),
    ),
  );
}
