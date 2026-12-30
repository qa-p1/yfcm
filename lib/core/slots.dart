import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'cameras.dart';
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

/// A page that stands in a sheet and scrolls together with it.
typedef SheetPage = Widget Function(ScrollController? scroll);

/// All frames, for the second page of the shelf. Null while there is none.
final framesPageProvider = Provider<SheetPage?>((ref) => null);

/// The shelf as a panel beside the picture, on computers. It gets what closes it. Null while there is none.
typedef PanelPage = Widget Function(VoidCallback close);
final shelfPanelProvider = Provider<PanelPage?>((ref) => null);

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
