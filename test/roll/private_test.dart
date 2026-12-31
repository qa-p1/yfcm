import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/log.dart';
import 'package:yfcm/core/private.dart';
import 'package:yfcm/core/seen.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/grid_page.dart';
import 'package:yfcm/roll/private_page.dart';

import '../help/app.dart';
import 'collections_test.dart' show ways;
import 'search_test.dart' show NoCable;

/// A key store that a test can look into.
class TestDoor extends PrivateDoor {
  Uint8List? kept;
  bool yes = true;
  final curtains = <bool>[];

  @override
  Future<DeviceKey?> can() async => DeviceKey.face;
  @override
  Future<bool> keep(Uint8List secret) async {
    kept = Uint8List.fromList(secret);
    return true;
  }

  @override
  Future<Uint8List?> give() async => yes ? Uint8List.fromList(kept!) : null;
  @override
  Future<void> drop() async => kept = null;

  /// What the system was asked to take out of its photos, one list for each question, and how many it lets go.
  final forgot = <List<String>>[];
  int lets = 1;
  @override
  Future<int> forget(List<Shot> shots) async {
    forgot.add([for (final s in shots) s.id]);
    return min(lets, shots.length);
  }

  @override
  Future<void> curtain(bool on) async => curtains.add(on);
}

void main() {
  late Places places;
  late TestDoor door;

  ProviderContainer open() {
    final c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        privateDoorProvider.overrideWithValue(door),
        systemEyesProvider.overrideWithValue(const NoCable()),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// Every byte that yfcm keeps, by the names of the files.
  Map<String, Uint8List> everything() => {
    for (final f in places.data.parent.listSync(recursive: true).whereType<File>()) f.path: f.readAsBytesSync(),
  };

  setUp(() {
    door = TestDoor();
    places = tempPlaces();
    fillRoll(places, 3, from: DateTime(2024, 5, 4));
    for (final f in places.shots.listSync(recursive: true).whereType<File>()) {
      if (f.path.contains('-12001-') && f.path.endsWith('.jpg')) File('assets/samples/coffee.jpg').copySync(f.path);
    }
  });

  Future<(ProviderContainer, PrivateAlbum, Shot)> filled() async {
    final c = open();
    await c.read(shotsProvider.notifier).ready;
    final album = c.read(privateProvider.notifier);
    final s = c.read(shotsProvider)[1];
    // Copies that yfcm makes of a photo while it is used.
    for (final path in [
      '${places.cache.path}/ready/1-0/yfcm-${s.id}.jpg',
      '${places.pictures!.path}/yfcm-${s.id}.jpg',
    ]) {
      File(path)
        ..createSync(recursive: true)
        ..writeAsBytesSync(File(s.originalPath).readAsBytesSync());
    }
    await c.read(seenProvider.notifier).ask();
    await c.read(seenProvider.notifier).save();
    await album.make('4711');
    expect(await album.moveIn([s]), 1);
    return (c, album, s);
  }

  test('nothing of a private photo is left anywhere, and it comes back as it was', () async {
    final before = File('assets/samples/coffee.jpg').readAsBytesSync();
    final (c, album, s) = await filled();
    expect(c.read(shotsProvider).length, 2);
    await c.read(shotsProvider.notifier).save();
    final needle = before.sublist(5000, 5040);
    for (final f in everything().entries) {
      expect(f.key.contains(s.id), isFalse, reason: f.key);
      if (f.key.endsWith('.json')) expect(utf8.decode(f.value).contains(s.id), isFalse, reason: f.key);
      expect(_has(f.value, needle), isFalse, reason: f.key);
    }
    expect(Log.lines.any((l) => l.contains(s.id) || l.contains('4711')), isFalse);
    expect(await album.view(c.read(privateProvider).shots.single), before);

    expect(await album.takeOut(c.read(privateProvider).shots), 1);
    final back = c.read(shotsProvider)[1];
    expect((back.id, back.taken, back.camera, back.original), (s.id, s.taken, s.camera, s.original));
    expect(File(back.originalPath).readAsBytesSync(), before);
    expect(back.recipeFile.existsSync(), isTrue);
    expect(places.data.listSync().where((f) => f.path.endsWith('private')).length, 1);
    expect(Directory('${places.data.path}/private').listSync().length, 1, reason: 'only the book is left');
  });

  test('the system is asked once for all finished copies, and yfcm knows how many stay', () async {
    places = Places(data: places.data, cache: places.cache);
    final c = open();
    await c.read(shotsProvider.notifier).ready;
    final album = c.read(privateProvider.notifier);
    await album.make('4711');
    final shots = c.read(shotsProvider);
    expect(await album.moveIn(shots), 3);
    expect(door.forgot, [
      [for (final s in shots) s.id],
    ]);
    expect(album.copies, (left: 2, gone: 1));
  });

  test('a wrong code opens nothing, many wrong ones have to wait, and a lock forgets everything', () async {
    final (c, album, _) = await filled();
    final kept = c.read(privateProvider).shots.single;
    album.lock();
    expect(c.read(privateProvider).shots, isEmpty);
    expect(await album.view(kept), isNull);
    await expectLater(album.lay(kept, 'original.jpg'), throwsA(anything));
    for (var i = 0; i < 5; i++) {
      expect(await album.open('471${i == 1 ? 2 : i}'), Opened.wrong);
    }
    expect(album.wait.inSeconds, greaterThan(20));
    expect(await album.open('4711'), Opened.later, reason: 'not even the right one');
    // A new start is no way round it.
    final d = open();
    // The settings are read by `main`, so they are read here.
    expect(File('${places.data.path}/settings.json').readAsStringSync(), contains('until'));
    expect(d.read(privateProvider).made, isTrue);
    expect(d.read(privateProvider).open, isFalse);
  });

  test('the face opens it, the code stays the way back, and switching it off forgets the secret', () async {
    final (_, album, _) = await filled();
    expect(await album.setDevice(true), isTrue);
    album.lock();
    expect(await album.openByDevice(), isTrue);
    album.lock();
    door.yes = false;
    expect(await album.openByDevice(), isFalse);
    expect(await album.open('4711'), Opened.open);
    await album.changeCode('a longer one');
    album.lock();
    door.yes = true;
    expect(await album.openByDevice(), isTrue, reason: 'another code changes nothing for the face');
    expect(await album.setDevice(false), isFalse);
    expect(door.kept, isNull);
    album.lock();
    expect(await album.openByDevice(), isFalse);
    expect(await album.open('4711'), Opened.wrong);
    expect(await album.open('a longer one'), Opened.open);
  });

  test('a damaged photo harms only itself, and a crash in the middle loses nothing', () async {
    final (c, album, _) = await filled();
    await album.moveIn([c.read(shotsProvider).first]);
    expect(c.read(privateProvider).shots.length, 2);
    final [a, b] = c.read(privateProvider).shots;
    final f = File(a.packed('view.jpg')!);
    f.writeAsBytesSync(f.readAsBytesSync().sublist(0, 40));
    expect(await album.view(a), isNull);
    expect(await album.view(b), isNotNull);
    File('${a.folder}/0').writeAsBytesSync([1, 2, 3]);
    // Packing that was broken off.
    Directory('${places.data.path}/private/half.new').createSync();
    album.lock();
    expect(await album.open('4711'), Opened.open);
    expect((c.read(privateProvider).shots.length, c.read(privateProvider).lost), (1, 1));
    expect(Directory('${places.data.path}/private/half.new').existsSync(), isFalse);
    // Packed, and the app ended before the photo left the roll.
    final shots = c.read(shotsProvider.notifier);
    final again = shots.folder(at: b.shot.taken, id: b.shot.id);
    File('${again.path}/original.jpg').writeAsBytesSync(tinyJpeg);
    await shots.add(Shot.read(again.path, b.shot.write()));
    expect(shots.now(b.shot.id), isNotNull);
    album.lock();
    await album.open('4711');
    expect(shots.now(b.shot.id), isNull);
    expect(again.existsSync(), isFalse);
  });

  for (final (size, words) in [
    (const Size(320, 568), 1.6),
    (const Size(390, 844), 1.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('from the roll into the album, locked, and back at $size', (t) async {
      asPhone(t, size: size, words: words);
      await t.pumpWidget(
        inApp(
          const GridPage(),
          places: places,
          others: {...ways, '/private': (_) => const PrivatePage()},
          overrides: [
            privateDoorProvider.overrideWithValue(door),
            systemEyesProvider.overrideWithValue(const NoCable()),
          ],
        ),
      );
      await onDisk(t);
      Future<void> type(String s, String button) async {
        await t.enterText(find.byType(EditableText), s);
        await t.pumpAndSettle();
        await t.ensureVisible(find.text(button));
        await t.tap(find.text(button));
        await t.pump();
      }

      await t.longPress(find.bySemanticsLabel(RegExp('^Photo with ruby')).first);
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('More'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Private album'));
      await t.tap(find.text('Private album'));
      await t.pumpAndSettle();
      await type('2580', 'Go on');
      await t.pumpAndSettle();
      await type('2580', 'Make the album');
      await onDisk(t, until: find.text('1 photo in the private album.'));

      // The words at the bottom go away.
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      GoRouter.of(t.element(find.byType(GridPage))).push('/private');
      await t.pumpAndSettle();
      expect(door.curtains, [true]);
      await type('1111', 'Open');
      await onDisk(t, until: find.text('This is not the code.'));
      await type('2580', 'Open');
      final cell = find.bySemanticsLabel(RegExp('^Private photo'));
      await onDisk(t, until: cell);
      // The app goes to the back.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(cell, findsNothing);
      await type('2580', 'Open');
      await onDisk(t, until: cell);
      await t.tap(cell);
      await onDisk(t);
      await t.tap(find.bySemanticsLabel('Back into the roll'));
      await onDisk(t, until: find.text('Nothing in here yet'));
      await t.tap(find.bySemanticsLabel('Back'));
      await t.pumpAndSettle();
      expect(door.curtains, [true, false]);
      expect(t.takeException(), isNull);
    });
  }
}

bool _has(Uint8List all, Uint8List part) {
  for (var i = 0; i + part.length <= all.length; i++) {
    var j = 0;
    while (j < part.length && all[i + j] == part[j]) {
      j++;
    }
    if (j == part.length) return true;
  }
  return false;
}
