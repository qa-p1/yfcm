import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/look/extras.dart';
import '../core/paper.dart';
import '../core/widgets/rail.dart';

/// One number of a camera, as `docs/engine.md` names it.
@immutable
class Knob {
  const Knob(
    this.key,
    this.label, {
    this.min = 0,
    this.max = 100,
    this.usual = 0,
    this.part,
    this.step = 1,
    this.colours,
    this.says,
  });
  final String key;
  final String label;
  final double min;
  final double max;

  /// What does nothing.
  final double usual;

  /// Which one, for a key that holds two or three numbers.
  final int? part;
  final double step;
  final List<Color>? colours;
  final String Function(double)? says;

  static const _pairs = {
    'mw': <num>[30, 59, 11],
  };

  List<num> _all(Part p) => switch (p[key]) {
    final List l when l.length > part! => l.cast<num>(),
    _ => _pairs[key] ?? const [0, 0],
  };

  double read(Part p) => (part == null ? p.number(key, usual) : _all(p)[part!].toDouble()).clamp(min, max).toDouble();

  /// The value that stands in the camera afterwards, or null when nothing is left of it.
  Object? write(Part p, double v) {
    final to = (v / step).round() * step;
    final n = step >= 1 ? to.round() : (to * 1000).round() / 1000;
    if (part == null) return n == usual ? null : n;
    final all = [..._all(p)]..[part!] = n;
    final plain = _pairs[key] ?? const [0, 0];
    for (var i = 0; i < all.length; i++) {
      if (all[i] != plain[i]) return all;
    }
    return null;
  }
}

String _signed(double v) => v == 0 ? '0' : '${v > 0 ? '+' : '−'}${v.abs().round()}';
String _degrees(double v) => '${_signed(v)}°';
String _steps(double v) => v == 0 ? '0' : '${v > 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)}';
String _pixels(double v) => v == 0 ? 'Film' : '${v.round()}';
String _wall(double v) => v == 0 ? 'All' : '${v.round()}';

/// Every number of the engine, in groups that fit under a thumb.
const knobGroups = <(String, IconData, List<Knob>)>[
  (
    'Light',
    Ph.sun,
    [
      Knob('ev', 'Exposure', min: -3, max: 3, step: 0.1, says: _steps),
      Knob('con', 'Contrast', min: -100, max: 150, says: _signed),
      Knob('gam', 'Middle', min: 0.5, max: 2, usual: 1, step: 0.05, says: _gamma),
      Knob('lo', 'Pale black', max: 40),
      Knob('hi', 'White', min: 60, usual: 100),
    ],
  ),
  (
    'Colour',
    Ph.dropHalf,
    [
      Knob('temp', 'Warmth', min: -100, max: 100, says: _signed, colours: Paper.warmth),
      Knob('tint', 'Tint', min: -100, max: 100, says: _signed, colours: Paper.tint),
      Knob('sat', 'Strength', max: 200, usual: 100),
      Knob('mono', 'Black and white', max: 1, says: _onOff),
      Knob('mw', 'Red light it sees', max: 100, usual: 30, part: 0),
      Knob('mw', 'Green light it sees', max: 100, usual: 59, part: 1),
      Knob('mw', 'Blue light it sees', max: 100, usual: 11, part: 2),
    ],
  ),
  (
    'Hues',
    Ph.palette,
    [
      Knob('red', 'Red, hue', min: -120, max: 120, part: 0, says: _degrees),
      Knob('red', 'Red, strength', min: -100, max: 100, part: 1, says: _signed),
      Knob('green', 'Green, hue', min: -120, max: 120, part: 0, says: _degrees),
      Knob('green', 'Green, strength', min: -100, max: 100, part: 1, says: _signed),
      Knob('blue', 'Blue, hue', min: -120, max: 120, part: 0, says: _degrees),
      Knob('blue', 'Blue, strength', min: -100, max: 100, part: 1, says: _signed),
    ],
  ),
  (
    'Tones',
    Ph.circlesThree,
    [
      Knob('sh', 'Shadows, green to red', min: -120, max: 120, part: 0, says: _signed),
      Knob('sh', 'Shadows, blue to yellow', min: -120, max: 120, part: 1, says: _signed),
      Knob('mid', 'Middle, green to red', min: -120, max: 120, part: 0, says: _signed),
      Knob('mid', 'Middle, blue to yellow', min: -120, max: 120, part: 1, says: _signed),
      Knob('hl', 'Highlights, green to red', min: -120, max: 120, part: 0, says: _signed),
      Knob('hl', 'Highlights, blue to yellow', min: -120, max: 120, part: 1, says: _signed),
    ],
  ),
  (
    'Lens',
    Ph.aperture,
    [
      Knob('soft', 'Soft'),
      Knob('vig', 'Dark corners'),
      Knob('ca', 'Colour edges'),
      Knob('fish', 'Round as a fish eye'),
      Knob('split', 'Colours apart'),
    ],
  ),
  ('Glow', Ph.sparkle, [Knob('glow', 'Glow'), Knob('halo', 'Red ring around lamps', max: 150), Knob('mist', 'Mist')]),
  (
    'Film',
    Ph.filmStrip,
    [
      Knob('grain', 'Grain'),
      Knob('gs', 'Size of the grain', min: 4, max: 40, usual: 12),
      Knob('dust', 'Dust'),
      Knob('scr', 'Scratches'),
      Knob('leak', 'Light leaks'),
    ],
  ),
  (
    'Sensor',
    Ph.cpu,
    [
      Knob('px', 'Pixels along the long side', max: 4000, step: 10, says: _pixels),
      Knob('sharp', 'Sharp edges'),
      Knob('cn', 'Colour noise'),
      Knob('pal', 'Steps of each colour', max: 12, says: _wall),
      Knob('hard', 'Pixels with hard edges', max: 1, says: _onOff),
    ],
  ),
  (
    'Tape',
    Ph.cassetteTape,
    [Knob('bleed', 'Running colours'), Knob('jit', 'Lines that shake'), Knob('scan', 'Lines of the screen')],
  ),
];

String _gamma(double v) => v.toStringAsFixed(2);
String _onOff(double v) => v == 0 ? 'Off' : 'On';

/// The sliders of one group.
class KnobGroup extends StatelessWidget {
  const KnobGroup({super.key, required this.knobs, required this.p, required this.onChanged, required this.onEnd});
  final List<Knob> knobs;
  final Part p;
  final void Function(String key, Object? value) onChanged;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final k in knobs)
        // What a black and white film sees is only asked when it is one.
        if (k.key != 'mw' || p.number('mono') > 0)
          Rail(
            key: ValueKey('${k.key} ${k.part}'),
            label: k.label,
            value: k.read(p),
            usual: k.usual,
            min: k.min,
            max: max(k.max, k.min + 0.001),
            colours: k.colours,
            says: k.says ?? (v) => '${v.round()}',
            onChanged: (v) {
              final to = k.write(p, v);
              if ('$to' != '${p[k.key]}') onChanged(k.key, to);
            },
            onEnd: (_) => onEnd(),
          ),
    ],
  );
}
