import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/slots.dart';
import 'between.dart';

/// Where photos of the roll can go besides other apps.
List<ShotTool> rollTools(Ref ref) => [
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
];
