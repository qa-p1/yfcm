import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/edits.dart';
import '../../core/look/extras.dart';
import '../../core/look/pieces.dart';
import '../../core/paper.dart';
import '../../core/recipe.dart';
import '../../core/widgets/rail.dart';
import '../stage.dart';
import 'knobs.dart';

/// Three numbers of a colour or a wheel, with nothing for what is not there.
List<double> numbers(Part of, String word, [int n = 3]) {
  final v = of[word];
  return v is List ? [for (var i = 0; i < n; i++) i < v.length ? (v[i] as num).toDouble() : 0] : List.filled(n, 0);
}

List<double>? _orNone(List<double> v) => v.every((x) => x == 0) ? null : [for (final x in v) tidy(x)];

/// Hue, strength and brightness for each of eight colours. The colour can also be picked in the photo.
class EightTool extends StatelessWidget {
  const EightTool({
    super.key,
    required this.recipe,
    required this.touch,
    required this.open,
    required this.onOpen,
    required this.picking,
    required this.onPick,
  });
  final Recipe recipe;
  final Touch touch;
  final String open;
  final ValueChanged<String> onOpen;

  /// The next tap on the photo picks a colour.
  final bool picking;
  final ValueChanged<bool> onPick;

  static const hues = {
    'red': 27.0, 'orange': 58.0, 'yellow': 104.0, 'green': 143.0, //
    'aqua': 197.0, 'blue': 258.0, 'violet': 303.0, 'pink': 350.0,
  };

  @override
  Widget build(BuildContext context) {
    final all = recipe.edit.inner('colours') ?? const {};
    final v = numbers(all, open);
    final name = Paper.eight[open]!.$1;
    final at = hues[open]!;
    void put(int i, double to) => touch(
      '$name, ${const ['hue', 'strength', 'brightness'][i]}',
      recipe.withEdit('colours', all.with_(open, _orNone([...v]..[i] = to))),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Dots(label: 'Colour', colours: Paper.eight, selected: open, onTap: (c) => onOpen(c!)),
            ),
            const SizedBox(width: 6),
            ToolButton(
              Ph.eyedropper,
              'Pick a colour in the photo',
              wide: false,
              on: picking,
              onTap: () => onPick(!picking),
            ),
          ],
        ),
        if (picking) const Hint('Tap a colour in the photo.'),
        Rail(
          label: 'Hue',
          value: v[0],
          min: -1,
          says: signed,
          colours: [Paper.hue(at - 32), Paper.hue(at), Paper.hue(at + 32)],
          onChanged: (x) => put(0, x),
        ),
        Rail(label: 'Strength', value: v[1], min: -1, says: signed, onChanged: (x) => put(1, x)),
        Rail(label: 'Brightness', value: v[2], min: -1, says: signed, onChanged: (x) => put(2, x)),
      ],
    );
  }
}

/// A short sentence under a tool.
class Hint extends StatelessWidget {
  const Hint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: YfText(text, style: YfType.caption.copyWith(color: context.yf.inkSoft)),
  );
}

/// A tap on the photo, for picking a colour or something grey.
class PickLayer extends StatelessWidget {
  const PickLayer({super.key, required this.lay, required this.onPick});
  final Lay lay;

  /// A place in the upright negative.
  final ValueChanged<Offset> onPick;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.precise,
    child: OneFinger(
      onTap: (p) {
        if (lay.hole.contains(p)) onPick(lay.toNegative(p));
      },
      child: const SizedBox.expand(),
    ),
  );
}

const _wheels = {'shadows': 'Shadows', 'middle': 'Middle', 'lights': 'Highlights'};

/// Colours for the dark, the middle and the light of the print: three wheels, or a split tone.
class ToneTool extends StatefulWidget {
  const ToneTool({super.key, required this.recipe, required this.touch});
  final Recipe recipe;
  final Touch touch;

  @override
  State<ToneTool> createState() => _ToneToolState();
}

class _ToneToolState extends State<ToneTool> {
  late bool _split = widget.recipe.edit.inner('wheels')?.keys.any((k) => k.startsWith('split')) ?? false;
  String _open = 'shadows';

  Part get _all => widget.recipe.edit.inner('wheels') ?? const {};
  void _put(String what, String word, Object? v) =>
      widget.touch(what, widget.recipe.withEdit('wheels', _all.with_(word, v)));

  static final _round = [for (var d = 0; d <= 360; d += 45) Paper.hue(d.toDouble())];

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      YfSegmented<bool>(
        values: const [false, true],
        labels: const ['Wheels', 'Split tone'],
        value: _split,
        onChanged: (v) => setState(() => _split = v),
      ),
      const SizedBox(height: 10),
      if (_split) ..._splits() else ..._three(context),
    ],
  );

  List<Widget> _three(BuildContext context) {
    final v = numbers(_all, _open);
    void put(List<double> to) =>
        _put('${_wheels[_open]}, colour', _open, to[1] == 0 && to[2] == 0 ? null : [for (final x in to) tidy(x)]);
    return [
      Row(
        children: [
          for (final e in _wheels.entries)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _Wheel(
                  label: e.value,
                  value: numbers(_all, e.key),
                  open: e.key == _open,
                  onOpen: () => setState(() => _open = e.key),
                  onChanged: (to) => _put('${e.value}, colour', e.key, [for (final x in to) tidy(x)]),
                ),
              ),
            ),
        ],
      ),
      Rail(
        label: 'Hue',
        value: v[0] % 360,
        max: 360,
        colours: _round,
        says: (x) => '${x.round()}°',
        onChanged: (x) => put([x, max(v[1], 0.001), v[2]]),
      ),
      Rail(label: 'Strength', value: v[1], onChanged: (x) => put([v[0], x, v[2]])),
      Rail(label: 'Brightness', value: v[2], min: -1, says: signed, onChanged: (x) => put([v[0], v[1], x])),
    ];
  }

  List<Widget> _splits() => [
    for (final (word, name) in const [('split_shadows', 'Shadows'), ('split_lights', 'Highlights')]) ...[
      Rail(
        key: ValueKey('$word hue'),
        label: '$name, hue',
        value: numbers(_all, word, 2)[0],
        max: 360,
        colours: _round,
        says: (x) => '${x.round()}°',
        onChanged: (x) => _put('$name, tone', word, [tidy(x), max(numbers(_all, word, 2)[1], 0.001)]),
      ),
      Rail(
        key: ValueKey('$word strength'),
        label: '$name, strength',
        value: numbers(_all, word, 2)[1],
        onChanged: (x) => _put('$name, tone', word, x == 0 ? null : [numbers(_all, word, 2)[0], tidy(x)]),
      ),
    ],
    Rail(
      label: 'Balance',
      value: _all.number('balance'),
      min: -1,
      says: signed,
      onChanged: (x) => _put('Balance', 'balance', x == 0 ? null : tidy(x)),
    ),
  ];
}

/// A wheel of hues: away from the middle is stronger.
class _Wheel extends StatelessWidget {
  const _Wheel({
    required this.label,
    required this.value,
    required this.open,
    required this.onOpen,
    required this.onChanged,
  });
  final String label;
  final List<double> value;
  final bool open;
  final VoidCallback onOpen;
  final ValueChanged<List<double>> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Semantics(
      button: true,
      selected: open,
      label: YfWords.of('$label, hue ${value[0].round()} degrees, strength ${(value[1] * 100).round()}'),
      excludeSemantics: true,
      onTap: onOpen,
      child: Column(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(
                builder: (context, box) {
                  final r = box.maxWidth / 2;
                  void move(Offset at) {
                    final d = (at - Offset(r, r)) / (r * 0.86);
                    final far = min(d.distance, 1.0);
                    // A small place in the middle is no colour at all.
                    onChanged([atan2(-d.dy, d.dx) * 180 / pi % 360, far < 0.06 ? 0 : far, value[2]]);
                  }

                  return GestureDetector(
                    onPanDown: (_) => onOpen(),
                    onPanUpdate: (d) => move(d.localPosition),
                    onTapUp: (d) => move(d.localPosition),
                    onDoubleTap: () => onChanged([0, 0, 0]),
                    child: CustomPaint(painter: _WheelPainter(value, p.ink, p.raised, open ? p.accent : null)),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 4),
          YfText(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: YfType.small.copyWith(color: open ? p.accentText : p.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter(this.value, this.ink, this.ground, this.ring);
  final List<double> value;
  final Color ink;
  final Color ground;
  final Color? ring;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2 * 0.86;
    final all = Rect.fromCircle(center: c, radius: r);
    canvas
      ..drawCircle(
        c,
        r,
        Paint()
          ..shader = SweepGradient(
            // Hues go against the clock, as on paper.
            colors: [for (var d = 360; d >= 0; d -= 30) Paper.hue(d.toDouble())],
          ).createShader(all),
      )
      ..drawCircle(
        c,
        r,
        Paint()..shader = RadialGradient(colors: [ground, ground.withValues(alpha: 0)]).createShader(all),
      )
      ..drawCircle(
        c,
        r + 3,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = ring == null ? 1 : 2.5
          ..color = ring ?? ink.withValues(alpha: 0.2),
      );
    final a = value[0] * pi / 180;
    final at = c + Offset(cos(a), -sin(a)) * r * value[1];
    canvas
      ..drawCircle(at, 8, Paint()..color = Paper.black.withValues(alpha: 0.5))
      ..drawCircle(at, 6.5, Paint()..color = Paper.white)
      ..drawCircle(at, 4.5, Paint()..color = value[1] > 0 ? Paper.hue(value[0]) : ground);
  }

  @override
  bool shouldRepaint(_WheelPainter old) => '${old.value}' != '$value' || old.ring != ring;
}
