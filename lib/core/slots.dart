import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'cameras.dart';
import 'settings.dart';
import 'shots.dart';
import 'capture/capture.dart';

// Folders of features do not know each other. Where one shows a part of another, the part stands here with a simple
// stand-in, and `main.dart` puts the real one in.

/// The drawing of a camera, seen from the front.
typedef BodyPicture = Widget Function(Camera camera, double size);

final bodyPictureProvider = Provider<BodyPicture>(
  (ref) =>
      (c, size) => SizedBox(
        width: size,
        height: size * 0.7,
        child: DecoratedBox(
          decoration: BoxDecoration(color: Color(c.body.main), borderRadius: BorderRadius.circular(size * 0.12)),
          child: Center(
            child: Container(
              width: size * 0.42,
              height: size * 0.42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color.from(alpha: 1, red: 0.05, green: 0.05, blue: 0.07),
                border: Border.all(color: Color(c.body.second), width: size * 0.05),
              ),
            ),
          ),
        ),
      ),
);

/// The same drawing as the bytes of a PNG, for menus and widgets of the system. Null while nobody can draw.
final bodyPngProvider = Provider<Future<Uint8List?> Function(Camera camera, int width)?>((ref) => null);

/// A page that stands in a sheet and scrolls together with it.
typedef SheetPage = Widget Function(ScrollController? scroll);

/// All frames, for the second page of the shelf. Null while there is none.
final framesPageProvider = Provider<SheetPage?>((ref) => null);

/// Cameras that the person made, stole or received, for the third page of the shelf. Null while there is none.
final yoursPageProvider = Provider<SheetPage?>((ref) => null);

/// The drawing of a camera seen from behind, as high as `size`.
final bodyBackProvider = Provider<BodyPicture?>((ref) => null);

/// Whether the whole page is the back of the camera in use.
const bodyViewSetting = Setting('bodyView', false);

/// The back of the camera in use as the whole page, with `picture` in its window. While `covered`, a panel lies over it.
typedef BodyView = Widget Function({required Widget picture, required VoidCallback onControls, required bool covered});

final bodyViewProvider = Provider<BodyView?>((ref) => null);

/// What a body can be made of: names of shapes and of materials, as `body` in the camera file has them.
typedef BodyParts = ({List<String> shapes, List<String> stuff});
final bodyPartsProvider = Provider<BodyParts>((ref) => (shapes: const ['compact'], stuff: const ['gloss']));

/// The shelf as a panel beside the picture, on computers. It gets what closes it. Null while there is none.
typedef PanelPage = Widget Function(VoidCallback close);
final shelfPanelProvider = Provider<PanelPage?>((ref) => null);

/// Small signs over the live picture that others put there: a remote is connected, another app waits for a photo.
final cameraSignsProvider = Provider<List<Widget>>((ref) => const []);

/// What stands in the top bar on a computer: open files, many at once, keys. Null on phones.
final deskButtonProvider = Provider<Widget?>((ref) => null);

/// The page of a computer while there is no picture from a camera. Null on phones, which say why in a sentence.
final startPageProvider = Provider<Widget Function(CaptureStatus status)?>((ref) => null);

/// Takes the look of a picture, for a part of the screen. Null while nothing can.
final stealFromProvider = Provider<Future<void> Function(BuildContext context, String path)?>((ref) => null);

/// What opens files that are no photos, by their endings without a dot: looks, recipes, films.
final openersProvider = Provider<Map<String, Future<void> Function(BuildContext context, String path)>>(
  (ref) => const {},
);

/// Takes a camera out of a link and asks whether to keep it. False when there is none in it.
final openLinkProvider = Provider<Future<bool> Function(BuildContext context, String link)?>((ref) => null);

/// Something that can be made of one shot or of several: a collage, a strip, a picture that moves, paper.
class ShotTool {
  const ShotTool({required this.name, required this.says, required this.icon, required this.can, required this.run});
  final String name;

  /// One short sentence.
  final String says;
  final IconData icon;
  final bool Function(List<Shot> shots) can;
  final Future<void> Function(BuildContext context, WidgetRef ref, List<Shot> shots) run;
}

/// What the roll offers behind its button "Make".
final shotToolsProvider = Provider<List<ShotTool>>((ref) => const []);

/// The device stands at a party as a booth and is locked. Then the app opens there.
final partyProvider = Provider<bool>((ref) => false);
