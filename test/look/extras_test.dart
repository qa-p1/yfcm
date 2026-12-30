import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/look/extras.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/shooter.dart';

void main() {
  final all = {for (final c in readCameras(File('assets/cameras.jsonl').readAsStringSync())) c.id: c};
  final now = DateTime(2026, 12, 30, 20, 14, 9);

  test('a camera brings its own date, paper and glass', () {
    Map<String, Object?> rest(String id, [Part own = const {}]) =>
        recipeFor(all[id]!, {'extras': own}, seed: 1, now: now).rest;
    expect(rest('ruby')['stamp'], {'style': 'orange', 'date': '2026-12-30T20:14'});
    expect(rest('snap')['frame'], {'kind': 'square'});
    expect((rest('blackout')['frame']! as Part)['paper'], '#17161a');
    expect((rest('prism')['glass']! as Part).keys, ['prism']);
    expect((rest('sparkle')['glass']! as Part).keys, containsAll(['star', 'sparkle']));
    // A camera without any of it has a recipe as before.
    expect(rest('linen').keys, ['flash']);
    expect(rest('linen')['flash'], 'soft');
  });

  test('every frame of a camera has a name that the engine knows', () {
    final frames = {
      for (final c in all.values)
        if (c.frame != null) Usual.of(c, Extra.frame)!['kind'],
    };
    expect(frames, {
      'square', 'mini', 'wide', 'classic', 'peel', 'plate', 'half', 'circle', 'grid', 'print', 'gate', 'holes', //
    });
  });

  test('the person can change each part, take it away and go back', () {
    final ruby = all['ruby']!;
    var e = const Extras({});
    expect(e.on(ruby, Extra.stamp), {'style': 'orange'});
    e = e.put(Extra.stamp, {'style': 'green'});
    expect(e.on(ruby, Extra.stamp), {'style': 'green'});
    e = e.put(Extra.stamp, Extra.without);
    expect(e.on(ruby, Extra.stamp), isNull);
    expect(e.recipe(ruby, now: now), isEmpty);
    e = e.put(Extra.stamp, null);
    expect(e.on(ruby, Extra.stamp), {'style': 'orange'});
    expect(e.own, isEmpty);
  });

  test('the light of a flash is on the picture when the lamp fires, or when it was chosen', () {
    final party = all['party']!;
    const none = Extras({});
    expect(none.recipe(party, now: now).containsKey('flash'), isFalse);
    expect((none.recipe(party, now: now, flashes: true)['flash']! as Part)['kind'], 'hard');
    final red = none.put(Extra.flash, {'kind': 'hard', 'colour': 'red'});
    expect((red.recipe(party, now: now)['flash']! as Part)['colour'], 'red');
    final off = none.put(Extra.flash, Extra.without);
    expect(off.recipe(party, now: now, flashes: true).containsKey('flash'), isFalse);
  });

  test('a frame gives the picture its shape, unless the person chose one', () {
    final linen = all['linen']!;
    Map<String, Object?> with_(String kind, [String? shape]) => {
      'extras': {
        'frame': {'kind': kind},
      },
      'shape': ?shape,
    };
    expect(shapeOf(linen, const {}), 3 / 4);
    expect(shapeOf(linen, with_('square')), 1);
    expect(shapeOf(linen, with_('mini')), 3 / 4);
    expect(shapeOf(linen, with_('film')), closeTo(2 / 3, 1e-9));
    expect(shapeOf(linen, with_('film'), lying: true), 3 / 2);
    expect(shapeOf(linen, with_('square', '9:16')), closeTo(9 / 16, 1e-9));
    // A front lens makes the picture longer.
    final wide = {
      'extras': {
        'glass': {'unsqueeze': 1.5},
      },
    };
    expect(shapeOf(linen, wide, lying: true), 2);
    expect(shapeOf(linen, wide), 0.5);
  });

  test('the date can be any date, and a frame gets its data', () {
    final linen = all['linen']!;
    final e = const Extras({})
        .put(Extra.stamp, {'style': 'orange', 'date': '1999-07-04T12:00'})
        .put(Extra.frame, {'kind': 'border', 'date': true, 'data': <String, Object?>{}});
    final r = e.recipe(linen, now: now);
    expect((r['stamp']! as Part)['date'], '1999-07-04T12:00');
    final f = r['frame']! as Part;
    expect(f['date'], '2026-12-30T20:14');
    expect(f['data'], {'name': 'linen', 'under': '30 December 2026, 20:14', 'facts': true});
  });
}
