import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/shots.dart';
import '../../core/slots.dart';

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
