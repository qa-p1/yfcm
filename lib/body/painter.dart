import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import '../core/cameras.dart';
import 'fronts.dart';
import 'kit.dart';
import 'shapes.dart';

export 'layout.dart';

/// What of a body is drawn: everything, only what never moves, or only the parts that do.
enum BodyLayer { all, still, moving }

/// Everything that decides how a body looks.
@immutable
class BodySketch {
  const BodySketch(this.look, {this.id = '', this.side = BodySide.front, this.flashes = true, this.shape = 4 / 3});

  BodySketch.of(Camera c, [BodySide side = BodySide.front])
    : this(c.body, id: c.id, side: side, flashes: c.flash != 'none', shape: c.shape ?? 4 / 3);

  final BodyLook look;

  /// The camera of the file, or anything else for one that somebody made.
  final String id;
  final BodySide side;

  /// Whether the camera has a flash, and with it a switch for it on the back.
  final bool flashes;

  /// Width to height of a picture lying down. The window on the back stands upright.
  final double shape;

  List<Object> get _all => [id, side, flashes, shape, ...look.write()];

  @override
  bool operator ==(Object other) => other is BodySketch && listEquals(other._all, _all);
  @override
  int get hashCode => Object.hashAll(_all);
}

/// A finished drawing: what never moves as one picture, and the parts that do.
class BodyPlan {
  BodyPlan._(this.still, this._kit, this.layout);

  /// [px] is how many pixels of the screen one unit of the body gets. It decides how much is worth drawing.
  factory BodyPlan(BodySketch s, {double px = 4}) {
    final rec = ui.PictureRecorder();
    final kit = Kit(
      ui.Canvas(rec),
      px,
      s.look,
      id: fronts.containsKey(s.id) || hiddenFronts.containsKey(s.id) ? s.id : '',
      flashes: s.flashes,
      // A half frame stands upright in every camera.
      ratio: s.shape < 1 ? s.shape : 1 / s.shape,
    );
    drawingOf(s.id, s.look.shape, s.side)(kit);
    final layout = BodyLayout(s.side, kit.picture, kit.pictureRound, List.unmodifiable(kit.controls));
    return BodyPlan._(rec.endRecording(), kit, layout);
  }

  final ui.Picture still;
  final Kit _kit;
  final BodyLayout layout;

  void paint(ui.Canvas c, BodyState state, [BodyLayer layer = BodyLayer.all]) {
    if (layer != BodyLayer.moving) c.drawPicture(still);
    if (layer == BodyLayer.still) return;
    _kit.c = c;
    for (final part in _kit.moving) {
      part(state);
    }
  }

  void dispose() => still.dispose();
}

/// Draws one side of a camera, as large as fits, in the middle.
class BodyPainter extends CustomPainter {
  BodyPainter(this.sketch, {this.state = const BodyState(), this.ratio = 2, this.layer = BodyLayer.all});

  final BodySketch sketch;
  final BodyState state;

  /// Pixels of the screen for one of the page.
  final double ratio;
  final BodyLayer layer;

  /// Where the body lies in a room of this size, and how large one of its units is.
  static ({Offset at, double scale}) place(BodySide side, Size size) {
    final scale = min(size.width / side.size.width, size.height / side.size.height);
    return (
      at: Offset((size.width - side.size.width * scale) / 2, (size.height - side.size.height * scale) / 2),
      scale: scale,
    );
  }

  static final _layouts = <BodySketch, BodyLayout>{};

  /// Where the picture and all working parts are.
  static BodyLayout layoutOf(BodySketch s) {
    if (_layouts.length > 100) _layouts.clear();
    return _layouts[s] ??= (BodyPlan(s, px: 0.1)..dispose()).layout;
  }

  static final _plans = <(BodySketch, double), BodyPlan>{};

  /// A few plans are kept, so that a part that moves does not make everything be drawn anew.
  static BodyPlan _plan(BodySketch s, double px) {
    final plan = _plans.remove((s, px)) ?? BodyPlan(s, px: px);
    _plans[(s, px)] = plan;
    if (_plans.length > 6) _plans.remove(_plans.keys.first)!.dispose();
    return plan;
  }

  @override
  void paint(ui.Canvas canvas, ui.Size size) {
    if (size.isEmpty) return;
    final (:at, :scale) = place(sketch.side, size);
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(scale);
    _plan(sketch, scale * ratio).paint(canvas, state, layer);
    canvas.restore();
  }

  /// A drawing takes no finger: the live picture lies under the moving parts.
  @override
  bool hitTest(ui.Offset position) => false;

  @override
  bool shouldRepaint(BodyPainter old) =>
      old.sketch != sketch || old.state != state || old.ratio != ratio || old.layer != layer;
}
