import 'package:flutter/painting.dart';

/// Colours of the drawn cameras. What a camera is painted with comes from its line in `assets/cameras.jsonl`; here are
/// only the light, and the things that look the same on every camera: glass, metal, lamps.
abstract final class BodyColours {
  /// The lamp at the upper left is a little warm, what lies in its shadow a little cold.
  static const light = Color(0xFFFFFBF4);
  static const deep = Color(0xFF07080D);
  static const clear = Color(0x00000000);

  static const chrome = Color(0xFFD4D7DB);
  static const steel = Color(0xFFA9ADB3);
  static const iron = Color(0xFF55585E);
  static const brass = Color(0xFFC29A52);
  static const copper = Color(0xFFB4693F);
  static const black = Color(0xFF17181B);
  static const rubber = Color(0xFF202125);
  static const bone = Color(0xFFF1ECE0);
  static const paper = Color(0xFFF6F1E4);
  static const card = Color(0xFFB9A98C);
  static const cork = Color(0xFF8A5A36);

  static const glass = Color(0xFF0A0D16);
  static const glassEdge = Color(0xFF2A3350);

  /// What the thin layers on a lens throw back.
  static const violet = Color(0xFF8C6BFF);
  static const blue = Color(0xFF3F8CFF);
  static const cyan = Color(0xFF47D7E8);
  static const green = Color(0xFF46D79A);
  static const amber = Color(0xFFFFB347);
  static const rose = Color(0xFFFF6FA3);
  static const magenta = Color(0xFFC94BD8);

  static const lampRed = Color(0xFFE5342B);
  static const lampOrange = Color(0xFFFF9A2E);
  static const lampGreen = Color(0xFF4FE08A);
  static const lampYellow = Color(0xFFF6CF3A);
  static const lampBlue = Color(0xFF3E7BE8);

  /// The tube of a flash, and the card behind it.
  static const flash = Color(0xFFF4F7FA);
  static const flashShade = Color(0xFFAEB7C2);

  static const wax = Color(0xFFA81E22);
  static const tape = Color(0xFF1B1C1F);
  static const board = Color(0xFF1F6B4A);
  static const film = Color(0xFF6B4A33);
  static const filmDark = Color(0xFF2B2224);

  static const screenSky = Color(0xFF9CC4DE);
  static const screenGlow = Color(0xFFF4D3AE);
  static const screenHill = Color(0xFF4C6B62);
  static const screenLand = Color(0xFF2C4038);
  static const display = Color(0xFFA9BE8F);
  static const displayInk = Color(0xFF2A3626);

  static const pearls = [Color(0xFFFFC4E1), Color(0xFFFFF0C9), Color(0xFFC9FFE9), Color(0xFFC4DCFF), Color(0xFFF0C9FF)];
  static const rainbow = [
    Color(0xFFFF5A5A),
    Color(0xFFFFA94D),
    Color(0xFFFFE66B),
    Color(0xFF63E08D),
    Color(0xFF55A8FF),
    Color(0xFFA974FF),
  ];
}

Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;

/// Nearer to the lamp.
Color up(Color c, double t) => mix(c, BodyColours.light, t);

/// Farther from the lamp. Shadow makes a colour deeper, not grey.
Color down(Color c, double t) => mix(
  c,
  Color.from(alpha: c.a, red: c.r * c.r * 0.2 + 0.01, green: c.g * c.g * 0.18 + 0.01, blue: c.b * c.b * 0.2 + 0.022),
  t,
);

extension BodyShade on Color {
  Color at(double alpha) => withValues(alpha: alpha.clamp(0, 1));

  /// 0 is black, 1 is white, as an eye sees it.
  double get lightness => computeLuminance();
}
