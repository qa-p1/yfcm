import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/settings.dart';
import 'colours.dart';

const gridSetting = Setting('grid', 'off');
const levelSetting = Setting('level', false);

/// Lines over the picture that help to place things. They are never in the photo.
class GridPainter extends CustomPainter {
  const GridPainter(this.kind);
  final String kind;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint()
      ..color = CameraColours.line
      ..strokeWidth = 0.7;
    void down(double x) => canvas.drawLine(Offset(x, 0), Offset(x, h), paint);
    void across(double y) => canvas.drawLine(Offset(0, y), Offset(w, y), paint);
    switch (kind) {
      case 'thirds':
        for (final f in const [1 / 3, 2 / 3]) {
          down(w * f);
          across(h * f);
        }
      case 'square':
        final step = w / 4;
        for (var x = step; x < w - 1; x += step) {
          down(x);
        }
        for (var y = h / 2 % step; y < h; y += step) {
          if (y > 1) across(y);
        }
      case 'golden':
        for (final f in const [0.381966, 0.618034]) {
          down(w * f);
          across(h * f);
        }
      case 'diagonal':
        // The lines that halve the corners, as they are taught.
        final s = min(w, h);
        canvas
          ..drawLine(Offset.zero, Offset(s, s), paint)
          ..drawLine(Offset(w, 0), Offset(w - s, s), paint)
          ..drawLine(Offset(0, h), Offset(s, h - s), paint)
          ..drawLine(Offset(w, h), Offset(w - s, h - s), paint);
      case 'centre':
        down(w / 2);
        across(h / 2);
        canvas.drawCircle(size.center(Offset.zero), min(w, h) / 6, paint..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(GridPainter old) => old.kind != kind;
}

/// A line that stands level with the ground. It turns to the colour of the lamp when the camera does as well.
class LevelPainter extends CustomPainter {
  const LevelPainter(this.degrees, {required this.straight});
  final double degrees;
  final bool straight;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final paint = Paint()
      ..color = straight ? CameraColours.lamp : CameraColours.ink
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    // Two short lines of the camera, and between them the horizon.
    canvas
      ..drawLine(c - const Offset(76, 0), c - const Offset(56, 0), paint)
      ..drawLine(c + const Offset(56, 0), c + const Offset(76, 0), paint)
      ..save()
      ..translate(c.dx, c.dy)
      ..rotate(-degrees * pi / 180)
      ..drawLine(const Offset(-48, 0), const Offset(48, 0), paint)
      ..restore();
  }

  @override
  bool shouldRepaint(LevelPainter old) => old.degrees != degrees || old.straight != straight;
}
