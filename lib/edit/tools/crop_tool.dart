import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/bridge/api/easel.dart' as rust;
import '../../core/easel.dart';
import '../../core/look/extras.dart';
import '../../core/look/pieces.dart';
import '../../core/paper.dart';
import '../../core/widgets/rail.dart';
import 'colour_tools.dart' show Hint;
import 'knobs.dart';

/// Shapes to cut to, width to height lying down. 0 is free.
const cropShapes = <String, double>{
  'Free': 0,
  'Original': -1,
  '1:1': 1,
  '4:5': 5 / 4,
  '3:4': 4 / 3,
  '2:3': 3 / 2,
  '9:16': 16 / 9, //
  '2:1': 2, '2.39': 2.39, '65:24': 65 / 24,
};

/// The numbers of a cut, with the ways to change them so that nothing outside of the negative is ever in it.
@immutable
class Cut {
  const Cut(this.part, this.ratio);

  /// The cut as it stands in the recipe, or all of the negative.
  factory Cut.of(Part? part, double ratio) => Cut(part ?? const {}, ratio);

  /// The shape and zoom with which a shot was taken, as a cut.
  factory Cut.taken(double ratio, {double shape = 0, double zoom = 1}) {
    final s = shape > 0 ? shape : ratio;
    final (w, h) = s < ratio ? (s / ratio, 1.0) : (1.0, ratio / s);
    final k = 1 / max(1.0, zoom);
    return Cut(w * k > 0.9995 && h * k > 0.9995 ? const {} : {'wide': w * k, 'high': h * k}, ratio);
  }

  final Part part;

  /// Width to height of the whole upright negative.
  final double ratio;

  double get x => part.number('x', 0.5);
  double get y => part.number('y', 0.5);
  double get wide => part.number('wide', 1);
  double get high => part.number('high', 1);
  double get angle => part.number('angle');
  int get quarters => part.number('quarters').toInt();
  bool get mirror => part['mirror'] == true;

  /// Width to height of the picture as it stands.
  double get shape {
    final s = wide * ratio / high;
    return quarters.isOdd ? 1 / s : s;
  }

  Cut fitted(Part changes) {
    final to = {...part, ...changes};
    return Cut(jsonDecode(rust.cropFit(crop: jsonEncode(to), ratio: ratio)) as Part, ratio);
  }

  /// The largest cut of a shape around the same middle.
  Cut shaped(double to, {bool grow = true}) {
    // What stands on the screen lies in the negative when it was turned by a quarter.
    final s = quarters.isOdd ? 1 / to : to;
    final size = grow ? 1.0 : sqrt(wide * ratio * high);
    final (w, h) = grow ? (s > ratio ? (1.0, ratio / s) : (s / ratio, 1.0)) : (size * sqrt(s) / ratio, size / sqrt(s));
    return fitted({'wide': w, 'high': h});
  }

  Cut turned() {
    final q = (quarters + (mirror ? 3 : 1)) % 4;
    return Cut({...part, 'quarters': q}, ratio);
  }

  Cut mirrored() => Cut({...part, 'mirror': !mirror}, ratio);

  /// Moves the picture under the frame by parts of the frame.
  Cut moved(Offset by) {
    final g = ground;
    final d = g.toNegative(const Offset(0.5, 0.5)) - g.toNegative(const Offset(0.5, 0.5) + by);
    return fitted({'x': x + d.dx, 'y': y + d.dy});
  }

  Cut scaled(double by) {
    final k = by.clamp(max(0.03 / wide, 0.03 / high), 1 / max(wide, high) * 2);
    return fitted({'wide': min(wide * k, 1), 'high': min(high * k, 1)});
  }

  Ground get ground => Ground(rust.cropMap(crop: jsonEncode(part), ratio: ratio).sublist(0, 9));

  /// For the recipe, without what is as usual.
  Part get tidied => {
    for (final e in part.entries)
      if (e.value is num) e.key: ((e.value! as num) * 100000).round() / 100000 else e.key: e.value,
    'quarters': quarters,
  };
}

/// The negative moves under a frame that stands still. One finger moves it, two make it larger and turn it, and the corners
/// of the frame change its shape.
class CropStage extends StatefulWidget {
  const CropStage({
    super.key,
    required this.image,
    required this.cut,
    required this.onChanged,
    required this.free,
    this.turning = false,
  });

  /// The whole upright negative with its look.
  final ui.Image? image;
  final Cut cut;
  final void Function(String what, Cut to) onChanged;

  /// The shape may change.
  final bool free;

  /// A slider turns it right now, so more lines help.
  final bool turning;

  @override
  State<CropStage> createState() => _CropStageState();
}

class _CropStageState extends State<CropStage> {
  late Cut _from;
  Offset _way = Offset.zero;
  Offset _last = Offset.zero;
  int _corner = -1;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = Size(box.maxWidth - 40, box.maxHeight - 40);
      final size = applyBoxFit(BoxFit.contain, Size(widget.cut.shape, 1), room).destination;
      final frame = Alignment.center.inscribe(size, Offset.zero & box.biggest);
      return Semantics(
        label: YfWords.of('The cut. Its sliders are below.'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (d) {
            _from = widget.cut;
            _way = Offset.zero;
            _last = d.localFocalPoint;
            final corners = [frame.topLeft, frame.topRight, frame.bottomLeft, frame.bottomRight];
            _corner = d.pointerCount == 1 && widget.free
                ? corners.indexWhere((c) => (c - d.localFocalPoint).distance < 34)
                : -1;
          },
          onScaleUpdate: (d) {
            _way += d.localFocalPoint - _last;
            _last = d.localFocalPoint;
            if (_corner >= 0) return _pull(frame);
            var to = _from;
            if (d.pointerCount > 1) {
              to = to.scaled(1 / d.scale);
              final a = (to.angle + d.rotation * 180 / pi * (to.mirror ? -1 : 1)).clamp(-45.0, 45.0);
              if (d.rotation.abs() > 0.02) to = to.fitted({'angle': a});
            }
            widget.onChanged('Crop', to.moved(Offset(_way.dx / frame.width, _way.dy / frame.height)));
          },
          child: ClipRect(
            child: CustomPaint(
              size: Size.infinite,
              painter: _CropPainter(widget.image, widget.cut, frame, widget.free, widget.turning, context.yf.accent),
            ),
          ),
        ),
      );
    },
  );

  /// Pulls a corner: both sides change, and the other corner stays where it is.
  void _pull(Rect frame) {
    final left = _corner.isEven, top = _corner < 2;
    final w = ((frame.width + (left ? -_way.dx : _way.dx)) / frame.width).clamp(0.08, 3.0);
    final h = ((frame.height + (top ? -_way.dy : _way.dy)) / frame.height).clamp(0.08, 3.0);
    final odd = _from.quarters.isOdd;
    final by = Offset((left ? 1 - w : w - 1) / 2, (top ? 1 - h : h - 1) / 2);
    final g = _from.ground;
    final c = g.toNegative(const Offset(0.5, 0.5) + by);
    widget.onChanged(
      'Crop',
      _from.fitted({
        'x': c.dx,
        'y': c.dy,
        'wide': (_from.wide * (odd ? h : w)).clamp(0.02, 1.0),
        'high': (_from.high * (odd ? w : h)).clamp(0.02, 1.0),
      }),
    );
    // The frame has another size now, so the finger begins anew from here.
    _from = widget.cut;
    _way = Offset.zero;
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter(this.image, this.cut, this.frame, this.free, this.turning, this.accent);
  final ui.Image? image;
  final Cut cut;
  final Rect frame;
  final bool free;
  final bool turning;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (image case final i?) {
      final from = Size(i.width.toDouble(), i.height.toDouble());
      canvas
        ..save()
        ..transform(cut.ground.paint(from, frame))
        ..drawImage(i, Offset.zero, Paint()..filterQuality = FilterQuality.medium)
        ..restore();
    }
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRect(frame),
      Paint()..color = Paper.black.withValues(alpha: 0.62),
    );
    final thin = Paint()
      ..color = Paper.white.withValues(alpha: 0.45)
      ..strokeWidth = 0.8;
    final n = turning ? 9 : 3;
    for (var i = 1; i < n; i++) {
      canvas
        ..drawLine(
          Offset(frame.left + frame.width * i / n, frame.top),
          Offset(frame.left + frame.width * i / n, frame.bottom),
          thin,
        )
        ..drawLine(
          Offset(frame.left, frame.top + frame.height * i / n),
          Offset(frame.right, frame.top + frame.height * i / n),
          thin,
        );
    }
    canvas.drawRect(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = Paper.white,
    );
    if (!free) return;
    final thick = Paint()
      ..color = Paper.white
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final (c, x, y) in [
      (frame.topLeft, 1, 1),
      (frame.topRight, -1, 1),
      (frame.bottomLeft, 1, -1),
      (frame.bottomRight, -1, -1),
    ]) {
      canvas
        ..drawLine(c, c + Offset(18.0 * x, 0), thick)
        ..drawLine(c, c + Offset(0, 18.0 * y), thick);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) => true;
}

class CropTool extends StatelessWidget {
  const CropTool({
    super.key,
    required this.cut,
    required this.shape,
    required this.onShape,
    required this.onChanged,
    required this.onLevel,
    required this.onReset,
    this.note,
  });
  final Cut cut;

  /// The name of the shape that is held, one of [cropShapes].
  final String shape;
  final ValueChanged<String> onShape;
  final void Function(String what, Cut to) onChanged;

  /// Straightens it by what is seen in it.
  final VoidCallback onLevel;
  final VoidCallback? onReset;
  final String? note;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Chips<String>(label: 'Shape', values: {for (final s in cropShapes.keys) s: s}, selected: shape, onTap: onShape),
      const SizedBox(height: 8),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 6,
          children: [
            ToolButton(Ph.magicWand, 'Straighten', onTap: onLevel),
            ToolButton(Ph.arrowClockwise, 'Turn', onTap: () => onChanged('Turned', cut.turned())),
            ToolButton(Ph.flipHorizontal, 'Mirror', on: cut.mirror, onTap: () => onChanged('Mirrored', cut.mirrored())),
            if (cropShapes[shape]! > 1)
              ToolButton(
                Ph.deviceRotate,
                'Upright or lying',
                onTap: () => onChanged('Crop', cut.shaped(1 / cut.shape)),
              ),
            ToolButton(Ph.arrowCounterClockwise, 'As it was taken', onTap: onReset),
          ],
        ),
      ),
      if (note case final n?) Hint(n),
      Rail(
        label: 'Straighten',
        value: cut.angle.clamp(-45, 45),
        min: -45,
        max: 45,
        says: (v) => '${v.toStringAsFixed(1)}°',
        onChanged: (v) => onChanged('Straightened', cut.fitted({'angle': v})),
      ),
      Rail(
        label: 'Lines that lean upwards',
        value: cut.part.number('down'),
        min: -1,
        says: signed,
        onChanged: (v) => onChanged('Perspective', cut.fitted({'down': v})),
      ),
      Rail(
        label: 'Lines that lean sideways',
        value: cut.part.number('across'),
        min: -1,
        says: signed,
        onChanged: (v) => onChanged('Perspective', cut.fitted({'across': v})),
      ),
      Rail(
        label: 'Closer',
        value: (1 - max(cut.wide, cut.high)).clamp(0.0, 0.97).toDouble(),
        max: 0.97,
        onChanged: (v) => onChanged('Crop', cut.scaled((1 - v) / max(cut.wide, cut.high))),
      ),
    ],
  );
}
