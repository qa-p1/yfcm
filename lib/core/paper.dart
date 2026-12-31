import 'package:material_ui/material_ui.dart';

/// Black and white, for what stands on or around a photo in light and dark, and the colours of papers, inks and glass that
/// a person can choose. They are written as in a recipe.
abstract final class Paper {
  static const black = Color(0xFF000000);
  static const white = Color(0xFFFFFFFF);

  /// Under white words and signs on a photo, and what it fades into.
  static const shade = Color(0x73000000);
  static const clear = Color(0x00000000);

  /// An instant photo in the first second, before anything is seen on it.
  static const unborn = Color(0xFF7C8B84);

  /// A window that waits for its photo.
  static const grey = Color(0xFF808085);

  /// The colours that a search knows, by the names that the engine gives them.
  static const named = {
    'red': Color(0xFFD03A2E),
    'orange': Color(0xFFF08A2C),
    'yellow': Color(0xFFF0CC3C),
    'green': Color(0xFF4F9A4A),
    'teal': Color(0xFF2A9D96),
    'blue': Color(0xFF3F74D6),
    'violet': Color(0xFF8156C8),
    'pink': Color(0xFFF08CB4),
    'brown': Color(0xFF7D5236),
  };

  static const papers = {
    '#f6f5f1': 'White',
    '#f3ead6': 'Cream',
    '#17161a': 'Black',
    '#ffd9e2': 'Rose',
    '#f6c445': 'Yellow',
    '#e2684a': 'Coral',
    '#bfe3d4': 'Mint',
    '#a9cdea': 'Sky',
    '#c9b8ea': 'Lilac',
    '#8a8f98': 'Grey',
  };
  static const tables = {
    '#c4b8a8': 'Linen',
    '#6f5b49': 'Walnut',
    '#2b2a2e': 'Slate',
    '#d8d4cc': 'Stone',
    '#54695c': 'Green cloth',
    '#8fa6b8': 'Blue cloth',
  };

  /// Colours for the bodies of own cameras.
  static const bodies = {
    '#d8543a': 'Coral',
    '#b3262a': 'Red',
    '#e8a33a': 'Amber',
    '#f0d35a': 'Yellow',
    '#5f9a5a': 'Green',
    '#2f6f68': 'Teal',
    '#4f86c6': 'Blue',
    '#27365f': 'Navy',
    '#8a6bc0': 'Violet',
    '#e59ab8': 'Rose',
    '#8a5a3c': 'Brown',
    '#ece6da': 'Cream',
    '#c9ccd1': 'Silver',
    '#6b6f76': 'Grey',
    '#2a2a2e': 'Black',
  };

  /// The colours of one evening, dark to light, for the page that takes looks.
  static const evening = ['#2f3a40', '#5f7f7c', '#c9704a', '#e2a35c', '#efcf9c', '#f7ecd8'];

  /// The five pens.
  static const inks = {'#1c2236': 'Black', '#2456c4': 'Blue', '#c8322c': 'Red', '#f7f4ec': 'White', '#c99a34': 'Gold'};
  static const glasses = {
    '#ffcc22': 'Yellow',
    '#ff8a1a': 'Orange',
    '#e01b12': 'Red',
    '#4faa3c': 'Green',
    '#2f62d8': 'Blue',
    '#e58fb4': 'Rose',
  };
  static const skies = {
    '#3a62a8': 'Blue',
    '#303030': 'Grey',
    '#d9742a': 'Tobacco',
    '#d2527c': 'Pink',
    '#6d4aa0': 'Violet',
  };
  static const streaks = {'#4a7dff': 'Blue', '#ffb14a': 'Gold', '#ff5a4a': 'Red', '#b06bff': 'Violet'};
  static const lamps = {
    '#ff6614': 'Orange',
    '#e5f2ff': 'White',
    '#5cff4d': 'Green',
    '#ff5c9e': 'Pink',
    '#ff3b2a': 'Red',
    '#58c8ff': 'Blue',
    '#ffe04a': 'Yellow',
  };

  /// The seven coloured glasses of a flash, by their names in a recipe.
  static const gels = {
    'white': ('No colour', Color(0xFFFFFFFF)),
    'red': ('Red', Color(0xFFE5342B)),
    'orange': ('Orange', Color(0xFFF08A24)),
    'yellow': ('Yellow', Color(0xFFF2D32E)),
    'green': ('Green', Color(0xFF3FB55A)),
    'blue': ('Blue', Color(0xFF2F62E8)),
    'violet': ('Violet', Color(0xFF8A4BE0)),
    'pink': ('Pink', Color(0xFFF25FA6)),
  };

  /// The eight colours of a scene, as `edit.colours` names them, in the order of the engine.
  static const eight = {
    'red': ('Red', Color(0xFFE0453A)),
    'orange': ('Orange', Color(0xFFE88A34)),
    'yellow': ('Yellow', Color(0xFFE4C93A)),
    'green': ('Green', Color(0xFF56A44B)),
    'aqua': ('Aqua', Color(0xFF3FB6B4)),
    'blue': ('Blue', Color(0xFF3E78DE)),
    'violet': ('Violet', Color(0xFF8A5BD8)),
    'pink': ('Pink', Color(0xFFDB5AA0)),
  };

  /// Along sliders: from cold to warm, and from green to pink.
  static const warmth = [Color(0xFF3F7BE0), Color(0xFFBFC0C2), Color(0xFFEDA43A)];
  static const tint = [Color(0xFF4FA65A), Color(0xFFBFC0C2), Color(0xFFD45AAE)];

  /// Lines of a curve.
  static const lines = {
    'all': white,
    'red': Color(0xFFFF6B5E),
    'green': Color(0xFF62D07A),
    'blue': Color(0xFF6FA2FF),
    'bright': Color(0xFFFFD36B),
  };

  /// Laid over what a brush covers.
  static const mask = Color(0x80FF4A3A);

  /// A hue of the wheels, in degrees as the engine counts them, as bright as a slider needs it.
  static Color hue(double degrees) {
    // The circle of Oklab and that of a screen are not the same. Eight places are enough to go between them.
    const at = [27.0, 58.0, 104.0, 143.0, 197.0, 258.0, 303.0, 350.0, 387.0];
    const to = [4.0, 28.0, 54.0, 122.0, 184.0, 222.0, 272.0, 324.0, 364.0];
    final d = (degrees - 27) % 360 + 27;
    final i = at.lastIndexWhere((v) => v <= d).clamp(0, 7);
    final h = to[i] + (to[i + 1] - to[i]) * (d - at[i]) / (at[i + 1] - at[i]);
    return HSLColor.fromAHSL(1, h % 360, 0.72, 0.58).toColor();
  }

  /// The other way round, as a recipe writes it.
  static String write(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  /// A colour that is written `#rrggbb`.
  static Color read(String hex) => Color(0xFF000000 | (int.tryParse(hex.substring(1), radix: 16) ?? 0));
}

/// Small sets of colours for pictures with few pixels. Dark to light where they are a scale.
const palettes = <String, List<String>>{
  'All colours': [],
  'Green glass': ['#0e2a1c', '#2f5f36', '#86a83a', '#d2e06a'],
  'Grey': ['#141414', '#555555', '#a4a4a4', '#f2f2f2'],
  'Dusk': ['#22203a', '#7a3b69', '#e4695e', '#ffd08a'],
  'Ink': ['#1a1c2c', '#f4f4e8'],
  'Candy': ['#2b1b3d', '#ff5d8f', '#ffd166', '#7bdff2', '#f7f7ff'],
  'Sixteen': [
    '#101018', '#ffffff', '#8c2e34', '#74c4c0', '#8a4696', '#5aa04e', '#3e3a8e', '#d6dc78', '#8f5c2c', //
    '#5a4212', '#c4787c', '#50505a', '#80808a', '#a6e49a', '#7a78cc', '#b4b4bc',
  ],
};
