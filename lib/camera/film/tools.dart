import 'package:yf_kit/yf_kit.dart';

import '../../core/film/choices.dart';
import '../../core/shooter.dart';
import '../tools.dart';

/// What the controls offer about films and moments.
final filmTools = <Tool>[
  Tool(
    id: 'live',
    name: 'Live photo',
    setting: liveSetting,
    icon: (_) => Ph.target,
    choices: const {false: 'Off', true: 'On'},
  ),
  BothTool(),
  Tool(
    id: 'quiet',
    name: 'Quiet',
    setting: quietSetting,
    icon: (_) => Ph.speakerSlash,
    choices: const {false: 'Off', true: 'No sound, no flash, dark screen'},
  ),
];

/// Both sides at once. Whether a device can do it is known only after it was asked.
class BothTool extends Tool {
  BothTool()
    : super(
        id: 'both',
        name: 'Both sides',
        setting: bothWay,
        icon: (_) => Ph.pictureInPicture,
        choices: const {'off': 'Off', 'small': 'In a corner', 'half': 'Half and half', 'files': 'Two files'},
        here: (s) => s.canBoth,
      );
}
