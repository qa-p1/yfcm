import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';
import 'package:yfcm/around/hands_free/hands_free.dart';
import 'package:yfcm/around/hands_free/senses.dart';
import 'package:yfcm/around/hands_free/sign.dart';
import 'package:yfcm/core/bridge/api/live.dart' show LiveShape;
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/recipe.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/shooter.dart';

import '../help/app.dart';
import '../help/camera.dart';
import '../help/shelf.dart';

class _Senses implements Senses {
  _Senses([this.all = const {Sense.smile, Sense.hand, Sense.word}]);
  final Set<Sense> all;
  final asked = <SenseWish>[];
  StreamController<Sensed>? now;

  @override
  Future<Set<Sense>> here() async => all;

  @override
  Stream<Sensed> feel(SenseWish wish) {
    asked.add(wish);
    final c = now = StreamController<Sensed>();
    return c.stream;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Rust.loaded);

  group('when to shoot', () {
    late Judge j;
    var at = Duration.zero;
    List<Sense?> looks(List<(int, int, bool)> all, {int every = 200}) => [
      for (final (faces, smiling, hand) in all)
        j.look(Sensed(faces: faces, smiling: smiling, hand: hand), at += Duration(milliseconds: every)),
    ];
    setUp(() {
      j = Judge();
      at = Duration.zero;
    });

    test('everyone has to smile, for longer than one look, and once is one photo', () {
      expect(looks([(2, 1, false), (2, 2, false)]), [null, null]);
      expect(looks([(2, 2, false), (2, 2, false), (2, 2, false)]).nonNulls, [Sense.smile]);
      // The smile stays.
      expect(looks(List.filled(20, (2, 2, false))).nonNulls, isEmpty);
      // One look without it is a mistake of the finder and no new smile.
      expect(looks([(2, 0, false), (2, 2, false), (2, 2, false), (2, 2, false)]).nonNulls, isEmpty);
      expect(looks([...List.filled(5, (2, 0, false)), ...List.filled(4, (2, 2, false))]).nonNulls, [Sense.smile]);
    });

    test('nobody is no smile', () => expect(looks(List.filled(9, (0, 0, false))).nonNulls, isEmpty));

    test('a hand has to stay up for a moment, and to go down before the next', () {
      expect(looks([(0, 0, true), (0, 0, false), (0, 0, true)]).nonNulls, isEmpty);
      expect(looks(List.filled(3, (0, 0, true))).nonNulls, [Sense.hand]);
      expect(looks(List.filled(9, (0, 0, true))).nonNulls, isEmpty);
      expect(looks([...List.filled(7, (0, 0, false)), ...List.filled(4, (0, 0, true))]).nonNulls, [Sense.hand]);
    });

    test('a word is once, also when it is heard twice', () {
      expect(j.look(const Sensed(word: true), const Duration(seconds: 1)), Sense.word);
      expect(j.look(const Sensed(word: true), const Duration(seconds: 2)), isNull);
      expect(j.look(const Sensed(word: true), const Duration(seconds: 5)), Sense.word);
    });
  });

  late TestCamera camera;
  ProviderContainer app(_Senses senses, Map<String, Object?> settings) {
    camera = TestCamera();
    final c = ProviderContainer(
      overrides: [
        placesProvider.overrideWithValue(tempPlaces()),
        settingsProvider.overrideWith(() => Settings(settings)),
        openLiveProvider.overrideWithValue((LiveShape _, Recipe _) async => TestLive()),
        sensesProvider.overrideWithValue(senses),
        ...shelfOverrides(camera: camera).cast(),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> until(bool Function() what, String why) async {
    for (var i = 0; i < 500 && !what(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(what(), isTrue, reason: why);
  }

  test('nothing looks or listens before a person turns it on, and only while the camera runs', () async {
    final senses = _Senses(), c = app(senses, {});
    c.listen(handsFreeProvider, (_, _) {});
    await c.read(sensesHereProvider.future);
    await c.read(shooterProvider.notifier).open();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(senses.asked, isEmpty);
    c.read(settingsProvider.notifier).set(smileSetting, true);
    await until(() => senses.asked.length == 1, 'it looks');
    expect(senses.asked.single, const SenseWish(smile: true));
    c.read(settingsProvider.notifier).set(wordOnSetting, true);
    await until(() => senses.asked.length == 2, 'it looks and listens');
    expect(senses.asked.last, const SenseWish(smile: true, word: 'cheese'));
    c.read(settingsProvider.notifier).set(wordOnSetting, false);
    c.read(settingsProvider.notifier).set(smileSetting, false);
    await until(() => !senses.now!.hasListener, 'it stopped');
  });

  test('a smile shoots at once, also with a timer on, and a hand counts to three', () async {
    final senses = _Senses(), c = app(senses, {'smile': true, 'hand': true, 'timer': 10});
    c.listen(handsFreeProvider, (_, _) {});
    await c.read(sensesHereProvider.future);
    await c.read(shooterProvider.notifier).open();
    await until(() => senses.now != null, 'it looks');
    for (var i = 0; i < 4; i++) {
      senses.now!.add(const Sensed(faces: 1, smiling: 1));
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    await until(() => camera.taken == 1, 'the smile');
    for (var i = 0; i < 5; i++) {
      senses.now!.add(const Sensed(faces: 1, hand: true));
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    expect(c.read(shooterProvider).countdown, 3);
    expect(camera.taken, 1);
    await until(() => camera.taken == 2, 'the hand');
  });

  test('a device without a sense does not ask for it', () async {
    final senses = _Senses({Sense.word}), c = app(senses, {'smile': true, 'hand': true});
    c.listen(handsFreeProvider, (_, _) {});
    await c.read(sensesHereProvider.future);
    await c.read(shooterProvider.notifier).open();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(senses.asked, isEmpty);
  });

  testWidgets('a page over the camera closes the eyes and ears', (t) async {
    final senses = _Senses();
    final c = app(senses, {'smile': true});
    final router = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          navigatorKey: router,
          theme: yfTheme(YfBrand.yfcm.dark),
          home: const Scaffold(body: HandsFreeSign()),
        ),
      ),
    );
    await t.runAsync(() => c.read(shooterProvider.notifier).open());
    await t.pumpAndSettle();
    expect(senses.now!.hasListener, isTrue);
    unawaited(router.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('roll'))));
    await t.pumpAndSettle();
    expect(senses.now!.hasListener, isFalse);
    router.currentState!.pop();
    await t.pumpAndSettle();
    expect(senses.now!.hasListener, isTrue);
    expect(senses.asked, hasLength(2));
  });

  testWidgets('the sign says what is on, and why it does not work', (t) async {
    asPhone(t, size: const Size(320, 568), words: 1.6);
    Future<void> show(HandsFreeState s) => t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [handsFreeProvider.overrideWithBuild((_, _) => s)],
        child: MaterialApp(
          theme: yfTheme(YfBrand.yfcm.dark),
          home: const Scaffold(body: Center(child: HandsFreeSign())),
        ),
      ),
    );
    await show(const HandsFreeState());
    expect(find.byType(Icon), findsNothing);
    await show(const HandsFreeState(on: {Sense.smile, Sense.word}, word: 'cheese'));
    expect(find.byType(Icon), findsNWidgets(2));
    expect(find.bySemanticsLabel(RegExp('smiles.*cheese')), findsOneWidget);
    await show(const HandsFreeState(on: {Sense.word}, word: 'x', deaf: true));
    expect(find.textContaining('microphone'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
