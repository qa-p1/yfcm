import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/place.dart';
import 'package:yfcm/core/seen.dart';
import 'package:yfcm/core/shots.dart';
import 'package:yfcm/roll/quiet_work.dart';

import '../help/app.dart';

class _Here extends Whereabouts {
  final followed = <bool>[];
  @override
  Future<bool> can() async => true;
  @override
  Future<void> follow(bool on) async => followed.add(on);
  @override
  Future<Spot?> here() async => const Spot(22.7, 75.9);
}

class _Cable extends SystemEyes {
  int asked = 0;
  @override
  Future<bool> charging() async {
    asked++;
    return false;
  }
}

void main() {
  testWidgets('a new photo gets its place while places are on, and photos are looked at only with a cable', (t) async {
    final places = tempPlaces();
    fillRoll(places, 1);
    final here = _Here(), cable = _Cable();
    await t.pumpWidget(
      inApp(
        const QuietWork(child: Text('app')),
        places: places,
        settings: const {'place': true},
        overrides: [whereaboutsProvider.overrideWithValue(here), systemEyesProvider.overrideWithValue(cable)],
      ),
    );
    await onDisk(t);
    expect(here.followed, [true]);
    final c = ProviderScope.containerOf(t.element(find.text('app')));
    final shots = c.read(shotsProvider.notifier);
    await t.runAsync(() async {
      final f = shots.folder();
      await shots.add(
        Shot(id: f.path.split('/').last, folder: f.path, taken: DateTime.now(), original: 'a.jpg', camera: 'ruby'),
      );
    });
    await onDisk(t);
    expect([for (final s in c.read(shotsProvider)) s.spot], [const Spot(22.7, 75.9), null]);
    expect(cable.asked, 0);
    await t.pump(const Duration(seconds: 20));
    await t.pump(const Duration(minutes: 1));
    expect(cable.asked, 1);
    await t.pumpWidget(const SizedBox());
  });
}
