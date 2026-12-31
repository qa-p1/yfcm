import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/settings_list.dart';
import 'door.dart';

List<SettingEntry> deskSettings() => [
  SettingEntry.page(
    part: SettingPart.photos,
    name: 'Backup',
    says: 'Photos, looks and settings in one file, and back.',
    words: 'save export zip restore',
    icon: Ph.archive,
    open: (context, _) => unawaited(context.push('/backup')),
  ),
  if (isDesk) ...[
    SettingEntry.page(
      part: SettingPart.photos,
      name: 'Many photos at once',
      says: 'A look on a whole folder, also on one that is watched.',
      words: 'batch folder',
      icon: Ph.stack,
      open: (context, _) => unawaited(context.push('/batch')),
    ),
    SettingEntry.page(
      part: SettingPart.app,
      name: 'Keys',
      says: 'What each key of the keyboard does.',
      words: 'shortcuts keyboard',
      icon: Ph.keyboard,
      open: (context, _) => unawaited(context.push('/keys')),
    ),
  ],
];
