import 'package:material_ui/material_ui.dart';

/// Black and white, for what stands on or around a photo in light and dark, and the colours of papers, inks and glass that
/// a person can choose. They are written as in a recipe.
abstract final class Paper {
  static const black = Color(0xFF000000);
  static const white = Color(0xFFFFFFFF);

  /// An instant photo in the first second, before anything is seen on it.
  static const unborn = Color(0xFF7C8B84);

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
