import 'package:material_ui/material_ui.dart';

/// Colours of the camera page alone. It is black in light and dark, because a bright frame changes how a picture looks.
abstract final class CameraColours {
  static const ground = Color(0xFF000000);
  static const ink = Color(0xFFFFFFFF);
  static const inkSoft = Color(0xB3FFFFFF);
  static const line = Color(0x59FFFFFF);
  static const shade = Color(0x73000000);

  /// Focus, light and locks: the lamp of a finder.
  static const lamp = Color(0xFFFFC94D);
  static const record = Color(0xFFFF3B30);
  static const clear = Color(0x00000000);
}
