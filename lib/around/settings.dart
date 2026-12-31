import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/darkroom.dart';
import '../core/settings_list.dart';

/// Settings that belong to no page of their own.
List<SettingEntry> aroundSettings() => [
  SettingEntry.page(
    part: SettingPart.devices,
    name: 'Remote',
    says: 'Another device shows the picture and shoots.',
    words: 'tripod wifi trigger self timer phone computer',
    icon: Ph.broadcast,
    open: (context, _) => unawaited(context.push('/remote')),
  ),
  const SettingEntry.choice(
    part: SettingPart.photos,
    name: 'Finished photos into my photos',
    says: 'Each one is also put with the other photos of this device.',
    words: 'save library folder gallery',
    icon: Ph.images,
    setting: saveFinished,
    choices: {true: 'On', false: 'Off'},
  ),
  const SettingEntry.choice(
    part: SettingPart.photos,
    name: 'Quality',
    says: 'Of finished photos. The original always stays whole.',
    words: 'jpeg size small',
    icon: Ph.sparkle,
    setting: quality,
    choices: {80: 'Small files', 90: 'Good', 95: 'Fine', 100: 'Best'},
  ),
];
