import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/errors.dart';
import '../../core/film/room.dart';
import '../../core/shots.dart';
import '../../core/slots.dart';

/// A film from elsewhere goes into the roll and stands there, ready to be played and cut.
Future<void> openFilm(BuildContext context, String path) async {
  final app = ProviderScope.containerOf(context);
  try {
    final shot = await app.read(filmRoomProvider).bring(File(path));
    if (context.mounted) unawaited(context.push('/roll/${shot.id}'));
  } on YfTrouble catch (e) {
    if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
  }
}

String slidesWay(List<Shot> shots) =>
    Uri(path: '/slides', queryParameters: {'ids': shots.map((s) => s.id).join(',')}).toString();

/// Films that are made of photos in the roll.
List<ShotTool> filmTools(Ref ref) => [
  ShotTool(
    name: 'Slide show',
    says: 'As from a projector, with its sound, as a film',
    icon: Ph.projectorScreen,
    can: (s) => s.isNotEmpty && s.length <= 80 && s.every((s) => !s.isFilm),
    run: (context, ref, s) async => await context.push(slidesWay(s)),
  ),
];
