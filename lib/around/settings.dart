import 'package:yf_kit/yf_kit.dart';

import '../core/darkroom.dart';
import '../core/settings_list.dart';

/// Settings that belong to no page of their own.
List<SettingEntry> aroundSettings() => [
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
