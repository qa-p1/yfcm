import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/errors.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/desk/batch.dart';
import 'package:yfcm/desk/door.dart';
import 'package:yfcm/desk/watch.dart';

import '../help/app.dart';

/// Nobody answers, as in a test there is no system.
class _NoDoor extends DeskDoor {
  @override
  Future<String?> remember(String folder) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Places places;
  late List<(String, BatchLook, int)> made;
  late Future<void> Function(String path) before;

  ProviderContainer room() {
    places = tempPlaces();
    made = [];
    before = (_) async {};
    final c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(() => Settings(const {})),
        deskDoorProvider.overrideWithValue(_NoDoor()),
        photoFilesProvider.overrideWithValue((p) => p.endsWith('.jpg')),
        batchMakerProvider.overrideWithValue((path, look, number) async {
          await before(path);
          made.add((path, look, number));
          return '$path.out';
        }),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// Waits for something that takes as long as the machine is busy.
  Future<void> until(Future<bool> Function() yes) async {
    for (var i = 0; i < 400; i++) {
      if (await yes()) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('it did not come');
  }

  Future<void> rest() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('photos are made one after the other, each once, with a number', () async {
    final c = room();
    c.read(batchProvider.notifier)
      ..add(['a', 'b', 'a', 'c'])
      ..start();
    await rest();
    final s = c.read(batchProvider);
    expect(made.map((m) => (m.$1, m.$3)), [('a', 1), ('b', 2), ('c', 3)]);
    expect((s.finished, s.running, s.over), (true, false, 3));
    expect(s.items.first.out, 'a.out');
  });

  test('pause lets the photo in work be finished and leaves the others', () async {
    final c = room();
    final gate = Completer<void>();
    before = (_) => gate.future;
    final b = c.read(batchProvider.notifier)
      ..add(['a', 'b'])
      ..start();
    await rest();
    b.pause();
    gate.complete();
    await rest();
    expect(made.length, 1);
    expect(c.read(batchProvider).items.map((i) => i.step), [BatchStep.done, BatchStep.waiting]);
    b.start();
    await rest();
    expect(c.read(batchProvider).finished, true);
  });

  test('one bad photo does not stop the others, and says why in words', () async {
    final c = room();
    var broken = true;
    before = (path) async {
      if (path == 'b' && broken) throw const FileSystemException('No such file or directory (os error 2)');
    };
    final b = c.read(batchProvider.notifier)
      ..add(['a', 'b', 'c'])
      ..start();
    await rest();
    expect(made.map((m) => m.$1), ['a', 'c']);
    expect(c.read(batchProvider).items[1].wrong, 'It is not there any more.');
    broken = false;
    b.again();
    await rest();
    expect(c.read(batchProvider).items[1].step, BatchStep.done);
  });

  test('a full disk stops everything, and nothing is lost', () async {
    final c = room();
    before = (path) async {
      if (path == 'b') throw Exception('cannot write: No space left on device (os error 28)');
    };
    c.read(batchProvider.notifier)
      ..add(['a', 'b', 'c'])
      ..start();
    await rest();
    final s = c.read(batchProvider);
    expect(s.trouble, Trouble.diskFull);
    expect(s.items.map((i) => i.step), [BatchStep.done, BatchStep.waiting, BatchStep.waiting]);
  });

  test('photos of a watched folder are made at once, those that a person chooses a look for wait', () async {
    final c = room();
    const ruby = BatchLook(camera: 'ruby');
    final b = c.read(batchProvider.notifier)
      ..add(['mine'])
      ..add(['theirs'], look: ruby)
      ..startOwn();
    await rest();
    expect(made.map((m) => m.$1), ['theirs']);
    expect((c.read(batchProvider).asking, c.read(batchProvider).running), (1, false));
    b.start();
    await rest();
    expect(made.map((m) => m.$1), ['theirs', 'mine']);
  });

  test('the look is kept, without its camera, which follows the one in use', () {
    final c = room();
    final b = c.read(batchProvider.notifier);
    b.use(b.look.copyWith(camera: 'ruby', quality: 80, name: '{number}'));
    expect((b.look.camera, b.look.quality, b.look.name), ('ruby', 80, '{number}'));
    expect(BatchLook.read({...b.look.write()}, camera: 'neon').camera, 'neon');
    expect(BatchLook.read(const {'quality': 900, 'strength': 7}, camera: 'neon').quality, 100);
  });

  test('a watched folder: old photos stay, new ones are made when they are whole, also after the next start', () async {
    final c = room();
    Watcher.often = const Duration(days: 1);
    final folder = Directory('${places.data.path}/in')..createSync();
    File put(String name, int size) => File('${folder.path}/$name')..writeAsBytesSync(List.filled(size, 1));
    put('old.jpg', 5);
    final w = c.read(watcherProvider.notifier);
    await w.start(folder.path, const BatchLook(camera: 'ruby'));
    await rest();
    put('notes.txt', 5);
    put('new.jpg', 5);
    await w.look();
    // It still grows, as a file does while a camera copies it.
    put('new.jpg', 9);
    await w.look();
    expect(made, isEmpty);
    await w.look();
    await rest();
    expect(made.map((m) => m.$1.split('/').last), ['new.jpg']);
    expect(made.first.$2.folder, '${folder.path}/yfcm');
    await w.look();
    await rest();
    expect(made.length, 1);

    // One that was not finished before yfcm was closed comes again.
    before = (_) => Completer<void>().future;
    put('late.jpg', 4);
    await until(() async {
      await w.look();
      return c.read(batchProvider).count(BatchStep.working) == 1;
    });
    await until(() async => places.file('watch.json').readAsStringSync().contains('new.jpg'));
    expect(places.file('watch.json').readAsStringSync(), isNot(contains('late.jpg')));
    c.dispose();

    // The same home, another start.
    final again = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(() => Settings(const {})),
        deskDoorProvider.overrideWithValue(_NoDoor()),
        photoFilesProvider.overrideWithValue((p) => p.endsWith('.jpg')),
        batchMakerProvider.overrideWithValue((path, look, number) async {
          made.add((path, look, number));
          return path;
        }),
      ],
    );
    addTearDown(again.dispose);
    put('meanwhile.jpg', 3);
    final v = again.read(watcherProvider.notifier);
    await v.resume();
    await until(() async {
      await v.look();
      return made.length == 3;
    });
    expect({for (final m in made) m.$1.split('/').last}, {'new.jpg', 'meanwhile.jpg', 'late.jpg'});
    expect(again.read(watcherProvider)!.look.camera, 'ruby');

    folder.renameSync('${folder.path}-gone');
    await until(() async {
      await v.look();
      return !again.read(watcherProvider)!.there;
    });
    await v.end();
    expect(places.file('watch.json').existsSync(), false);
  });
}
