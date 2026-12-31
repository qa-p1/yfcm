import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/look/pieces.dart';
import '../core/own_cameras.dart';
import '../core/paper.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';

String _word(String s) => '${s[0].toUpperCase()}${s.substring(1)}';

/// A camera that is only a body, for a drawing.
Camera bodyCamera(List<Object?> body) => Own('own-body', {'name': 'Body', 'body': body}).camera;

/// Picks the body of an own camera: any shape, any material, and two colours.
class BodyChoice extends ConsumerStatefulWidget {
  const BodyChoice({super.key, required this.body, required this.onChanged, this.first = const []});

  /// Shape, material, two colours and a word, as in the camera file.
  final List<Object?> body;
  final ValueChanged<List<Object?>> onChanged;

  /// Colours that suit it, before the others: those of the photo it was taken from.
  final List<String> first;

  @override
  ConsumerState<BodyChoice> createState() => _BodyChoiceState();
}

class _BodyChoiceState extends ConsumerState<BodyChoice> {
  /// Which of the two colours is mixed by hand, or 0.
  int _mix = 0;

  String _at(int i) => '${widget.body[i]}';
  void _put(int i, String v) => widget.onChanged([...widget.body]..[i] = v);

  @override
  Widget build(BuildContext context) {
    final parts = ref.watch(bodyPartsProvider);
    final picture = ref.watch(bodyPictureProvider);
    final p = context.yf;
    final words = MediaQuery.textScalerOf(context).scale(18);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Named(
          label: 'Shape',
          child: SizedBox(
            height: 78 + words,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: parts.shapes.length,
              itemExtent: 96,
              controller: ScrollController(
                initialScrollOffset: (parts.shapes.indexOf(_at(0)) * 96.0 - 96).clamp(0, double.infinity),
              ),
              itemBuilder: (_, i) {
                final s = parts.shapes[i], on = s == _at(0);
                return Tap(
                  label: 'Shape, $s',
                  selected: on,
                  round: 14,
                  tip: false,
                  onTap: () => _put(0, s),
                  child: AnimatedContainer(
                    duration: pace(context, 160),
                    width: 90,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: on ? p.accentSoft : p.ink.withValues(alpha: 0),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        picture(bodyCamera([s, _at(1), _at(2), _at(3), '']), 76),
                        YfText(
                          _word(s),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: YfType.small.copyWith(color: on ? p.accentText : p.inkSoft),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        Named(
          label: 'Material',
          child: Chips<String>(
            label: 'Material',
            values: {for (final m in parts.stuff) m: _word(m)},
            selected: _at(1),
            onTap: (m) => _put(1, m),
          ),
        ),
        for (final (i, name) in const [(2, 'Colour'), (3, 'Second colour')]) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Dots(
                  label: name,
                  colours: Dots.of({
                    for (final (n, c) in widget.first.indexed) c: 'From the photo, ${n + 1}',
                    ...Paper.bodies,
                  }),
                  selected: _at(i).toLowerCase(),
                  onTap: (c) => _put(i, c!),
                ),
              ),
              const SizedBox(width: 6),
              Tap(
                label: 'Mix ${name.toLowerCase()}',
                selected: _mix == i,
                round: 14,
                onTap: () => setState(() => _mix = _mix == i ? 0 : i),
                child: Icon(Ph.slidersHorizontal, size: 20, color: _mix == i ? p.accentText : p.inkSoft),
              ),
            ],
          ),
          AnimatedSize(
            duration: pace(context, 200),
            curve: YfMotion.curve,
            child: _mix == i ? _Mixer(colour: _at(i), onChanged: (c) => _put(i, c)) : const SizedBox(width: 9999),
          ),
        ],
      ],
    );
  }
}

/// Any colour, by hue, strength and brightness.
class _Mixer extends StatefulWidget {
  const _Mixer({required this.colour, required this.onChanged});
  final String colour;
  final ValueChanged<String> onChanged;

  @override
  State<_Mixer> createState() => _MixerState();
}

class _MixerState extends State<_Mixer> {
  // Grey and black have no hue, so what the sliders say is kept here.
  late var _c = HSVColor.fromColor(Paper.read(widget.colour));

  @override
  void didUpdateWidget(_Mixer old) {
    super.didUpdateWidget(old);
    if (widget.colour.toLowerCase() != Paper.write(_c.toColor())) _c = HSVColor.fromColor(Paper.read(widget.colour));
  }

  void _put(HSVColor c) {
    setState(() => _c = c);
    widget.onChanged(Paper.write(c.toColor()));
  }

  @override
  Widget build(BuildContext context) {
    Color hue(double h) => HSVColor.fromAHSV(1, h % 360, 0.8, 0.9).toColor();
    return Column(
      children: [
        Rail(
          label: 'Hue',
          value: _c.hue,
          max: 360,
          says: (v) => '${v.round()}°',
          colours: [for (var h = 0.0; h <= 360; h += 45) hue(h)],
          onChanged: (v) => _put(_c.withHue(v % 360)),
        ),
        Rail(
          label: 'Strength',
          value: _c.saturation,
          colours: [_c.withSaturation(0).toColor(), _c.withSaturation(1).toColor()],
          onChanged: (v) => _put(_c.withSaturation(v)),
        ),
        Rail(
          label: 'Brightness',
          value: _c.value,
          colours: [_c.withValue(0.05).toColor(), _c.withValue(1).toColor()],
          onChanged: (v) => _put(_c.withValue(v)),
        ),
      ],
    );
  }
}

/// A body that suits a photo: its strongest colour outside, and a dark or light one with it.
List<Object> bodyFor(List<String> colours, List<String> shapes) {
  if (colours.isEmpty) return Own.usualBody;
  final all = [for (final c in colours) HSVColor.fromColor(Paper.read(c))];
  final strong = all.reduce((a, b) => a.saturation * a.value >= b.saturation * b.value ? a : b);
  // Never so dark or pale that its form is not seen.
  final main = strong.withValue(strong.value.clamp(0.42, 0.88)).withSaturation(strong.saturation.clamp(0.15, 0.85));
  final sum = colours.join().codeUnits.fold(7, (a, b) => (a * 31 + b) & 0xFFFFFF);
  // Those that one knows as cameras. The rest is there to be chosen.
  final kinds = [
    for (final s in const ['compact', 'compact35', 'rangefinder', 'slr', 'instant', 'box', 'toy', 'slider'])
      if (shapes.contains(s)) s,
  ];
  return [
    kinds.isEmpty ? 'compact' : kinds[sum % kinds.length],
    const ['gloss', 'leather', 'satin'][sum ~/ 8 % 3],
    Paper.write(main.toColor()),
    main.value > 0.6 ? '#2a2a2e' : '#ece6da',
    '',
  ];
}

/// Asks for the name and the body of a new camera. Null when the person went back.
Future<Map<String, Object?>?> askCamera(
  BuildContext context, {
  required Map<String, Object?> json,
  List<String> colours = const [],
}) => showYfSheet<Map<String, Object?>>(
  context,
  builder: (_) => _Keep(json: json, colours: colours),
);

class _Keep extends ConsumerStatefulWidget {
  const _Keep({required this.json, required this.colours});
  final Map<String, Object?> json;
  final List<String> colours;

  @override
  ConsumerState<_Keep> createState() => _KeepState();
}

class _KeepState extends ConsumerState<_Keep> {
  late final _name = TextEditingController(text: '${widget.json['name'] ?? ''}');
  late var _body = [...(widget.json['body'] as List? ?? Own.usualBody)];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _go() {
    final n = _name.text.trim();
    Navigator.pop(context, <String, Object?>{'name': n.isEmpty ? 'My camera' : n, 'body': _body});
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Center(child: ref.watch(bodyPictureProvider)(bodyCamera(_body), 168)),
      const SizedBox(height: 10),
      YfField(controller: _name, hint: 'Its name', onSubmitted: (_) => _go()),
      BodyChoice(body: _body, first: widget.colours, onChanged: (b) => setState(() => _body = b)),
      const SizedBox(height: 18),
      YfPrimaryButton(label: 'Keep this camera', icon: Ph.check, onTap: _go),
    ],
  );
}
