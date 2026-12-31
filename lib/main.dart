import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'body/layout.dart';
import 'body/pen.dart' show Stuff;
import 'body/picture.dart';
import 'body/shapes.dart';
import 'body/view.dart';
import 'booth/stand.dart' show Party;
import 'booth/tools.dart';
import 'camera/modes.dart';
import 'core/bridge/api/desk.dart' show isPhoto;
import 'core/files/places.dart';
import 'core/film/room.dart' show filmEndings;
import 'core/log.dart';
import 'core/modes.dart';
import 'core/rust.dart';
import 'core/settings.dart';
import 'core/slots.dart' hide BodyPicture;
import 'desk/desk_button.dart';
import 'desk/door.dart';
import 'desk/start_page.dart';
import 'desk/watch.dart';
import 'edit/cut/tools.dart';
import 'shelf/frames_page.dart';
import 'shelf/shelf_page.dart';
import 'steal/door.dart';
import 'steal/receive.dart';
import 'steal/yours_page.dart';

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
        // `size` is its height here, and its width is what the shape gives.
        bodyBackProvider.overrideWithValue(
          (camera, size) => BodyPicture(camera, size: size * BodySide.back.size.aspectRatio, side: BodySide.back),
        ),
        bodyViewProvider.overrideWithValue(
          ({required picture, required onControls, required covered}) =>
              BodyViewPage(picture: picture, onControls: onControls, covered: covered),
        ),
        modesProvider.overrideWithValue(cameraModes),
        shotToolsProvider.overrideWith((ref) => [...boothTools(ref), ...filmTools(ref)]),
        partyProvider.overrideWith((ref) => Party.of(ref.watch(settingsProvider)) != null),
        framesPageProvider.overrideWithValue((scroll) => FramesPage(scroll: scroll)),
        yoursPageProvider.overrideWithValue((scroll) => YoursPage(scroll: scroll)),
        bodyPartsProvider.overrideWithValue((
          shapes: bodyShapes.keys.toList(),
          stuff: [for (final s in Stuff.values) s.name],
        )),
        stealFromProvider.overrideWithValue(stealFrom),
        openersProvider.overrideWithValue({
          for (final e in lookEndings) e: openLook,
          for (final e in filmEndings) e: openFilm,
        }),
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
