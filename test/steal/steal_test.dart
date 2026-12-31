// Looks from photos, cameras on the bench, and cameras that come in and go out, with the real library.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/live.dart' show setHome;
import 'package:yfcm/core/bridge/api/photo.dart';
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/easel.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/own_cameras.dart';
import 'package:yfcm/core/recipe.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/slots.dart';
import 'package:yfcm/steal/bench.dart';
import 'package:yfcm/steal/body_choice.dart';
import 'package:yfcm/steal/give.dart';
import 'package:yfcm/steal/numbers.dart';
import 'package:yfcm/steal/receive.dart';
import 'package:yfcm/steal/theft.dart';

import '../help/app.dart';

Develop _of(String path) => Develop(from: path, recipe: '', shape: 0, mirror: false, zoom: 1, longest: 300);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cameras = readCameras(File('assets/cameras.jsonl').readAsStringSync());
  late Places places;

  setUpAll(Rust.ready);

  ProviderContainer open() {
    final c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(Settings.new),
        bodyPartsProvider.overrideWithValue((shapes: ['compact', 'slr', 'toy'], stuff: ['gloss'])),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() async {
    places = tempPlaces();
    await setHome(path: places.data.path);
  });

  test('a look comes out of a photo, quickly, and is a live camera after a new start', () async {
    final c = open();
    c.listen(thiefProvider, (_, _) {});
    final thief = c.read(thiefProvider.notifier);
    await thief.add([File('assets/samples/coffee.jpg'), File('assets/samples/night.jpg')]);
    var t = c.read(thiefProvider);
    expect(t.look, isNotNull);
    expect(t.colours.length, 6);
    expect(t.ms, lessThan(500));
    thief.strength(0.5);
    for (final k in Trait.values) {
      thief.turn(k, false);
    }
    t = c.read(thiefProvider);
    expect(t.p, isEmpty);
    final o = await c.read(ownCamerasProvider.notifier).add(t.camera(name: 'Evening'));

    final again = open();
    final all = await again.read(camerasProvider.future);
    final mine = all.last;
    expect((all.length, mine.id, mine.name, mine.own), (89, o.id, 'Evening', true));
    again.read(chosenProvider.notifier).use(mine);
    final r = recipeFor(again.read(chosenProvider)!, const {}, seed: 1);
    expect((r.strength, r.rest['look'] != null), (0.5, true));

    // The engine really draws it: the same photo comes out with other colours.
    const plain = Recipe(camera: 'none', p: {}, seed: 1, strength: 0);
    final from = _of('assets/samples/canal.jpg');
    final a = await developSmall(
      d: Develop(from: from.from, recipe: plain.write(), shape: 0, mirror: false, zoom: 1, longest: 200),
    );
    final b = await developSmall(
      d: Develop(from: from.from, recipe: r.write(), shape: 0, mirror: false, zoom: 1, longest: 200),
    );
    var far = 0;
    for (var i = 0; i < a.rgba.length; i++) {
      far += (a.rgba[i] - b.rgba[i]).abs();
    }
    expect(far / a.rgba.length, greaterThan(4));
  });

  test('a file that is no photo is said to be none', () async {
    final c = open();
    c.listen(thiefProvider, (_, _) {});
    final f = File('${places.cache.path}/a.jpg')..writeAsStringSync('nothing');
    await c.read(thiefProvider.notifier).add([f]);
    expect(c.read(thiefProvider).trouble, isNotNull);
    expect(c.read(thiefProvider).photos, isEmpty);
  });

  test('a camera goes out as a file and comes in again on another phone', () async {
    final c = open();
    final o = await c.read(ownCamerasProvider.notifier).add({
      ...Own.from(cameras.firstWhere((x) => x.id == 'snap')),
      'name': 'My / snap: 1',
      'strength': 0.7,
    });
    final file = await c.read(giverProvider).camera(o);
    expect(file.path, endsWith('My snap 1.yfcm'));

    places = tempPlaces();
    final other = open();
    final (got, wrong) = await other.read(receiverProvider).files([file.path]);
    expect((got.length, wrong), (1, 0));
    final a = o.camera, b = got.single.camera;
    expect((b.name, b.flash, b.aspect), (a.name, a.flash, a.aspect));
    expect(b.p, a.p);
    expect(b.body.write(), a.body.write());
    expect(b.more['frame'], a.more['frame']);
    final (none, bad) = await other.read(receiverProvider).files([
      (File('${places.cache.path}/b.yfcm')..writeAsStringSync('yf1 broken')).path,
    ]);
    expect((none.length, bad), (0, 1));
  });

  test('tables come in from a folder, once each, and any camera goes out as one', () async {
    final c = open();
    final give = c.read(giverProvider);
    for (final (id, size) in [('ruby', 17), ('neon', 33), ('oak', 65)]) {
      final f = await give.table(cameras.firstWhere((x) => x.id == id), size);
      Directory('${places.cache.path}/in/$id').createSync(recursive: true);
      f.renameSync('${places.cache.path}/in/$id/$id.cube');
    }
    File('${places.cache.path}/in/no.cube').writeAsStringSync('no table');
    final receiver = c.read(receiverProvider);
    final (got, wrong) = await receiver.files(['${places.cache.path}/in']);
    expect((got.length, wrong), (3, 1));
    expect(
      {for (final o in got) o.camera.name},
      {
        for (final c in cameras)
          if (const {'ruby', 'neon', 'oak'}.contains(c.id)) c.name,
      },
    );
    expect(got.first.hasTable, isTrue);
    final (again, _) = await receiver.files(['${places.cache.path}/in']);
    expect(again, isEmpty);
    // A table can go out as a table again, but never as a file of yfcm that would miss its colours.
    expect((await give.table(got.first.camera, 17)).lengthSync(), greaterThan(1000));
  });

  test('strange files of others never break the list of cameras', () async {
    Directory('${places.data.path}/cameras').createSync();
    File('${places.data.path}/cameras/own-a.json').writeAsStringSync(
      '{"name":7,"note":[],"body":["compact","gloss","red","#12",3],"p":"x","flash":{},"aspect":"0:0","strength":"a","look":3}',
    );
    File('${places.data.path}/cameras/own-b.json').writeAsStringSync('no json');
    final c = open();
    final all = await c.read(camerasProvider.future);
    expect(all.length, 89);
    expect((all.last.name, all.last.aspect, all.last.shape), ('Unnamed', null, null));
    expect(recipeFor(all.last, const {}, seed: 1).strength, 1);
  });

  test('every number of the engine has a slider, and one that does nothing leaves no trace', () async {
    final keys = {
      for (final (_, _, knobs) in knobGroups)
        for (final k in knobs) k.key,
    };
    final used = {for (final c in cameras) ...c.p.keys};
    expect(used.difference(keys), isEmpty);
    for (final (_, _, knobs) in knobGroups) {
      for (final k in knobs) {
        expect(k.write(const {}, k.read(const {})), isNull, reason: k.label);
        for (final c in cameras) {
          if (c.p[k.key] is num) expect(k.read(c.p), (c.p[k.key] as num).toDouble(), reason: '${c.id} ${k.label}');
        }
      }
    }
  });

  test('the bench keeps its steps and hands out a camera', () async {
    final c = open();
    c.listen(benchProvider(''), (_, _) {});
    final b = c.read(benchProvider('').notifier);
    BenchState now() => c.read(benchProvider(''));
    expect(now().changed, isFalse);
    b.startFrom(cameras.firstWhere((x) => x.id == 'neon'));
    b
      ..number('con', 10)
      ..number('con', 40)
      ..settle();
    expect(now().p['con'], 40);
    b.go(-1);
    expect(now().p['con'], cameras.firstWhere((x) => x.id == 'neon').p['con']);
    b.go(1);
    final o = await b.keep({
      'name': 'mine',
      'body': bodyFor(const ['#c93a2b', '#222222'], const ['compact']),
    });
    expect((o.camera.name, o.camera.p['con'], o.camera.body.shape), ('mine', 40, 'compact'));

    c.listen(benchProvider(o.id), (_, _) {});
    c.read(benchProvider(o.id).notifier).number('grain', 12);
    await c.read(benchProvider(o.id).notifier).keep({'name': 'mine too'});
    expect(c.read(ownCamerasProvider).single.camera.p['grain'], 12);
    expect(c.read(ownCamerasProvider).single.camera.name, 'mine too');
  });

  test('places go from the picture to the negative and back', () {
    final g = Ground(const [0.8, 0.1, 0.05, -0.1, 0.9, 0.12, 0.05, 0.02, 1]);
    for (final p in const [Offset(0.1, 0.2), Offset(0.9, 0.7)]) {
      final q = g.toPicture(g.toNegative(p));
      expect((q - p).distance, lessThan(1e-9));
    }
  });
}
