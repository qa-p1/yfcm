import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/friends.dart';
import '../core/give.dart';
import '../core/seen.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import 'actions.dart';
import 'between.dart';

/// Where photos of the roll can go besides other apps of the system: to another own device, and to the other yf apps.
List<ShotTool> rollTools(Ref ref) {
  final there = ref.watch(friendsThereProvider).value ?? const <Friend>{};
  final spotOf = ref.watch(spotOfProvider);
  ShotTool friend(
    Friend f,
    String name,
    String says, {
    required bool Function(Shot) can,
    required Future<bool> Function(Friends friends, Shot shot) give,
  }) => ShotTool(
    name: name,
    says: says,
    icon: switch (f) {
      Friend.yfvp => Ph.filmSlate,
      Friend.yfgo => Ph.mapPin,
      Friend.yfme => Ph.notePencil,
    },
    can: (s) => s.length == 1 && can(s.single),
    run: (context, ref, s) async {
      try {
        if (!await give(ref.read(friendsProvider), s.single)) throw YfTrouble(Trouble.shareFailed, f.name);
      } on Object catch (e) {
        if (context.mounted) sayTrouble(context, e, or: Trouble.shareFailed);
      }
    },
  );
  return [
    ShotTool(
      name: 'To another device',
      says: 'With the original and the look',
      icon: Ph.devices,
      can: (s) => s.isNotEmpty,
      run: (context, ref, s) async {
        ref.read(lineProvider.notifier).choose(s);
        await context.push('/near');
      },
    ),
    if (there.contains(Friend.yfvp))
      friend(
        Friend.yfvp,
        'Open in yfvp',
        'To watch it there',
        can: (s) => s.isFilm,
        give: (f, s) async => f.give(Friend.yfvp, path: (await ref.read(darkroomProvider.notifier).finished(s)).path),
      ),
    if (there.contains(Friend.yfgo))
      friend(
        Friend.yfgo,
        'Show in yfgo',
        'The place on the map there',
        can: (s) => spotOf(s) != null,
        give: (f, s) => f.give(Friend.yfgo, at: spotOf(s)),
      ),
    if (there.contains(Friend.yfme))
      friend(
        Friend.yfme,
        'A note in yfme',
        'With this photo in it',
        can: (s) => !s.isFilm,
        give: (f, s) async =>
            f.give(Friend.yfme, path: (await ref.read(photoGiverProvider).files([s], const GiveWish())).single.path),
      ),
  ];
}
