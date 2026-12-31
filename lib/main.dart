import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'app.dart';
import 'around/follow.dart';
import 'around/hands_free/sign.dart';
import 'around/remote/host.dart' show remotePurpose;
import 'around/remote/remote_page.dart' show RemoteSign;
import 'around/settings.dart';
import 'around/speaking.dart';
import 'body/layout.dart';
import 'body/pen.dart' show Stuff;
import 'body/picture.dart';
import 'body/shapes.dart';
import 'body/view.dart';
import 'booth/settings.dart';
import 'booth/stand.dart' show Party;
import 'booth/tools.dart';
import 'camera/modes.dart';
import 'camera/settings.dart';
import 'core/bridge/api/desk.dart' show isPhoto;
import 'core/errand.dart';
import 'core/files/places.dart';
import 'core/film/room.dart' show filmEndings;
import 'core/links.dart';
import 'core/log.dart';
import 'core/modes.dart';
import 'core/rust.dart';
import 'core/settings.dart';
import 'core/settings_list.dart';
import 'core/slots.dart' hide BodyPicture;
import 'desk/desk_button.dart';
import 'desk/door.dart';
import 'desk/settings.dart';
import 'desk/start_page.dart';
import 'desk/watch.dart';
import 'edit/cut/tools.dart';
import 'roll/between.dart' show photosPurpose;
import 'roll/settings.dart';
import 'roll/tools.dart';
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
  await speakFirst(settings);
  // Seen without a phone: YFCM_ERRAND=locked, or one-photo.
  final errand = Errand.of([...words, if (kDebugMode) '--${Platform.environment['YFCM_ERRAND']}']);
  runApp(wholeApp(places, settings, errand: errand, words: words));
}

/// The app with all its parts put in. Tests of the whole app put their own over them with [more].
Widget wholeApp(
  Places places,
  Map<String, Object?> settings, {
  Errand errand = Errand.none,
  List<String> words = const [],
  List<Override> more = const [],
}) => ProviderScope(
  overrides: [
    placesProvider.overrideWithValue(places),
    settingsProvider.overrideWith(() => Settings(settings)),
    errandProvider.overrideWithValue(errand),
    bodyPictureProvider.overrideWithValue((camera, size) => BodyPicture(camera, size: size)),
    // `size` is its height here, and its width is what the shape gives.
    bodyPngProvider.overrideWithValue(bodyPng),
    bodyBackProvider.overrideWithValue(
      (camera, size) => BodyPicture(camera, size: size * BodySide.back.size.aspectRatio, side: BodySide.back),
    ),
    bodyViewProvider.overrideWithValue(
      ({required picture, required onControls, required covered}) =>
          BodyViewPage(picture: picture, onControls: onControls, covered: covered),
    ),
    modesProvider.overrideWithValue(cameraModes),
    shotToolsProvider.overrideWith((ref) => [...rollTools(ref), ...boothTools(ref), ...filmTools(ref)]),
    partyProvider.overrideWith((ref) => !errand.closed && Party.of(ref.watch(settingsProvider)) != null),
    framesPageProvider.overrideWithValue((scroll) => FramesPage(scroll: scroll)),
    yoursPageProvider.overrideWithValue((scroll) => YoursPage(scroll: scroll)),
    bodyPartsProvider.overrideWithValue((
      shapes: bodyShapes.keys.toList(),
      stuff: [for (final s in Stuff.values) s.name],
    )),
    stealFromProvider.overrideWithValue(stealFrom),
    followLinkProvider.overrideWith(followLink),
    nearPagesProvider.overrideWithValue(const {remotePurpose: '/remote', photosPurpose: '/near'}),
    cameraSignsProvider.overrideWithValue(const [RemoteSign(), HandsFreeSign()]),
    openLinkProvider.overrideWithValue(openLookLink),
    settingEntriesProvider.overrideWithValue([
      ...cameraSettings(),
      ...handsFreeSettings(),
      ...rollSettings(),
      ...boothSettings(),
      ...deskSettings(),
      ...aroundSettings(),
    ]),
    quietSettingsProvider.overrideWithValue(cameraQuiet),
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
          if (w.startsWith('yfcm:')) w else if (!w.startsWith('-')) File(w).absolute.path,
      ]),
    ],
    ...more,
  ],
  child: YfcmApp(errand: errand),
);
