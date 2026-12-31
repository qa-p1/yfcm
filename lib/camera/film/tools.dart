import 'package:yf_kit/yf_kit.dart';

import '../../core/film/choices.dart';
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
];
