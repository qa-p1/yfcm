import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'cameras.dart';
import 'settings.dart';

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

/// Cameras that the person made, stole or received, for the third page of the shelf. Null while there is none.
final yoursPageProvider = Provider<SheetPage?>((ref) => null);

/// The drawing of a camera seen from behind, as high as `size`.
final bodyBackProvider = Provider<BodyPicture?>((ref) => null);

/// Whether the whole page is the back of the camera in use.
const bodyViewSetting = Setting('bodyView', false);

/// The back of the camera in use as the whole page, with `picture` in its window. While `covered`, a panel lies over it.
typedef BodyView = Widget Function({required Widget picture, required VoidCallback onControls, required bool covered});

final bodyViewProvider = Provider<BodyView?>((ref) => null);
