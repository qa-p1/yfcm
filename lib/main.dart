import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'body/picture.dart';
import 'core/bridge/api/desk.dart' show isPhoto;
import 'core/files/places.dart';
import 'core/log.dart';
import 'core/rust.dart';
import 'core/settings.dart';
import 'core/slots.dart'
    show bodyPictureProvider, deskButtonProvider, framesPageProvider, shelfPanelProvider, startPageProvider;
import 'desk/desk_button.dart';
import 'desk/door.dart';
import 'desk/start_page.dart';
import 'desk/watch.dart';
import 'shelf/frames_page.dart';
import 'shelf/shelf_page.dart';

Future<void> main(List<String> words) async {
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
  // Older Android leaves black bars at both ends without this. Newer ones and iPhones do it anyway.
  if (Platform.isAndroid) unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  final places = await Places.find();
  Rust.home = places.data.path;
  final settings = await Settings.read(places);
  runApp(
    ProviderScope(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(() => Settings(settings)),
        bodyPictureProvider.overrideWithValue((camera, size) => BodyPicture(camera, size: size)),
        framesPageProvider.overrideWithValue((scroll) => FramesPage(scroll: scroll)),
        if (isDesk) ...[
          shelfPanelProvider.overrideWithValue((close) => ShelfPage(onClose: close)),
          deskButtonProvider.overrideWithValue(const DeskButton()),
          startPageProvider.overrideWithValue(StartPage.new),
          photoFilesProvider.overrideWithValue((path) => isPhoto(path: path)),
          // Files behind the name of the program. The words of a Mac are none.
          startFilesProvider.overrideWithValue([
            for (final w in words)
              if (!w.startsWith('-')) File(w).absolute.path,
          ]),
        ],
      ],
      child: const YfcmApp(),
    ),
  );
}
