import 'package:flutter/widgets.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';

/// Everything that a camera can do, in a few words each, the most special first. It is read from its numbers, so it is
/// never more than what the engine does.
List<(IconData, String)> traits(Camera c) {
  double n(String k, [double usual = 0]) => ((c.p[k] as num?) ?? usual).toDouble();
  final px = n('px').round();
  return [
    ...switch (c.mode) {
      'wiggle' => [(Ph.images, 'Four lenses')],
      'sweep' => [(Ph.panorama, 'Very wide')],
      'four in one' => [(Ph.gridFour, 'Four in one')],
      'long' => [(Ph.hourglass, 'Slow and soft')],
      'double' => [(Ph.intersect, 'Dreams in layers')],
      _ => const <(IconData, String)>[],
    },
    ...switch (c.lens) {
      'prism' => [(Ph.triangle, 'Glass prism')],
      'star' => [(Ph.starFour, 'Lights become stars')],
      'mirrors' => [(Ph.asterisk, 'Mirrors inside')],
      _ => const <(IconData, String)>[],
    },
    if (n('fish') > 60) (Ph.eye, 'Round eye') else if (n('fish') > 0) (Ph.eye, 'Bent lens'),
    if (c.frame != null)
      ...switch (c.frame!) {
        final f when f.startsWith('instant') || f == 'peel' => [(Ph.imageSquare, 'Instant paper')],
        'film holes' => [(Ph.filmStrip, 'Holes of the film')],
        'half' => [(Ph.columns, 'Two in one frame')],
        'grid 4' => const [],
        'circle' => [(Ph.circle, 'Round picture')],
        'plate' => [(Ph.frameCorners, 'Edges of a plate')],
        'deckle' => [(Ph.frameCorners, 'Cut paper edge')],
        _ => [(Ph.frameCorners, 'Film gate')],
      },
    if (n('sat', 100) >= 124) (Ph.paintBrushBroad, 'Strong colour'),
    if (n('sat', 100) <= 70 && n('mono') == 0) (Ph.drop, 'Pale colour'),
    if (n('con') >= 90) (Ph.circleHalfTilt, 'Hard contrast') else if (n('con') <= 0) (Ph.cloud, 'Very soft light'),
    if (n('mono') > 0 && c.id != 'pocket4') (Ph.circleHalf, 'Black and white'),
    if (n('pal') > 0) (Ph.palette, '${n('pal').round()} steps of colour'),
    if (px > 0)
      (Ph.dotsNine, px < 1000 ? 'Only $px pixels' : '${(px * px * 0.75 / 1e6).toStringAsFixed(1)} megapixels'),
    if (n('halo') >= 20) (Ph.record, 'Red rings round lights'),
    if (n('leak') > 0) (Ph.sunHorizon, 'Light leaks'),
    if (n('grain') >= 60)
      (Ph.grains, 'Coarse grain')
    else if (n('grain') >= 20)
      (Ph.grains, 'Film grain')
    else if (px == 0 && n('grain') > 0)
      (Ph.grains, 'Fine grain'),
    if (n('temp') >= 14) (Ph.sun, 'Warm light') else if (n('temp') <= -14) (Ph.snowflake, 'Cool light'),
    if (n('glow') >= 40 || n('mist') >= 40) (Ph.sparkle, 'Glow'),
    if (n('bleed') > 0) (Ph.cassetteTape, 'Colour that runs'),
    if (n('dust') >= 20 || n('scr') > 0) (Ph.broom, 'Dust and scratches'),
    if (n('vig') >= 45) (Ph.circleDashed, 'Dark edges'),
    if (n('split') > 0) (Ph.rainbow, 'Colour edges'),
    ...switch (c.flash) {
      'hard' => [(Ph.lightning, 'Hard flash')],
      'soft' => [(Ph.lightning, 'Soft flash')],
      'colour' => [(Ph.lightning, 'Coloured flash')],
      'screen' => [(Ph.lightning, 'The screen lights')],
      'lamp' => [(Ph.flashlight, 'Lamp')],
      _ => const <(IconData, String)>[],
    },
    if (c.stamp != null) (Ph.calendarBlank, c.stamp == 'tape' ? 'Recorder text' : 'Date in ${c.stamp}'),
    if (c.aspect != null)
      (
        Ph.crop,
        switch (c.aspect) {
          '1:1' => 'Square',
          '65:24' => 'Two pictures wide',
          '2.39' => 'Cinema wide',
          _ => c.aspect!.split('x ').last,
        },
      ),
    if (c.fps != null) (Ph.filmReel, '${c.fps!.round()} frames a second'),
  ];
}
