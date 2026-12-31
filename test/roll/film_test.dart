// A film in the roll: it plays, is pulled, gets a slow part, and says what is wrong when it cannot be opened.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/errors.dart';
import 'package:yfcm/core/film/plays.dart';
import 'package:yfcm/core/files/places.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/roll_page.dart';

import '../help/app.dart';
import '../help/film.dart';

void main() {
  late Places places;
  late TestPlayer player;

  Future<void> open(WidgetTester t, {double fps = 30, Size size = const Size(390, 844), double words = 1}) async {
    asPhone(t, size: size, words: words);
    places = tempPlaces();
    player = TestPlayer();
    fillFilm(places, fps: fps);
    await t.pumpWidget(
      inApp(
        const RollPage(start: 'film'),
        places: places,
        overrides: [
          openFilmProvider.overrideWithValue((path, slow) async {
            if (!File(path).existsSync()) throw YfTrouble(Trouble.filmUnknown);
            player.told.add('open ${path.split('/').last}');
            return player;
          }),
        ],
      ),
    );
    await onDisk(t);
  }

  ProviderContainer ref(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(RollPage)));

  testWidgets('it plays the one with the look, and lets go of it with the page', (t) async {
    await open(t);
    expect(player.told, isEmpty);
    await t.tap(find.bySemanticsLabel('Play').first);
    await t.pump(const Duration(milliseconds: 100));
    expect(player.told, ['open film.mov', 'play']);
    expect(find.byKey(const ValueKey('film plays')), findsOneWidget);
    player.at = 2;
    await t.pump(const Duration(milliseconds: 120));
    expect(find.text('0:02'), findsOneWidget);
    // Pulled to three quarters.
    final line = find.bySemanticsLabel('Place in the film');
    await t.tapAt(t.getTopLeft(line) + Offset(t.getSize(line).width * 0.75, 20));
    await t.pump(const Duration(milliseconds: 50));
    expect(player.at, closeTo(3, 0.05));
    await t.tap(find.bySemanticsLabel('Sound off'));
    await t.pump();
    expect(player.told.last, 'quiet');
    player.on = false;
    await t.pump(const Duration(milliseconds: 120));
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    expect(player.told.last, 'close');
  });

  testWidgets('a film with many pictures gets a slow part, and the shot keeps it', (t) async {
    await open(t, fps: 120, size: const Size(320, 568), words: 1.6);
    await t.tap(find.bySemanticsLabel('4 times slower'));
    await onDisk(t);
    expect(player.part, (from: 1.0, to: 3.0, times: 4.0));
    expect(ref(t).read(shotsProvider).single.slow, player.part);
    final until = find.bySemanticsLabel('Slow until');
    final g = await t.startGesture(t.getCenter(until));
    await g.moveBy(const Offset(-30, 0));
    await g.moveBy(const Offset(-10, 0));
    await g.up();
    await onDisk(t);
    expect(player.part!.to, lessThan(3));
    expect(player.part!.from, 1);
    await t.tap(find.bySemanticsLabel('As it was'));
    await onDisk(t);
    expect(ref(t).read(shotsProvider).single.slow, isNull);
    expect(find.bySemanticsLabel('8 times slower'), findsNothing, reason: '15 pictures a second would jerk');
    expect(t.takeException(), isNull);
  });

  testWidgets('a film that is not here says where it is', (t) async {
    await open(t);
    File(ref(t).read(shotsProvider).single.filmPath).deleteSync();
    await t.tap(find.bySemanticsLabel('Play').first);
    await onDisk(t);
    expect(find.textContaining('not here now'), findsOneWidget);
    expect(find.bySemanticsLabel('4 times slower'), findsNothing);
  });
}
