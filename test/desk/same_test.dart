// The command line and backups with the real library. Build it first:
//   cargo build --manifest-path rust/Cargo.toml -p rust_lib_yfcm
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/bridge/api/desk.dart' as rust;
import 'package:yfcm/core/cameras.dart';
import 'package:yfcm/core/files/bring.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/looks.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/desk/backup.dart';

import '../help/app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Rust.ready);

  test('the command line develops with every camera as the app does', () async {
    final now = DateTime(2026, 12, 30, 20, 14);
    for (final l in File('assets/cameras.jsonl').readAsLinesSync().where((l) => l.startsWith('{'))) {
      final c = readCameras(l).single;
      final app = jsonDecode(recipeFor(c, const {}, seed: 7, now: now).write()) as Map<String, Object?>;
      final line = jsonDecode((await rust.usualRecipe(camera: l, seed: 7, taken: '2026-12-30T20:14'))!) as Map;
      for (final k in {...app.keys, ...line.keys}) {
        if (k == 'shape') continue;
        expect(_plain(line[k], like: app[k]), _plain(app[k]), reason: '${c.id}: $k');
      }
    }
  });

  ProviderContainer room(Places places) {
    final c = ProviderContainer(
      overrides: [placesProvider.overrideWithValue(places), settingsProvider.overrideWith(() => Settings(const {}))],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('a backup brings everything back, and changes nothing that is there', () async {
    final a = tempPlaces(), b = tempPlaces();
    fillRoll(a, 3);
    fillRoll(b, 1, from: DateTime(2026, 12, 1));
    final one = room(a);
    await one.read(shotsProvider.notifier).ready;
    one.read(settingsProvider.notifier).set(const Setting('hello', ''), 'from a');
    final file = '${a.cache.path}/${Backup.name(DateTime(2026, 12, 30))}';
    expect(file.endsWith('yfcm-backup-2026-12-30.zip'), true);
    expect(await one.read(backupProvider.notifier).save(file), true);

    final two = room(b);
    await two.read(shotsProvider.notifier).ready;
    final own = two.read(shotsProvider).single;
    final mine = File('${own.folder}/recipe.json')..writeAsStringSync('mine');
    expect(await two.read(backupProvider.notifier).bring(file), true);
    expect(two.read(shotsProvider).length, 4);
    expect(two.read(settingsProvider).pick(const Setting('hello', '')), 'from a');
    expect(mine.readAsStringSync(), 'mine');
    // Once more finds nothing to do.
    expect(await two.read(backupProvider.notifier).bring(file), true);
    expect(two.read(backupProvider).words, startsWith('Everything was here already.'));

    // One changed byte is found, and said.
    final bytes = File(file).readAsBytesSync();
    bytes[bytes.length ~/ 3] ^= 0xFF;
    final broken = File('${a.cache.path}/broken.zip')..writeAsBytesSync(bytes);
    final three = room(tempPlaces());
    await three.read(shotsProvider.notifier).ready;
    expect(await three.read(backupProvider.notifier).bring(broken.path), false);
    expect(three.read(backupProvider).words, contains('damaged'));
  });

  test('a photo from elsewhere comes into the roll and its file is not touched', () async {
    final places = tempPlaces();
    final c = room(places);
    await c.read(shotsProvider.notifier).ready;
    final from = File('${places.cache.path}/Holiday.JPG')..writeAsBytesSync(tinyJpeg);
    final shot = await c.read(bringProvider).photo(from.path);
    expect(from.readAsBytesSync(), tinyJpeg);
    expect(File('${shot.folder}/original.jpg').readAsBytesSync(), tinyJpeg);
    expect(c.read(shotsProvider).single.id, shot.id);
  });
}

const _usual = {'gs': 12, 'sat': 100, 'hi': 100, 'gam': 1};

/// Numbers as they are kept in the engine, so that 1 and 1.0 are the same. The engine also writes down what it assumes where
/// the app is silent, and leaves out what is as usual: see
/// rust/core/src/params.rs. With `like` only the words of the app count.
Object? _plain(Object? v, {Object? like}) => switch (v) {
  final num n => double.parse(n.toStringAsFixed(4)),
  final Map<String, Object?> m => {
    for (final e in m.entries)
      if (e.value != (_usual[e.key] ?? 0) && (like is! Map || like.containsKey(e.key)))
        e.key: _plain(e.value, like: like is Map ? like[e.key] : null),
  },
  final List<Object?> l => [for (final e in l) _plain(e)],
  _ => v,
};
