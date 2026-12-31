// Films, the shutter that is held, and bursts, without an engine.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yfcm/camera/film/over.dart';
import 'package:yfcm/camera/modes.dart';
import 'package:yfcm/camera/shutter_row.dart';
import 'package:yfcm/core/burst.dart';
import 'package:yfcm/core/capture/capture.dart';
import 'package:yfcm/core/capture/hands.dart';
import 'package:yfcm/core/capture/shake.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/errors.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/film/films.dart';
import 'package:yfcm/core/film/both.dart';
import 'package:yfcm/core/film/choices.dart';
import 'package:yfcm/core/film/plays.dart';
import 'package:yfcm/core/film/pull.dart';
import 'package:yfcm/core/film/stop.dart';
import 'package:yfcm/core/rust.dart';
import 'package:yfcm/core/settings.dart';
import 'package:yfcm/core/film/reel.dart';
import 'package:yfcm/core/live.dart';
import 'package:yfcm/core/modes.dart';
import 'package:yfcm/core/moving.dart';
import 'package:yfcm/core/shooter.dart';
import 'package:yfcm/core/shots.dart';

import '../help/app.dart';
import '../help/camera.dart';
import '../help/film.dart';
import '../help/shelf.dart';

class _Quiet extends Darkroom {
  @override
  void develop(String id) {}
}

void main() {
  late ProviderContainer ref;
  late Places places;
  late TestReel reel;
  late TestHands hands;
  late TestCamera camera;

  Future<void> open(WidgetTester t, {Map<String, Object?> settings = const {}, String mode = 'photo'}) async {
    asPhone(t);
    places = tempPlaces();
    reel = TestReel();
    hands = TestHands();
    camera = TestCamera();
    await t.pumpWidget(
      inApp(
        Builder(
          builder: (context) {
            ref = ProviderScope.containerOf(context);
            return Material(
              type: MaterialType.transparency,
              child: Center(child: ShutterRow(onControls: () {}, controls: false)),
            );
          },
        ),
        places: places,
        settings: {'camera': 'ruby', ...settings},
        overrides: [
          ...shelfOverrides(camera: camera),
          darkroomProvider.overrideWith(_Quiet.new),
          shakeProvider.overrideWithValue(const Stream.empty()),
          openLiveProvider.overrideWithValue((_, recipe) async => TestLive()),
          modesProvider.overrideWithValue(cameraModes),
          reelProvider.overrideWithValue(reel),
          handsProvider.overrideWithValue(hands),
          judgeProvider.overrideWithValue((paths) async => [for (final (i, _) in paths.indexed) i == 2 ? 1 : 0.2]),
        ],
      ),
    );
    await onDisk(t);
    ref
      ..listen(shooterProvider, (_, _) {})
      ..listen(filmsProvider, (_, _) {});
    unawaited(ref.read(shooterProvider.notifier).open());
    await onDisk(t);
    if (mode != 'photo') {
      ref.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.id == mode));
      await onDisk(t);
    }
  }

  /// Real files are written while time goes by.
  Future<void> wait(WidgetTester t, [int ms = 100]) async {
    for (var i = 0; i < ms / 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3)));
      await t.pump(const Duration(milliseconds: 10));
    }
  }

  /// A busy machine needs longer to write a photo or a film.
  Future<void> shots(WidgetTester t, int n) async {
    for (var i = 0; i < 50 && ref.read(shotsProvider).length < n; i++) {
      await wait(t);
    }
  }

  Future<void> rest(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  List<Shot> roll() => ref.read(shotsProvider);

  testWidgets('the red button begins and ends a film, and it lies in the roll with its look beside it', (t) async {
    await open(t, mode: 'video');
    expect(reel.staged, isNotNull);
    expect(reel.staged!.high / reel.staged!.wide, closeTo(16 / 9, 0.01));
    await t.tap(find.bySemanticsLabel('Film'));
    await wait(t);
    expect(ref.read(filmingProvider), isTrue);
    expect(reel.orders.single.plan.fps, 30);
    expect(reel.orders.single.plan.rate, 48000);
    await t.tap(find.bySemanticsLabel('Pause'));
    await wait(t);
    expect(reel.pauses, [true]);
    await t.tap(find.bySemanticsLabel('Go on'));
    await wait(t);
    expect(reel.pauses, [true, false]);
    // A photo in the middle of it.
    await t.tap(find.bySemanticsLabel('Take a photo'));
    await wait(t, 200);
    await shots(t, 1);
    expect(roll().single.isFilm, isFalse);
    await t.tap(find.bySemanticsLabel('Stop filming'));
    await wait(t, 300);
    await shots(t, 2);
    final film = roll().firstWhere((s) => s.isFilm);
    expect(film.original, 'original.mp4');
    expect(film.rest['looked'], 'film.mp4');
    expect(film.rest['seconds'], 2.5);
    expect(ref.read(filmingProvider), isFalse);
    // The film was the shot, so no photo was taken by the camera.
    expect(camera.taken, 0);
    await rest(t);
  });

  testWidgets('without its plain film the one with the look is the original, and the recipe says so', (t) async {
    await open(t, mode: 'video', settings: {'filmKeep': false});
    await t.tap(find.bySemanticsLabel('Film'));
    await wait(t);
    await t.tap(find.bySemanticsLabel('Stop filming'));
    await wait(t, 300);
    expect(reel.orders.single.plain, isEmpty);
    final film = roll().single;
    expect((film.original, film.rest['looked']), ('original.mp4', null));
    expect((await t.runAsync(film.recipe))!.rest['baked'], true);
    await rest(t);
  });

  testWidgets('without a microphone it films in silence and says so', (t) async {
    await open(t, mode: 'video');
    hands.heard = Heard.refused;
    ref.read(filmsProvider.notifier);
    ref.read(modeProvider.notifier).step(1);
    ref.read(modeProvider.notifier).step(-1);
    await wait(t);
    await t.tap(find.bySemanticsLabel('Film'));
    await wait(t);
    expect(reel.orders.single.plan.rate, 0);
    expect(ref.read(shooterProvider).trouble, Trouble.earsRefused);
    // Only the press asks. Choosing the mode does not.
    expect(hands.asked.last, isTrue);
    expect(hands.asked.first, isFalse);
    await t.tap(find.bySemanticsLabel('Stop filming'));
    await wait(t, 300);
    await rest(t);
  });

  testWidgets('a full disk ends the film, and it is kept', (t) async {
    await open(t, mode: 'video');
    await t.tap(find.bySemanticsLabel('Film'));
    await wait(t);
    reel
      ..seconds = 4
      ..trouble = 'full';
    await wait(t, 600);
    expect(ref.read(filmingProvider), isFalse);
    expect(ref.read(shooterProvider).trouble, Trouble.filmFull);
    expect(roll().single.isFilm, isTrue);
    await rest(t);
  });

  testWidgets('a tap takes a photo; held, it films as long as the finger stays and the photo is not kept', (t) async {
    await open(t);
    final shutter = t.getCenter(find.byType(Shutter));
    await t.tapAt(shutter);
    await wait(t, 200);
    expect(roll().single.isFilm, isFalse);
    final g = await t.startGesture(shutter);
    await wait(t, 600);
    expect(ref.read(filmingProvider), isTrue);
    expect(ref.read(modeProvider).id, 'photo');
    await g.up();
    await wait(t, 400);
    expect(ref.read(filmingProvider), isFalse);
    expect(roll().where((s) => s.isFilm && s.gone == null), hasLength(1));
    expect(roll().where((s) => !s.isFilm && s.gone == null), hasLength(1));
    await rest(t);
  });

  testWidgets('slid to the right it goes on without the finger, until the next press', (t) async {
    await open(t);
    final shutter = t.getCenter(find.byType(Shutter));
    final g = await t.startGesture(shutter);
    await wait(t, 600);
    await g.moveBy(const Offset(40, 0));
    await wait(t);
    await g.moveBy(const Offset(40, 0));
    await wait(t);
    await g.up();
    await wait(t, 300);
    expect(ref.read(filmingProvider), isTrue);
    await t.tapAt(shutter);
    await wait(t, 400);
    expect(ref.read(filmingProvider), isFalse);
    expect(roll().where((s) => s.isFilm), hasLength(1));
    await rest(t);
  });

  testWidgets('slid to the left it takes photos until the finger goes, and suggests the best', (t) async {
    await open(t);
    final g = await t.startGesture(t.getCenter(find.byType(Shutter)));
    await wait(t, 60);
    await g.moveBy(const Offset(-40, 0));
    await wait(t, 300);
    expect(ref.read(burstProvider), greaterThan(2));
    await g.up();
    await wait(t, 500);
    expect(ref.read(burstProvider), isNull);
    final burst = roll().singleWhere((s) => s.gone == null);
    expect(burst.burst.length, greaterThan(2));
    expect(burst.best.first, burst.burst[2]);
    expect(burst.original, burst.burst[2]);
    for (final n in burst.burst) {
      expect(File(p.join(burst.folder, n)).existsSync(), isTrue);
    }
    expect(camera.told.any((s) => s.quick), isTrue);
    expect(camera.told.last.quick, isFalse);
    final kept = await t.runAsync(() => ref.read(burstProvider.notifier).keep(burst, burst.burst.take(2), rest: false));
    expect(kept, hasLength(2));
    await wait(t);
    expect(roll().where((s) => s.gone == null), hasLength(2));
    await rest(t);
  });

  testWidgets('the last seconds are kept while the mode is on, and one press makes a film of them', (t) async {
    await open(t, mode: 'before', settings: {'holdUp': 10});
    expect(reel.rings.last, 10);
    await t.tap(find.bySemanticsLabel('Keep the last seconds'));
    await wait(t, 300);
    expect(reel.saves.single.before, 10);
    expect(roll().single.isFilm, isTrue);
    ref.read(modeProvider.notifier).use(photoMode);
    await wait(t);
    expect(reel.rings.last, 0);
    expect(reel.staged, isNull);
    await rest(t);
  });

  testWidgets('a time lapse has no sound and says how quick it is', (t) async {
    await open(t, mode: 'lapse', settings: {'lapseTimes': 60});
    await t.tap(find.bySemanticsLabel('Begin a time lapse'));
    await wait(t);
    expect((reel.orders.single.lapse, reel.orders.single.plan.rate), (60, 0));
    await t.tap(find.bySemanticsLabel('End the time lapse'));
    await wait(t, 300);
    expect(roll().single.rest['lapse'], 60);
    await rest(t);
  });

  testWidgets('slow motion takes the speed it needs and as much of the size as goes with it', (t) async {
    await open(t, mode: 'slow', settings: {'slowTimes': 4});
    expect(hands.wishes.last!.fps, 120);
    expect(hands.wishes.last!.short, 720);
    await t.tap(find.bySemanticsLabel('Film in slow motion'));
    await wait(t);
    final plan = reel.orders.single.plan;
    expect((plan.fps, plan.wide, plan.high), (120, 720, 1280));
    // So many pictures are written once and not twice.
    expect(reel.orders.single.plain, isEmpty);
    await t.tap(find.bySemanticsLabel('Stop filming'));
    await wait(t, 300);
    final slow = roll().single.slow!;
    expect(slow.times, 4);
    expect(slow.from, closeTo(2.5 * 0.15, 0.01));
    ref.read(modeProvider.notifier).use(photoMode);
    await wait(t);
    expect(ref.read(finderProvider).fps, 0);
    await rest(t);
  });

  testWidgets('long light lets the camera leave its shutter open', (t) async {
    await open(t, mode: 'lapse', settings: {'lapseLong': 2});
    expect(hands.wishes.last!.fps, 1);
    await t.tap(find.bySemanticsLabel('Begin a time lapse'));
    await wait(t);
    expect(reel.orders.single.long, 2);
    await t.tap(find.bySemanticsLabel('End the time lapse'));
    await wait(t, 300);
    await rest(t);
  });

  testWidgets('deep colours are written by the system, beside the film with the look or without one', (t) async {
    await open(t, mode: 'video', settings: {'filmPack': 'prores'});
    hands.able = const FilmCan(fastest: {1080: 30}, deep: {'prores', 'hevc10'});
    ref.read(modeProvider.notifier)
      ..use(photoMode)
      ..use(cameraModes.firstWhere((m) => m.id == 'video'));
    // The lens is asked again only when it changes, so it says so here.
    ref.read(filmsProvider.notifier).askAgain();
    await wait(t);
    await t.tap(find.bySemanticsLabel('Film'));
    await wait(t);
    expect(hands.direct_, ['prores']);
    expect((reel.orders.single.looked.isEmpty, reel.orders.single.plain.isEmpty), (false, true));
    await t.tap(find.bySemanticsLabel('Pause'));
    await wait(t);
    expect(hands.direct_.last, 'true');
    await t.tap(find.bySemanticsLabel('Stop filming'));
    await wait(t, 300);
    expect(roll().single.original, 'original.mov');
    ref.read(settingsProvider.notifier).set(filmLookToo, false);
    await wait(t);
    await t.tap(find.bySemanticsLabel('Film'));
    await wait(t);
    expect(reel.orders.last.looked, isEmpty);
    await t.tap(find.bySemanticsLabel('Stop filming'));
    await wait(t, 300);
    expect(roll().first.rest['looked'], isNull);
    await rest(t);
  });

  testWidgets('the focus goes from one mark to the other in the chosen time', (t) async {
    await open(t, mode: 'video', settings: {'pullSeconds': 1});
    final pull = ref.read(focusPullProvider.notifier);
    hands.stands = 0.2;
    await pull.mark(0);
    hands.stands = 0.8;
    await pull.mark(1);
    expect(ref.read(focusPullProvider).ready, isTrue);
    hands.focused.clear();
    await pull.pull();
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(ref.read(focusPullProvider).at, 0);
    expect(hands.focused, isNotEmpty);
    expect(hands.focused.first, greaterThan(0.6));
    for (var i = 0; i < 40; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(hands.focused.last, 0.2);
    expect(ref.read(focusPullProvider).moves, isFalse);
    final down = [for (var i = 1; i < hands.focused.length; i++) hands.focused[i] <= hands.focused[i - 1]];
    expect(down.every((d) => d), isTrue);
    await rest(t);
  });

  testWidgets('single pictures become a film, one can be taken back, and nothing is lost', (t) async {
    await t.runAsync(Rust.ready);
    await open(t, mode: 'stop');
    reel.photo = File('assets/samples/coffee.jpg').readAsBytesSync();
    final shutter = t.getCenter(find.byType(Shutter));
    for (var i = 0; i < 4; i++) {
      await t.tapAt(shutter);
      await wait(t, 100);
    }
    final now = ref.read(stopMotionProvider)!;
    expect(now.pictures, hasLength(4));
    expect(File(now.at(3)).existsSync(), isTrue);
    await t.runAsync(ref.read(stopMotionProvider.notifier).back);
    expect(ref.read(stopMotionProvider)!.pictures, hasLength(3));
    // Leaving the mode makes the film.
    ref.read(modeProvider.notifier).use(photoMode);
    for (var i = 0; i < 200 && roll().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(milliseconds: 10));
    }
    expect(ref.read(shooterProvider).trouble, isNull);
    final film = roll().single;
    expect(film.isFilm, isTrue);
    expect((film.rest['stop'], film.rest['fps']), (3, 12));
    expect(File(film.filmPath).lengthSync(), greaterThan(1000));
    await wait(t, 100);
    expect(ref.read(stopMotionProvider), isNull);
    await rest(t);
  });

  testWidgets('both sides: the second camera runs, lies on the first, and a photo is a page of two', (t) async {
    await open(t);
    ref.listen(bothProvider, (_, _) {});
    ref.read(settingsProvider.notifier).set(bothWay, 'small');
    await wait(t, 200);
    expect(hands.sides, [1]);
    expect(reel.staged, isNotNull);
    expect(reel.insets.last![2], closeTo(0.32, 0.001));
    ref.read(bothProvider.notifier).turn();
    await wait(t);
    expect(reel.insets.last![0], greaterThan(0.6));
    await t.tapAt(t.getCenter(find.byType(Shutter)));
    await wait(t, 300);
    final shot = roll().single;
    expect(shot.isPage, isTrue);
    final page = jsonDecode(shot.pageFile.readAsStringSync()) as Map<String, Object?>;
    final cells = (page['cells']! as List).cast<Map<String, Object?>>();
    expect(cells.map((c) => (c['files']! as List).single), ['1.jpg', '2.jpg']);
    for (final c in cells) {
      expect(File('${shot.folder}/${(c['files']! as List).single}').existsSync(), isTrue);
    }
    // Two files: two films begin with one press, and both end with the next.
    ref.read(settingsProvider.notifier).set(bothWay, 'files');
    ref.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.id == 'video'));
    await wait(t, 200);
    expect(reel.insets.last, isNull);
    await t.tap(find.bySemanticsLabel('Film'));
    await wait(t, 300);
    expect(reel.orders, hasLength(2));
    await t.tap(find.bySemanticsLabel('Stop filming'));
    await wait(t, 400);
    expect(roll().where((s) => s.isFilm), hasLength(2));
    ref.read(settingsProvider.notifier).set(bothWay, 'off');
    await wait(t);
    expect(hands.sides.last, isNull);
    await rest(t);
  });

  testWidgets('quiet mode has no flash and no sound, and the screen goes dark until a touch', (t) async {
    await open(t, settings: {'quiet': true, 'flash': 'always'});
    expect((camera.told.last.quiet, camera.told.last.flash), (true, FlashMode.off));
    await rest(t);
    await t.pumpWidget(
      inApp(
        const QuietVeil(child: Text('page')),
        places: places,
        settings: {'quiet': true},
      ),
    );
    await t.pump(const Duration(seconds: 3));
    await t.pump(const Duration(seconds: 1));
    double dark() => t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
    expect(dark(), 0.9);
    await t.tapAt(t.getCenter(find.byType(QuietVeil)));
    await t.pump();
    expect(dark(), 0.45);
    await t.pump(const Duration(seconds: 3));
    await rest(t);
  });

  testWidgets('a live photo is in the roll at once, and its moment comes after it', (t) async {
    await open(t, settings: {'live': true});
    expect(reel.staged, isNotNull);
    expect(reel.staged!.high / reel.staged!.wide, closeTo(4 / 3, 0.01));
    expect(reel.rings.last, 1.5);
    await t.tapAt(t.getCenter(find.byType(Shutter)));
    await wait(t, 300);
    final shot = roll().single;
    expect((shot.original, shot.film), ('original.jpg', 'live.mp4'));
    expect(shot.lives, isTrue);
    expect(shot.moment, 2);
    expect(shot.rest['living'], isNull);
    expect(reel.saves.single.order.plan.liveId, matches(RegExp(r'^[0-9A-F]{8}-[0-9A-F]{4}-4[0-9A-F]{3}-[89AB]')));
    // With another camera the look of the film would be wrong, so the photo stands still.
    expect(shot.copyWith(camera: 'frost').lives, isFalse);
    // A mode that makes one picture out of several keeps no moment.
    ref.read(modeProvider.notifier).use(cameraModes.firstWhere((m) => m.id == 'double'));
    await wait(t);
    expect(reel.rings.last, 0);
    expect(reel.staged, isNull);
    await rest(t);
  });

  test('the best of a burst are far from each other and nearly as good', () {
    final names = [for (var i = 0; i < 24; i++) '$i'];
    final how = [for (var i = 0; i < 24; i++) i == 5 || i == 6 || i == 20 ? 0.9 + i / 1000 : 0.1];
    expect(pickBest(names, how), ['20', '6']);
    expect(pickBest(['a'], [0]), ['a']);
  });
}
