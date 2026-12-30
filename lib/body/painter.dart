import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import '../core/cameras.dart';
import 'backs.dart';
import 'fronts.dart';
import 'kit.dart';

export 'layout.dart';

/// A finished drawing: what never moves as one picture, and the parts that do.
class BodyPlan {
  BodyPlan._(this.still, this._kit, this.layout);

  factory BodyPlan(BodyLook look, BodySide side, {String id = '', bool flashes = true, double shape = 4 / 3, double px = 4}) {
    final rec = ui.PictureRecorder();
    final kit = Kit(ui.Canvas(rec), px, look, id: id, flashes: flashes, ratio: shape < 1 ? shape : 1 / shape);
    switch (side) {
      case BodySide.front:
        (fronts[id] ?? fronts['ruby']!)(kit);
      case BodySide.back:
        (backs[id] ?? backs['ruby']!)(kit);
    }
    return BodyPlan._(rec.endRecording(), kit, BodyLayout(side, kit.picture, kit.pictureRound, List.unmodifiable(kit.controls)));
  }

  final ui.Picture still;
  final Kit _kit;
  final BodyLayout layout;

  void paintMoving(ui.Canvas c, BodyState state) {
    _kit.c = c;
    for (final part in _kit.moving) {
      part(state);
    }
  }

  void dispose() => still.dispose();
}

/// Draws one side of a camera, as large as fits, in the middle.
class BodyPainter extends CustomPainter {
  BodyPainter(this.look, {this.id = '', this.side = BodySide.front, this.flashes = true, this.shape = 4 / 3, this.state = const BodyState(), this.ratio = 2});

  BodyPainter.of(Camera c, {BodySide side = BodySide.front, BodyState state = const BodyState(), double ratio = 2})
    : this(c.body, id: c.id, side: side, flashes: c.flash != 'none', shape: c.shape ?? 4 / 3, state: state, ratio: ratio);

  final BodyLook look;
  final String id;
  final BodySide side;
  final bool flashes;

  /// Width to height of a picture lying down. The window on the back stands upright.
  final double shape;
  final BodyState state;

  /// Pixels of the screen for one of the page.
  final double ratio;

  @override
  void paint(ui.Canvas canvas, ui.Size size) {
    final fit = applyBoxFit(BoxFit.contain, side.size, size).destination;
    final scale = fit.width / side.size.width;
    final plan = BodyPlan(look, side, id: id, flashes: flashes, shape: shape, px: scale * ratio);
    canvas.save();
    canvas.translate((size.width - fit.width) / 2, (size.height - fit.height) / 2);
    canvas.scale(scale);
    canvas.drawPicture(plan.still);
    plan.paintMoving(canvas, state);
    canvas.restore();
  }

  @override
  bool shouldRepaint(BodyPainter old) =>
      old.look != look || old.id != id || old.side != side || old.state != state || old.ratio != ratio;
}
