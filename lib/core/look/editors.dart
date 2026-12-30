import 'package:material_ui/material_ui.dart';

import '../paper.dart';
import 'extras.dart';
import 'pieces.dart';

// The editors for glass, texture and flash. They know nothing about a camera or a shot: they get a part of a recipe and
// hand back a new one, so the camera page and the editor of old photos show the very same ones.

String _degrees(double v) => '${v.round()}°';
String _signed(double v) => v == 0 ? '0' : '${v > 0 ? '+' : '−'}${(v.abs() * 100).round()}';

const _angle = 'Angle';

final glassEffects = <Effect>[
  const Effect(
    'Fisheye',
    on: {
      'fish': {'much': 0.5, 'round': false},
    },
    specs: [
      Slide('fish.much', 'Bend'),
      Pick('fish.round', 'Picture', {false: 'Full', true: 'Round'}),
    ],
  ),
  const Effect(
    'Star',
    on: {
      'star': {'rays': 4, 'long': 0.5, 'angle': 45.0, 'much': 0.7},
    },
    specs: [
      Pick('star.rays', 'Rays', {4: '4', 6: '6', 8: '8'}),
      Slide('star.long', 'Length'),
      Slide('star.angle', _angle, usual: 45, max: 90, says: _degrees),
      Slide('star.much', 'Strength', usual: 0.7),
    ],
  ),
  const Effect('Sparkle', on: {'sparkle': 0.6}, specs: [Slide('sparkle', 'Strength', usual: 0.6)]),
  const Effect(
    'Prism',
    target: 'prism',
    on: {
      'prism': {'kind': 'double', 'x': 0.5, 'y': 0.5, 'angle': 20.0, 'much': 0.6},
    },
    specs: [
      Pick('prism.kind', 'Kind', {'double': 'Double', 'rainbow': 'Rainbow', 'split': 'Split', 'facets': 'Facets'}),
      Slide('prism.much', 'Strength', usual: 0.6),
      Slide('prism.angle', _angle, usual: 20, min: -180, max: 180, says: _degrees),
    ],
  ),
  const Effect(
    'Mirrors',
    target: 'mirrors',
    on: {
      'mirrors': {'count': 6, 'x': 0.5, 'y': 0.5, 'angle': 0.0},
    },
    specs: [
      Slide('mirrors.count', 'Mirrors', usual: 6, min: 3, max: 12, step: 1),
      Slide('mirrors.angle', 'Turn', usual: 0, min: -180, max: 180, says: _degrees),
    ],
  ),
  const Effect(
    'Tilt-shift',
    target: 'tilt',
    on: {
      'tilt': {'kind': 'line', 'x': 0.5, 'y': 0.55, 'wide': 0.16, 'angle': 0.0, 'much': 0.6},
    },
    specs: [
      Pick('tilt.kind', 'Sharp part', {'line': 'Line', 'circle': 'Circle'}),
      Slide('tilt.wide', 'Width', usual: 0.16, max: 0.5),
      Slide('tilt.much', 'Blur', usual: 0.6),
      Slide('tilt.angle', _angle, usual: 0, min: -90, max: 90, says: _degrees),
      Pick('tilt.small', 'Colours', {false: 'As they are', true: 'Small world'}),
    ],
  ),
  const Effect(
    'Colour glass',
    on: {
      'colour': {'colour': '#ffcc22', 'much': 0.8},
    },
    specs: [Tone('colour.colour', 'Glass', Paper.glasses), Slide('colour.much', 'Strength', usual: 0.8)],
  ),
  const Effect(
    'Sky glass',
    target: 'graded',
    on: {
      'graded': {'colour': '#3a62a8', 'much': 0.7, 'at': 0.45, 'edge': 0.35, 'angle': 0.0},
    },
    specs: [
      Tone('graded.colour', 'Glass', Paper.skies),
      Slide('graded.much', 'Strength', usual: 0.7),
      Slide('graded.edge', 'Soft edge', usual: 0.35),
      Slide('graded.angle', _angle, usual: 0, min: -180, max: 180, says: _degrees),
    ],
  ),
  const Effect('Polariser', on: {'polar': 0.7}, specs: [Slide('polar', 'Strength', usual: 0.7)]),
  const Effect('Swirl', on: {'swirl': 0.7}, specs: [Slide('swirl', 'Strength', usual: 0.7)]),
  const Effect('Soap bubbles', on: {'bubbles': 0.7}, specs: [Slide('bubbles', 'Strength', usual: 0.7)]),
  const Effect('Soft portrait', on: {'portrait': 0.5}, specs: [Slide('portrait', 'Strength')]),
  const Effect('Dreamy', on: {'dream': 0.5}, specs: [Slide('dream', 'Strength')]),
  const Effect(
    'Wide film',
    on: {
      'cine': {'ovals': 0.5, 'streaks': 0.5, 'colour': '#4a7dff'},
    },
    specs: [
      Slide('cine.streaks', 'Streaks'),
      Slide('cine.ovals', 'Oval lights'),
      Tone('cine.colour', 'Colour of streaks', Paper.streaks),
    ],
  ),
  Effect(
    'Unsqueeze',
    on: const {'unsqueeze': 1.33},
    specs: [
      Slide('unsqueeze', 'For a front lens', usual: 1.33, min: 1.1, max: 2, says: (v) => '${v.toStringAsFixed(2)}×'),
    ],
  ),
];

final textureEffects = <Effect>[
  const Effect(
    'Grain',
    on: {
      'grain': {'much': 0.4, 'size': 0.3, 'colour': 0.25},
    },
    specs: [
      Slide('grain.much', 'Strength', usual: 0.4),
      Slide('grain.size', 'Size', usual: 0.3),
      Slide('grain.colour', 'Colour', usual: 0.25),
    ],
  ),
  const Effect('Halation', on: {'halation': 0.5}, specs: [Slide('halation', 'Red rings')]),
  const Effect('Bloom', on: {'bloom': 0.5}, specs: [Slide('bloom', 'Glow')]),
  Effect(
    'Mist',
    on: const {
      'mist': {'kind': 'black', 'step': 0.25},
    },
    specs: [
      const Pick('mist.kind', 'Glass', {'black': 'Black', 'white': 'White', 'glow': 'Glow'}),
      Pick('mist.step', 'Strength', {0.125: '⅛', 0.25: '¼', 0.5: '½', 0.75: '¾', 1.0: '1'}),
    ],
  ),
  const Effect(
    'Light leaks',
    on: {
      'leaks': {'much': 0.6, 'place': 'any', 'colour': 'warm'},
    },
    specs: [
      Slide('leaks.much', 'Strength', usual: 0.6),
      Pick('leaks.place', 'Place', {
        'any': 'Anywhere',
        'left': 'Left',
        'right': 'Right',
        'top': 'Top',
        'bottom': 'Bottom',
        'corner': 'Corner',
        'across': 'Across',
      }),
      Pick('leaks.colour', 'Colour', {
        'warm': 'Warm',
        'red': 'Red',
        'pink': 'Pink',
        'gold': 'Gold',
        'blue': 'Blue',
        'rainbow': 'Rainbow',
      }),
    ],
  ),
  const Effect(
    'Dust',
    on: {'dust': 0.4, 'hair': 0.2, 'scratches': 0.2},
    specs: [
      Slide('dust', 'Dust', usual: 0),
      Slide('hair', 'Hair', usual: 0),
      Slide('scratches', 'Scratches', usual: 0),
    ],
  ),
  const Effect(
    'Edges',
    on: {
      'edges': {'much': 0.4, 'round': 0.0},
    },
    specs: [
      Slide('edges.much', 'Lighter or darker', usual: 0, min: -1, says: _signed),
      Slide('edges.round', 'Round', usual: 0),
    ],
  ),
  const Effect(
    'Fade',
    on: {'fade': 0.4, 'yellow': 0.2},
    specs: [Slide('fade', 'Matt blacks', usual: 0), Slide('yellow', 'Yellowed whites', usual: 0)],
  ),
  const Effect(
    'Paper',
    on: {'paper': 0.5, 'folds': 0.0},
    specs: [Slide('paper', 'Paper', usual: 0), Slide('folds', 'Folds', usual: 0)],
  ),
  Effect(
    'Expired',
    on: const {'years': 10.0},
    specs: [
      Slide(
        'years',
        'Years in the drawer',
        usual: 0,
        max: 40,
        step: 1,
        says: (v) => v.round() == 1 ? '1 year' : '${v.round()} years',
      ),
    ],
  ),
  Effect(
    'Push',
    on: const {'push': 1.0},
    specs: [
      Slide(
        'push',
        'Steps in the developer',
        usual: 0,
        min: -2,
        max: 3,
        says: (v) => v == 0 ? '0' : '${v > 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)}',
      ),
    ],
  ),
  const Effect(
    'Digital',
    on: {
      'digital': {'noise': 0.4, 'hard': 0.3},
    },
    specs: [
      Slide('digital.noise', 'Colour noise', usual: 0),
      Slide('digital.hard', 'Hard edges', usual: 0),
      Slide('digital.blocks', 'Blocks', usual: 0),
      Slide('digital.lines', 'Lines', usual: 0),
      Slide('digital.dead', 'Dead pixels', usual: 0),
      Slide('digital.smear', 'Lines at lamps', usual: 0),
    ],
  ),
  const Effect(
    'Tape',
    on: {
      'tape': {'tracking': 0.4, 'run': 0.4},
    },
    specs: [
      Slide('tape.tracking', 'Tracking', usual: 0),
      Slide('tape.dropouts', 'Dropouts', usual: 0),
      Slide('tape.run', 'Running colour', usual: 0),
      Slide('tape.head', 'Noise at the bottom', usual: 0),
    ],
  ),
  Effect(
    'Pixels',
    on: const {
      'pixels': {'across': 200.0, 'palette': <String>[], 'dots': true},
    },
    specs: [
      const Slide('pixels.across', 'Pixels across', usual: 200, min: 48, max: 640, step: 4),
      Pick('pixels.palette', 'Colours', {for (final e in palettes.entries) e.value: e.key}),
      const Pick('pixels.dots', 'Between two colours', {true: 'Dots', false: 'Flat'}),
    ],
  ),
];

/// Glass in front of the lens.
class GlassEditor extends StatelessWidget {
  const GlassEditor({super.key, required this.value, required this.onChanged});
  final Part? value;
  final ValueChanged<Part?> onChanged;

  @override
  Widget build(BuildContext context) =>
      EffectsEditor(label: 'Glass', effects: glassEffects, value: value, onChanged: onChanged);
}

/// What the film, the sensor, the tape and time do.
class TextureEditor extends StatelessWidget {
  const TextureEditor({super.key, required this.value, required this.onChanged});
  final Part? value;
  final ValueChanged<Part?> onChanged;

  @override
  Widget build(BuildContext context) =>
      EffectsEditor(label: 'Texture', effects: textureEffects, value: value, onChanged: onChanged);
}

/// The light of a flash, with coloured glass in front of it.
class FlashEditor extends StatelessWidget {
  const FlashEditor({super.key, required this.value, required this.onChanged});
  final Part? value;
  final ValueChanged<Part?> onChanged;

  @override
  Widget build(BuildContext context) {
    final v = value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Chips<String>(
          label: 'Light of a flash',
          values: const {'none': 'None', 'hard': 'Hard', 'soft': 'Soft', 'screen': 'Screen', 'lamp': 'Lamp'},
          selected: (v?['kind'] as String?) ?? 'none',
          onTap: (k) => onChanged(k == 'none' ? null : {...?v, 'kind': k, 'much': v?['much'] ?? 1.0}),
        ),
        if (v != null) ...[
          Dots(
            label: 'Colour',
            colours: Paper.gels,
            selected: (v['colour'] as String?) ?? 'white',
            onTap: (c) => onChanged(v.with_('colour', c)),
          ),
          Dots(
            label: 'Other half',
            first: 'The same',
            colours: Paper.gels,
            selected: v['second'] as String?,
            onTap: (c) => onChanged(v.with_('second', c)),
          ),
          Specs(specs: const [Slide('much', 'Strength', usual: 1)], value: v, onChanged: onChanged),
        ],
      ],
    );
  }
}
