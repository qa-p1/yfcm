import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/closet.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/samples.dart';
import 'package:yfcm/core/settings.dart';

void main() {
  final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
  final secret = readCameras(File('assets/hidden.jsonl').readAsStringSync());
  late ProviderContainer c;
  Future<void> start([Map<String, Object?> settings = const {}]) async {
    c = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(() => Settings(settings)),
        camerasProvider.overrideWith((_) async => cameras),
        secretCamerasProvider.overrideWith((_) async => secret),
      ],
    );
    addTearDown(c.dispose);
    await c.read(camerasProvider.future);
    await c.read(secretCamerasProvider.future);
    // Nothing is written in this test.
    addTearDown(() {});
  }

  Closet closet() => c.read(closetProvider);
  List<String> hearts() => [for (final h in c.read(heartsProvider)) h.id];
  List<String> shown() => [for (final h in c.read(shownCamerasProvider)) h.id];

  test('hearts keep the order that the person gave them', () async {
    await start();
    expect(hearts(), ['marigold', 'ruby', 'plate', 'neon', 'ink']);
    closet()
      ..heart('frost')
      ..heart('ruby');
    expect(hearts(), ['marigold', 'plate', 'neon', 'ink', 'frost']);
    closet().order(['frost', 'ink', 'marigold', 'plate', 'neon']);
    expect(hearts().take(2), ['frost', 'ink']);
  });

  test('what is put away is not shown and can come back, and a heart brings it back too', () async {
    await start();
    closet()
      ..hide('webcam')
      ..hide('ruby');
    expect(shown(), isNot(anyOf(contains('webcam'), contains('ruby'))));
    expect(hearts(), isNot(contains('ruby')));
    closet().heart('ruby');
    expect(shown(), contains('ruby'));
    closet().show('webcam');
    expect(shown().length, 88);
  });

  test('own groups', () async {
    await start();
    closet()
      ..inGroup('Trip', 'ruby', on: true)
      ..inGroup('Trip', 'ink', on: true)
      ..inGroup('Trip', 'ruby', on: true);
    List<CameraGroup> all() => CameraGroup.all(c.read(settingsProvider));
    expect(all().single.ids, ['ink', 'ruby']);
    closet()
      ..inGroup('Trip', 'ink', on: false)
      ..renameGroup('Trip', 'Rome');
    expect(all().single.name, 'Rome');
    expect(all().single.ids, ['ruby']);
    // The name of another group: both become one, and no camera is lost.
    closet()
      ..inGroup('Night', 'neon', on: true)
      ..inGroup('Night', 'ruby', on: true)
      ..renameGroup('Night', 'Rome');
    expect(all().single.ids, ['ruby', 'neon']);
    closet().removeGroup('Rome');
    expect(all(), isEmpty);
  });

  test('a version is a camera of its own', () async {
    await start({
      'tweaks': {
        'ruby': {'grain': 2.0, 'strength': 0.5},
      },
    });
    final ruby = c.read(cameraByIdProvider)['ruby']!;
    final v = closet().keep(ruby, 'Soft evening', {'grain': 2.0, 'strength': 0.5});
    final all = c.read(everyCameraProvider);
    expect(all.length, 89);
    // Right behind the camera it comes from.
    expect(all[1].id, v.id);
    expect((all[1].name, all[1].of), ('Soft evening', 'ruby'));

    // It has what was set when it was kept, whatever happens to the camera later.
    c.read(settingsProvider.notifier).set(tweaks, const {});
    c.read(chosenProvider.notifier).use(all[1]);
    final r = recipeFor(c.read(chosenProvider)!, c.read(settingsProvider), seed: 1);
    expect((r.camera, r.strength), (v.id, 0.5));
    expect(r.p['grain'], greaterThan(ruby.p['grain'] as num));
    expect(recipeFor(ruby, c.read(settingsProvider), seed: 1).p, ruby.p);

    closet()
      ..heart(v.id)
      ..renameVersion(v.id, 'Evening');
    expect(c.read(heartsProvider).last.name, 'Evening');
    closet().removeVersion(v.id);
    expect(hearts(), isNot(contains(v.id)));
    expect(c.read(everyCameraProvider).length, 88);
    // It was in use. Then there is still a camera.
    expect(c.read(chosenProvider), isNotNull);
  });

  test('a new version has nothing of one that was removed', () async {
    await start();
    final ruby = c.read(cameraByIdProvider)['ruby']!;
    final old = closet().keep(ruby, 'Soft', const {});
    c.read(settingsProvider.notifier)
      ..set(tweaks, {
        old.id: {'grain': 2.0},
      })
      ..set(secondSetting, {'camera': old.id, 'mix': 0.5});
    closet()
      ..hide(old.id)
      ..removeVersion(old.id);
    final settings = c.read(settingsProvider);
    expect(settings.pick(tweaks), isEmpty);
    expect(settings.pick(secondSetting), isEmpty);
    expect(settings.pick(hiddenSetting), isEmpty);
    // Old photos still name the one that is gone.
    expect(closet().keep(ruby, 'Evening', const {}).id, isNot(old.id));
    expect(c.read(cameraNameProvider(old.id)), 'ruby');
  });

  test('each setting does something on each camera, and the usual one nothing', () {
    for (final camera in cameras) {
      expect(const Tweak({'grain': 1, 'light': 1}).on(camera.p), camera.p);
      for (final name in Tweak.names.keys) {
        if (name == 'strength') continue;
        expect(Tweak({name: 2}).on(camera.p), isNot(camera.p), reason: '${camera.id} $name');
        if (Tweak.has(camera, name)) {
          expect(Tweak({name: 0}).on(camera.p), isNot(camera.p), reason: '${camera.id} $name');
        }
      }
    }
  });

  test('two cameras on one shot stand in the recipe, each with its own settings', () async {
    await start({
      'camera': 'ruby',
      'second': {'camera': 'ink', 'mix': 0.3},
      'tweaks': {
        'ink': {'strength': 0.6},
      },
    });
    final second = c.read(secondProvider)!;
    final r = recipeFor(c.read(chosenProvider)!, c.read(settingsProvider), seed: 1, second: second);
    final part = r.rest['second']! as Map<String, Object?>;
    expect((part['camera'], part['mix'], part['strength']), ('ink', 0.3, 0.6));
    expect(part['p'], cameras.firstWhere((c) => c.id == 'ink').p);
    // With itself it makes no pair.
    c.read(chosenProvider.notifier).use(second.camera);
    expect(c.read(secondProvider), isNull);
  });

  test('luck never gives the same one twice in a row, nor what was put away', () async {
    await start();
    for (final x in cameras.skip(8)) {
      closet().hide(x.id);
    }
    final dice = Random(3);
    final got = <String>[];
    for (var i = 0; i < 60; i++) {
      got.add(c.read(chosenProvider.notifier).luck(dice)!.id);
    }
    for (var i = 1; i < got.length; i++) {
      expect(got[i], isNot(got[i - 1]));
    }
    final may = shown().toSet();
    expect(may.length, 8);
    expect(got.toSet().difference(may), isEmpty);
    expect(got.toSet().length, greaterThan(5));
  });

  test('the way of a new look: on to the next comes from the right, back from the left', () async {
    await start({'camera': 'marigold'});
    final chosen = c.read(chosenProvider.notifier)..step(1);
    expect((c.read(chosenProvider)!.id, chosen.way), ('ruby', 1));
    chosen.step(-1);
    expect((c.read(chosenProvider)!.id, chosen.way), ('marigold', -1));
  });

  test('hidden cameras are nowhere until they are found', () async {
    await start();
    expect(c.read(cameraByIdProvider)['wish'], isNull);
    expect(closet().find('wish'), isTrue);
    expect(closet().find('wish'), isFalse, reason: 'only once');
    expect(c.read(cameraByIdProvider)['wish']!.group, 'found');
    expect(c.read(cameraByIdProvider)['cellar'], isNull);
  });

  test('a sample follows the settings of its camera and of no other', () {
    final ruby = cameras.first;
    final plain = sampleOf(ruby, 'canal', const {});
    expect(sampleOf(ruby, 'canal', const {}).name, plain.name);
    expect(sampleOf(ruby, 'lane', const {}).name, isNot(plain.name));
    Map<String, Object?> set(String id) => {
      'tweaks': {
        id: {'grain': 0.2},
      },
      'extras': {
        'frame': {'kind': 'square'},
      },
    };
    expect(sampleOf(ruby, 'canal', set('frost')).name, plain.name);
    expect(sampleOf(ruby, 'canal', set('ruby')).name, isNot(plain.name));
    final snap = cameras.firstWhere((c) => c.id == 'snap');
    expect(sampleOf(snap, 'cat', const {}).recipe.rest['frame'], isNotNull);
    expect(sampleOf(snap, 'cat', const {}, paper: false).recipe.rest['frame'], isNull);
  });
}
