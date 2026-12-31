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

  /// Steps of light from black to white, each lighter than the one before. `rust/engine/src/scope.wgsl` draws with the
  /// same. The numbers are where each begins, in hundredths.
  static const bands = <(int, Color)>[
    (0, Color.from(alpha: 1, red: 0.05, green: 0, blue: 0.12)),
    (2, Color.from(alpha: 1, red: 0.16, green: 0.08, blue: 0.45)),
    (10, Color.from(alpha: 1, red: 0.05, green: 0.25, blue: 0.62)),
    (22, Color.from(alpha: 1, red: 0, green: 0.42, blue: 0.55)),
    (38, Color.from(alpha: 1, red: 0.10, green: 0.58, blue: 0.32)),
    (48, Color.from(alpha: 1, red: 0.86, green: 0.42, blue: 0.45)),
    (60, Color.from(alpha: 1, red: 0.80, green: 0.66, blue: 0.30)),
    (74, Color.from(alpha: 1, red: 0.95, green: 0.80, blue: 0.30)),
    (88, Color.from(alpha: 1, red: 1, green: 0.93, blue: 0.55)),
    (98, Color.from(alpha: 1, red: 1, green: 1, blue: 1)),
  ];

  /// What sharp edges get, with a name for each. The first is none.
  static const edges = <(String, Color)>[
    ('None', clear),
    ('Red', Color(0xFFFF2E1F)),
    ('Yellow', Color(0xFFFFD91A)),
    ('Green', Color(0xFF33FF66)),
    ('Blue', Color(0xFF4099FF)),
    ('White', ink),
  ];

  /// Red, green and blue of a chart.
  static const parts = [Color(0xFFFF6B5E), Color(0xFF6BE08A), Color(0xFF7FB2FF)];
}
