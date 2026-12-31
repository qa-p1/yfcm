import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/near/near.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/between.dart';
import 'package:yfcm/roll/between_page.dart';

import '../help/app.dart';

/// Stands for the pages of a test without a network.
class _Line extends PhotoLine {
  _Line(this.first, {this.stay = false});

  /// Shows one state, whatever happens.
  final bool stay;
  final LineState first;
  @override
  LineState build() => first;
  NearCode? joined;
  @override
  void enter(Object page) => stay ? null : super.enter(page);
  @override
  Future<void> join(NearCode code) async => joined = code;
  @override
  Future<void> leave() async {
    if (ref.mounted) state = first;
  }
}

void main() {
  setUpAll(Rust.loaded);

  (ProviderContainer, Places) device(int shots) {
    final places = tempPlaces();
    fillRoll(places, shots);
    final c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(places),
        settingsProvider.overrideWith(() => Settings({'saveFinished': false})),
        nearOnlyProvider.overrideWithValue([InternetAddress.loopbackIPv4]),
      ],
    );
    addTearDown(c.dispose);
    c
      ..listen(lineProvider, (_, _) {})
      ..read(shotsProvider);
    return (c, places);
  }

  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 1000 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(ok(), isTrue);
  }

  test('photos go over whole, with their looks, and none twice', () async {
    final (phone, _) = device(3);
    final (desk, home) = device(0);
    final shots = phone.read(shotsProvider);
    await phone
        .read(shotsProvider.notifier)
        .change(
          shots[1].id,
          (s) => s.copyWith(
            heart: true,
            albums: ['Goa'],
            rest: {
              'place': const [22.7, 75.9],
            },
          ),
        );
    // A film is larger than one message.
    final large = File('${shots[0].folder}/depth.png')
      ..writeAsBytesSync([for (var i = 0; i < 700000; i++) i * 7 & 255]);
    final here = desk.read(lineProvider.notifier), there = phone.read(lineProvider.notifier);
    await here.wait();
    there.choose(phone.read(shotsProvider));
    unawaited(there.join(NearCode.read(desk.read(lineProvider).code!.typed)!));
    await until(() => phone.read(lineProvider).stage == LineStage.done);
    expect((phone.read(lineProvider).moved, phone.read(lineProvider).had), (3, 0));
    await until(() => desk.read(lineProvider).arrived.length == 3);

    final got = {for (final s in desk.read(shotsProvider)) s.id: s};
    expect(got.keys.toSet(), {for (final s in shots) s.id});
    final second = got[shots[1].id]!;
    expect(
      [second.heart, second.albums, second.rest['place']],
      [
        true,
        ['Goa'],
        [22.7, 75.9],
      ],
    );
    expect(second.folder, startsWith(home.data.path));
    expect(File('${got[shots[0].id]!.folder}/depth.png').readAsBytesSync(), large.readAsBytesSync());
    expect(second.recipeFile.readAsStringSync(), contains('ruby'));
    await until(() => !Directory('${home.data.path}/coming').existsSync());

    // Once more: they are there already.
    there.choose(phone.read(shotsProvider));
    unawaited(there.join(NearCode.read(desk.read(lineProvider).code!.typed)!));
    await until(() => phone.read(lineProvider).stage == LineStage.done);
    expect((phone.read(lineProvider).moved, phone.read(lineProvider).had), (0, 3));
    expect(desk.read(shotsProvider).length, 3);
  });

  test('a stranger with the code cannot write outside of a photo', () async {
    final (desk, home) = device(0);
    await desk.read(lineProvider.notifier).wait();
    Future<NearChannel> visit() => joinNear(
      NearCode.read(desk.read(lineProvider).code!.link)!,
      purpose: photosPurpose,
      name: 'x',
      only: [InternetAddress.loopbackIPv4],
    );
    final shot = {'taken': '2026-05-04T12:00:00', 'original': 'original.jpg', 'camera': 'ruby'};
    for (final (id, files, said) in [
      ('../../evil', ['original.jpg', 'recipe.json'], shot),
      ('20260504-120000-000', ['../evil.jpg', 'original.jpg', 'recipe.json'], shot),
      ('20260504-120000-000', ['original.jpg'], shot),
      ('20260504-120000-000', ['original.jpg', 'recipe.json'], {...shot, 'original': '../../settings.json'}),
      ('20260504-120000-000', ['original.jpg', 'recipe.json'], {...shot, 'taken': 'x'}),
    ]) {
      final c = await visit();
      await c.send({'kind': 'photo', 'id': id, 'shot': said, 'files': files});
      final answer = await c.messages.first.timeout(const Duration(seconds: 5));
      expect(answer.kind, 'no', reason: '$id $files');
      await c.close();
    }
    expect(desk.read(shotsProvider), isEmpty);
    expect(home.data.listSync().map((f) => f.path.split('/').last), isNot(contains('evil')));
  });

  test('a line that breaks leaves nothing half behind', () async {
    final (desk, home) = device(0);
    await desk.read(lineProvider.notifier).wait();
    final c = await joinNear(
      NearCode.read(desk.read(lineProvider).code!.link)!,
      purpose: photosPurpose,
      name: 'x',
      only: [InternetAddress.loopbackIPv4],
    );
    await c.send({
      'kind': 'photo',
      'id': '20260504-120000-000',
      'shot': {'taken': '2026-05-04T12:00:00', 'original': 'original.jpg', 'camera': 'ruby'},
      'files': ['original.jpg', 'recipe.json'],
    });
    await c.send({'kind': 'file', 'name': 'original.jpg', 'size': 900000});
    await c.send(const {'kind': 'part'}, bytes: utf8.encode('begun'));
    await c.close();
    await until(() => desk.read(lineProvider).stage == LineStage.waiting);
    expect(desk.read(shotsProvider), isEmpty);
    await until(() => !Directory('${home.data.path}/coming').existsSync());
  });

  testWidgets('photos that were chosen are still chosen after scanning', (t) async {
    asPhone(t);
    final places = tempPlaces();
    fillRoll(places, 2);
    final line = _Line(const LineState());
    await t.pumpWidget(
      inApp(
        const BetweenPage(),
        places: places,
        overrides: [lineProvider.overrideWith(() => line)],
        others: {
          '/scan': (_) => const Text('scanning'),
          '/near': (s) => BetweenPage(code: s.uri.queryParameters['code']),
        },
      ),
    );
    await onDisk(t);
    final ref = ProviderScope.containerOf(t.element(find.byType(BetweenPage)));
    line.choose(ref.read(shotsProvider));
    await t.pumpAndSettle();
    await t.tap(find.text('Scan the code'));
    await t.pumpAndSettle();
    final router = GoRouter.of(t.element(find.text('scanning')));
    router
      ..pop()
      ..pop();
    const link = 'yfcm:near/photos/482913/47131/192.168.1.7';
    unawaited(router.push(Uri(path: '/near', queryParameters: {'code': link}).toString()));
    await t.pumpAndSettle();
    expect(line.joined?.digits, '482913');
    expect(ref.read(lineProvider).chosen.length, 2);
  });

  group('the page', () {
    const code = NearCode(digits: '482913', last: 7, port: 47130, purpose: 'photos');
    final states = <String, LineState>{
      'choice': const LineState(),
      'code': const LineState(stage: LineStage.waiting, code: code),
      'digits': const LineState(chosen: ['a', 'b']),
      'looking': const LineState(stage: LineStage.looking, chosen: ['a']),
      'moving': const LineState(
        stage: LineStage.moving,
        other: 'A desk with a very long name',
        at: 2,
        of: 12,
        part: 0.4,
      ),
      'arrived': LineState(
        stage: LineStage.waiting,
        code: code,
        other: 'Phone',
        arrived: [for (var i = 0; i < 30; i++) 'x$i'],
      ),
      'done': const LineState(stage: LineStage.done, other: 'Desk', moved: 11, had: 1),
    };
    for (final (size, words) in const [(Size(320, 568), 1.6), (Size(1280, 800), 1.0)]) {
      for (final e in states.entries) {
        testWidgets('${e.key} fits at ${size.width}', (t) async {
          asPhone(t, size: size, words: words);
          final places = tempPlaces();
          fillRoll(places, 2);
          await t.pumpWidget(
            inApp(
              const BetweenPage(),
              places: places,
              overrides: [lineProvider.overrideWith(() => _Line(e.value, stay: true))],
            ),
          );
          await t.pump(const Duration(milliseconds: 400));
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        });
      }
    }
  });
}
