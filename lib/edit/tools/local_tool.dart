import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/edits.dart';
import '../../core/look/extras.dart';
import '../../core/look/pieces.dart';
import '../../core/paper.dart';
import '../../core/recipe.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/rail.dart';
import '../stage.dart';
import 'colour_tools.dart' show Hint;
import 'knobs.dart';

/// The kinds of places, with their icons.
const placeKinds = {
  'brush': ('Brush', Ph.paintBrush),
  'circle': ('Circle', Ph.circleDashed),
  'line': ('Line', Ph.gradient),
  'sky': ('Sky', Ph.cloudSun),
  'person': ('Person', Ph.user),
  'background': ('Background', Ph.image),
};

/// How the brush is set. It belongs to the hand and not to the photo.
@immutable
class Brush {
  const Brush({this.size = 0.05, this.soft = 0.6, this.much = 1, this.wipe = false});
  final double size;
  final double soft;
  final double much;
  final bool wipe;

  Brush copyWith({double? size, double? soft, double? much, bool? wipe}) =>
      Brush(size: size ?? this.size, soft: soft ?? this.soft, much: much ?? this.much, wipe: wipe ?? this.wipe);
}

List<Part> placesOf(Recipe r) => [for (final l in (r.edit['local'] as List?) ?? const []) l as Part];

const _light = [
  Knob('ev', 'Exposure', min: -4, max: 4, says: steps),
  Knob('contrast', 'Contrast'),
  Knob('highlights', 'Highlights'),
  Knob('shadows', 'Shadows'),
];
const _more = [Knob('clarity', 'Clarity'), Knob('haze', 'Take haze away')];

/// Places with light and colour of their own.
class LocalTool extends StatelessWidget {
  const LocalTool({
    super.key,
    required this.recipe,
    required this.touch,
    required this.open,
    required this.onOpen,
    required this.onAdd,
    required this.kinds,
    required this.brush,
    required this.onBrush,
    this.busy = false,
    this.trouble,
  });
  final Recipe recipe;
  final Touch touch;
  final int? open;
  final ValueChanged<int?> onOpen;

  /// Adds a place of a kind. Finding the sky or a person takes a moment.
  final ValueChanged<String> onAdd;

  /// What this device can do.
  final List<String> kinds;
  final Brush brush;
  final ValueChanged<Brush> onBrush;
  final bool busy;
  final String? trouble;

  @override
  Widget build(BuildContext context) {
    final all = placesOf(recipe);
    final i = open != null && open! < all.length ? open : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 6,
            children: [
              for (final (n, l) in all.indexed)
                ToolButton(
                  placeKinds[l['kind'] ?? 'circle']!.$2,
                  _name(all, n),
                  on: n == i,
                  onTap: () => onOpen(n == i ? null : n),
                ),
              if (all.isNotEmpty) const SizedBox(width: 6),
              if (all.length < 12)
                for (final k in kinds)
                  ToolButton(
                    k == 'brush' || k == 'circle' || k == 'line' ? Ph.plus : placeKinds[k]!.$2,
                    'Add ${placeKinds[k]!.$1.toLowerCase()}',
                    onTap: busy ? null : () => onAdd(k),
                  ),
            ],
          ),
        ),
        if (busy) const Hint('Looking for it.'),
        if (trouble case final t?) Hint(t),
        if (i == null)
          if (all.isEmpty && !busy && trouble == null)
            const Hint('Light and colour for one part of the photo. Paint it, or put a circle or a line on it.')
          else
            const SizedBox()
        else
          ..._place(context, all, i),
      ],
    );
  }

  static String _name(List<Part> all, int n) {
    final kind = all[n]['kind'] ?? 'circle';
    final same = [
      for (final (i, l) in all.indexed)
        if ((l['kind'] ?? 'circle') == kind) i,
    ];
    final word = placeKinds[kind]!.$1;
    return same.length == 1 ? word : '$word ${same.indexOf(n) + 1}';
  }

  List<Widget> _place(BuildContext context, List<Part> all, int i) {
    final l = all[i];
    final kind = (l['kind'] as String?) ?? 'circle';
    final name = _name(all, i);
    void put(String what, Part to) =>
        touch('$name, ${what.toLowerCase()}', recipe.withEdit('local', [...all]..[i] = to));
    Knobs knobs(String word, List<Knob> of) => Knobs(
      knobs: of,
      value: l.inner(word) ?? const {},
      onChanged: (label, to) => put(label, l.with_(word, to.isEmpty ? null : to)),
    );
    Rail shape(String label, String word, double usual, double min, double max, [String Function(double)? says]) =>
        Rail(
          label: label,
          value: l.number(word, usual).clamp(min, max).toDouble(),
          usual: usual,
          min: min,
          max: max,
          says: says,
          onChanged: (v) => put(label, l.with_(word, tidy(v))),
        );
    return [
      if (kind == 'brush') ...[
        const Hint('Paint over the part you want. Two fingers zoom.'),
        Row(
          spacing: 6,
          children: [
            ToolButton(Ph.paintBrush, 'Paint', on: !brush.wipe, onTap: () => onBrush(brush.copyWith(wipe: false))),
            Flexible(
              child: ToolButton(Ph.eraser, 'Wipe', on: brush.wipe, onTap: () => onBrush(brush.copyWith(wipe: true))),
            ),
          ],
        ),
        Rail(
          label: 'Width of the brush',
          value: brush.size,
          usual: 0.05,
          min: 0.005,
          max: 0.25,
          says: (v) => '${(v * 400).round()}',
          onChanged: (v) => onBrush(brush.copyWith(size: v)),
        ),
        Rail(
          label: 'Soft edge',
          value: brush.soft,
          usual: 0.6,
          onChanged: (v) => onBrush(brush.copyWith(soft: v)),
        ),
        Rail(
          label: 'Flow',
          value: brush.much,
          usual: 1,
          min: 0.05,
          onChanged: (v) => onBrush(brush.copyWith(much: v)),
        ),
      ],
      knobs('light', _light),
      knobs('colour', colourKnobs),
      Knobs(knobs: _more, value: l, onChanged: put),
      if (kind == 'circle') ...[
        shape('Width', 'wide', 0.25, 0.01, 1),
        shape('Height', 'high', 0.25, 0.01, 1),
        shape('Soft edge', 'soft', 0.6, 0, 1),
      ],
      if (kind == 'line') shape('Soft change', 'wide', 0.25, 0.005, 1),
      if (kind == 'circle' || kind == 'line') shape('Turn', 'angle', 0, -180, 180, (v) => '${v.round()}°'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ToolButton(
            Ph.circleHalf,
            'The other part',
            on: l['invert'] == true,
            onTap: () => put('The other part', l.with_('invert', l['invert'] == true ? null : true)),
          ),
          if (kind == 'brush' && ((l['strokes'] as List?)?.isNotEmpty ?? false))
            ToolButton(
              Ph.arrowUUpLeft,
              'Take back a line',
              onTap: () => put('Line taken back', l.with_('strokes', [...l['strokes']! as List]..removeLast())),
            ),
          ToolButton(
            Ph.trash,
            'Take away',
            onTap: () {
              onOpen(null);
              touch('$name taken away', recipe.withEdit('local', [...all]..removeAt(i)));
            },
          ),
        ],
      ),
    ];
  }
}

/// The open place on the photo: a finger moves it, two make it larger and turn it, or a brush paints.
class LocalLayer extends StatefulWidget {
  const LocalLayer({
    super.key,
    required this.lay,
    required this.recipe,
    required this.open,
    required this.onOpen,
    required this.brush,
    required this.touch,
    required this.ratio,
  });
  final Lay lay;
  final Recipe recipe;
  final int? open;
  final ValueChanged<int?> onOpen;
  final Brush brush;
  final Touch touch;

  /// Width to height of the upright negative.
  final double ratio;

  @override
  State<LocalLayer> createState() => _LocalLayerState();
}

class _LocalLayerState extends State<LocalLayer> {
  List<double> _line = const [];
  Offset? _finger;
  Offset _from = Offset.zero;
  Offset _middle = Offset.zero;

  Lay get _lay => widget.lay;
  List<Part> get _all => placesOf(widget.recipe);

  void _put(int i, String what, Part to) => widget.touch(what, widget.recipe.withEdit('local', [..._all]..[i] = to));

  /// Pixels on the screen for one long side of the negative, near a place.
  double _long(Offset at) {
    final r = widget.ratio;
    // A step of a hundredth of the long side, along the width of the negative.
    final d = Offset(0.01 / min(1, r), 0);
    return (_lay.toScreen(at + d) - _lay.toScreen(at)).distance * 100;
  }

  void _paint(Offset p) {
    final n = _lay.toNegative(p);
    setState(() {
      _finger = p;
      _line = [..._line, (n.dx * 10000).round() / 10000, (n.dy * 10000).round() / 10000];
    });
  }

  void _lift(int i, Part l) {
    if (_line.isEmpty) return;
    final b = widget.brush;
    _put(
      i,
      b.wipe ? 'Brush, wiped' : 'Brush, painted',
      l.with_('strokes', [
        ...?(l['strokes'] as List?),
        {'points': _line, 'size': tidy(b.size), 'soft': tidy(b.soft), 'much': tidy(b.much), if (b.wipe) 'wipe': true},
      ]),
    );
    setState(() {
      _line = const [];
      _finger = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final i = widget.open != null && widget.open! < all.length ? widget.open : null;
    final l = i == null ? null : all[i];
    final kind = l?['kind'] ?? 'circle';
    final brush = l != null && kind == 'brush';
    final placed = l != null && (kind == 'circle' || kind == 'line');
    return Focus(
      autofocus: true,
      onKeyEvent: (_, e) {
        final by = switch (e.logicalKey) {
          LogicalKeyboardKey.arrowUp => const Offset(0, -0.01),
          LogicalKeyboardKey.arrowDown => const Offset(0, 0.01),
          LogicalKeyboardKey.arrowLeft => const Offset(-0.01, 0),
          LogicalKeyboardKey.arrowRight => const Offset(0.01, 0),
          _ => null,
        };
        if (e is KeyUpEvent || by == null || !placed) return KeyEventResult.ignored;
        _put(i!, 'Place moved', {...l, 'x': tidy(l.number('x', 0.5) + by.dx), 'y': tidy(l.number('y', 0.5) + by.dy)});
        return KeyEventResult.handled;
      },
      child: OneFinger(
        onTap: (p) {
          if (brush) {
            _paint(p);
            _lift(i!, l);
            return;
          }
          // The place nearest to the finger opens.
          int? near;
          var best = 60.0;
          for (final (n, o) in all.indexed) {
            if (o['kind'] != 'circle' && o['kind'] != 'line' && o['kind'] != null) continue;
            final d = (_lay.toScreen(Offset(o.number('x', 0.5), o.number('y', 0.5))) - p).distance;
            if (d < best) (best, near) = (d, n);
          }
          if (near != null) widget.onOpen(near);
        },
        onStart: (p) {
          if (l == null) return;
          _from = p;
          _middle = Offset(l.number('x', 0.5), l.number('y', 0.5));
          if (brush) _paint(p);
        },
        onMove: (p) {
          if (l == null) return;
          if (brush) return _paint(p);
          if (!placed) return;
          final to = _lay.toNegative(_lay.toScreen(_middle) + p - _from);
          _put(i!, 'Place moved', {...l, 'x': tidy(to.dx.clamp(-0.2, 1.2)), 'y': tidy(to.dy.clamp(-0.2, 1.2))});
        },
        onEnd: () {
          if (brush) _lift(i!, l);
        },
        onCancel: () => setState(() {
          _line = const [];
          _finger = null;
        }),
        child: ClipRect(
          child: CustomPaint(
            size: Size.infinite,
            painter: _PlacePainter(
              lay: _lay,
              all: all,
              open: i,
              long: _long,
              line: _line,
              finger: _finger,
              brush: brush ? widget.brush : null,
              accent: context.yf.accent,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlacePainter extends CustomPainter {
  const _PlacePainter({
    required this.lay,
    required this.all,
    required this.open,
    required this.long,
    required this.line,
    required this.finger,
    required this.brush,
    required this.accent,
  });
  final Lay lay;
  final List<Part> all;
  final int? open;
  final double Function(Offset) long;
  final List<double> line;
  final Offset? finger;
  final Brush? brush;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(lay.hole);
    for (final (i, l) in all.indexed) {
      final kind = l['kind'] ?? 'circle';
      if (kind != 'circle' && kind != 'line') continue;
      final at = Offset(l.number('x', 0.5), l.number('y', 0.5));
      final c = lay.toScreen(at);
      _dot(canvas, c, i == open);
      if (i != open) continue;
      final k = long(at);
      final turn = _angle(at) + l.number('angle') * pi / 180;
      canvas
        ..save()
        ..translate(c.dx, c.dy)
        ..rotate(turn);
      final path = Path();
      if (kind == 'circle') {
        final w = l.number('wide', 0.25) * k, h = l.number('high', 0.25) * k;
        path.addOval(Rect.fromCenter(center: Offset.zero, width: w * 2, height: h * 2));
        final inner = 1 - l.number('soft', 0.6);
        if (inner > 0.03 && inner < 0.97) {
          path.addOval(Rect.fromCenter(center: Offset.zero, width: w * 2 * inner, height: h * 2 * inner));
        }
      } else {
        final w = l.number('wide', 0.25) * k;
        for (final y in [-w, 0.0, w]) {
          path
            ..moveTo(-3000, y)
            ..lineTo(3000, y);
        }
      }
      _thin(canvas, path);
      canvas.restore();
    }
    if (brush case final b? when finger != null) {
      final r = b.size * long(lay.toNegative(finger!));
      final path = Path();
      for (var i = 0; i + 1 < line.length; i += 2) {
        final p = lay.toScreen(Offset(line[i], line[i + 1]));
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      // A single dab is a line of no length, which only a round end shows.
      if (line.length == 2) path.relativeLineTo(0.01, 0);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = r * 2 * (1 - b.soft * 0.4)
          ..color = b.wipe ? Paper.white.withValues(alpha: 0.4) : Paper.mask,
      );
      _thin(canvas, Path()..addOval(Rect.fromCircle(center: finger!, radius: r)));
    }
  }

  /// How the negative is turned on the screen.
  double _angle(Offset at) {
    final d = lay.toScreen(at + const Offset(0.01, 0)) - lay.toScreen(at);
    return atan2(d.dy, d.dx);
  }

  void _dot(Canvas canvas, Offset c, bool on) => canvas
    ..drawCircle(c, on ? 9 : 7, Paint()..color = Paper.black.withValues(alpha: 0.45))
    ..drawCircle(c, on ? 7 : 5.5, Paint()..color = Paper.white)
    ..drawCircle(c, on ? 5 : 3.5, Paint()..color = on ? accent : Paper.black.withValues(alpha: 0.55));

  void _thin(Canvas canvas, Path path) => canvas
    ..drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Paper.black.withValues(alpha: 0.35),
    )
    ..drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = Paper.white.withValues(alpha: 0.95),
    );

  @override
  bool shouldRepaint(_PlacePainter old) => true;
}

/// Covers small spots with what is around them.
class HealTool extends StatelessWidget {
  const HealTool({super.key, required this.recipe, required this.touch, required this.size, required this.onSize});
  final Recipe recipe;
  final Touch touch;
  final double size;
  final ValueChanged<double> onSize;

  static const most = 40;

  @override
  Widget build(BuildContext context) {
    final all = (recipe.edit['heal'] as List?) ?? const [];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Hint(
          all.length >= most
              ? 'That are all the spots one photo can have.'
              : 'Tap dust or a small spot. It is covered with what is around it.',
        ),
        Rail(
          label: 'Size',
          value: size,
          usual: 0.02,
          min: 0.004,
          max: 0.09,
          says: (v) => '${(v * 1000).round()}',
          onChanged: onSize,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ToolButton(
              Ph.arrowUUpLeft,
              'Take back the last one',
              onTap: all.isEmpty
                  ? null
                  : () => touch('Spot taken back', recipe.withEdit('heal', [...all]..removeLast())),
            ),
            ToolButton(
              Ph.trash,
              'All away',
              onTap: all.isEmpty ? null : () => touch('Spots taken away', recipe.withEdit('heal', null)),
            ),
          ],
        ),
      ],
    );
  }
}

class HealLayer extends StatelessWidget {
  const HealLayer({
    super.key,
    required this.lay,
    required this.recipe,
    required this.size,
    required this.ratio,
    required this.onSpot,
    required this.onAway,
  });
  final Lay lay;
  final Recipe recipe;
  final double size;
  final double ratio;

  /// A new spot, in the upright negative.
  final ValueChanged<Offset> onSpot;
  final ValueChanged<int> onAway;

  double _r(Part s) {
    final at = Offset(s.number('x'), s.number('y'));
    final d = lay.toScreen(at + Offset(0.01 / min(1, ratio), 0)) - lay.toScreen(at);
    return d.distance * 100 * s.number('size');
  }

  @override
  Widget build(BuildContext context) {
    final all = [for (final s in (recipe.edit['heal'] as List?) ?? const []) s as Part];
    return MouseRegion(
      cursor: SystemMouseCursors.precise,
      child: OneFinger(
        onTap: (p) {
          if (!lay.hole.contains(p)) return;
          for (final (i, s) in all.indexed) {
            if ((lay.toScreen(Offset(s.number('x'), s.number('y'))) - p).distance < max(_r(s), 12)) return onAway(i);
          }
          onSpot(lay.toNegative(p));
        },
        child: CustomPaint(size: Size.infinite, painter: _SpotsPainter(lay, all, _r)),
      ),
    );
  }
}

class _SpotsPainter extends CustomPainter {
  const _SpotsPainter(this.lay, this.all, this.r);
  final Lay lay;
  final List<Part> all;
  final double Function(Part) r;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in all) {
      final c = lay.toScreen(Offset(s.number('x'), s.number('y')));
      for (final (wide, colour) in [
        (2.6, Paper.black.withValues(alpha: 0.35)),
        (1.2, Paper.white.withValues(alpha: 0.9)),
      ]) {
        canvas.drawCircle(
          c,
          max(r(s), 5),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = wide
            ..color = colour,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SpotsPainter old) => true;
}
