// The moment around a photo: it plays, and another picture of it becomes the photo.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/darkroom.dart';
import 'package:yfcm/core/film/plays.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/moment_page.dart';
import 'package:yfcm/roll/roll_page.dart';

import '../help/app.dart';
import '../help/film.dart';

class _Quiet extends Darkroom {
  @override
  void develop(String id) {}
}

void main() {
  testWidgets('another picture of the moment becomes the photo, and the first one comes back', (t) async {
    asPhone(t, size: const Size(320, 568), words: 1.6);
    final places = tempPlaces();
    fillRoll(places, 1, from: DateTime(2024, 5, 4));
    final index = places.file('index.json');
    final all = jsonDecode(index.readAsStringSync()) as Map<String, Object?>;
    final folder = '${places.shots.path}/${all.keys.single}';
    File('$folder/live.mp4').writeAsStringSync('film');
    (all.values.single! as Map<String, Object?>).addAll({
      'film': 'live.mp4',
      'plain': 'live-plain.mp4',
      'moment': 1.5,
      'seconds': 3,
      'liveOf': 'ruby',
    });
    index.writeAsStringSync(jsonEncode(all));
    File('$folder/shot.json').writeAsStringSync(jsonEncode(all.values.single));
    final player = TestPlayer()..long = 3;
    final asked = <(String, double)>[];
    await t.pumpWidget(
      inApp(
        const RollPage(start: '202454-12000-000'),
        places: places,
        others: {'/moment/:id': (s) => MomentPage(id: s.pathParameters['id']!)},
        overrides: [
          darkroomProvider.overrideWith(_Quiet.new),
          openFilmProvider.overrideWithValue((_, _) async => player),
          stillOfProvider.overrideWithValue((film, at, to) async {
            asked.add((film.split('/').last, at));
            File(to).writeAsBytesSync(tinyJpeg);
          }),
        ],
      ),
    );
    await onDisk(t);
    final ref = ProviderScope.containerOf(t.element(find.byType(RollPage)));
    await t.tap(find.bySemanticsLabel('Play the moment'));
    await t.pump(const Duration(milliseconds: 100));
    expect(player.on, isTrue);
    player.on = false;
    await t.pump(const Duration(milliseconds: 100));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Choose another picture of the moment'));
    await t.pumpAndSettle();
    final line = find.bySemanticsLabel('Place in the film');
    await t.tapAt(t.getTopLeft(line) + Offset(t.getSize(line).width * 0.8, 20));
    await t.pumpAndSettle();
    expect(player.at, closeTo(2.4, 0.03));
    await t.tap(find.text('Make this the photo'));
    await onDisk(t, until: find.byType(RollPage));
    await onDisk(t);
    expect(asked.single.$1, 'live-plain.mp4');
    var shot = ref.read(shotsProvider).single;
    expect(shot.original, startsWith('frame-'));
    expect(shot.moment, closeTo(2.4, 0.03));
    expect(File('$folder/original.jpg').existsSync(), isTrue);
    await t.tap(find.bySemanticsLabel('Choose another picture of the moment'));
    await t.pumpAndSettle();
    await t.tap(find.text('Back to the first photo'));
    await onDisk(t);
    shot = ref.read(shotsProvider).single;
    expect((shot.original, shot.moment), ('original.jpg', 1.5));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
