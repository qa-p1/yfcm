import 'package:yf_kit/yf_kit.dart';

import '../core/depth.dart';
import '../core/modes.dart';
import 'film/modes.dart';
import 'modes/growing.dart';
import 'modes/long.dart';
import 'modes/over.dart';
import 'modes/panels.dart';
import 'modes/portrait.dart';
import 'modes/pro_modes.dart';
import 'modes/sweeping.dart';

/// The modes of the camera page, in the order of the strip. A new one comes in here with one entry.
final cameraModes = <ShootMode>[
  // Film and photo stand beside each other, as in the camera app of a phone. The app starts with a photo.
  filmModes.first,
  photoMode,
  ...filmModes.skip(1),
  ShootMode(
    id: 'long',
    name: 'long',
    icon: Ph.hourglassMedium,
    press: pressLong,
    leave: leaveLong,
    says: (run) => run.busy ? 'End it and keep the photo' : 'Begin a long photo',
    panel: (_) => const LongPanel(),
    over: (_) => const LongOver(),
  ),
  ShootMode(
    id: portraitId,
    name: 'portrait',
    icon: Ph.userFocus,
    panel: (_) => const PortraitPanel(),
    over: (_) => const PortraitOver(),
  ),
  const ShootMode(id: 'booth', name: 'booth', icon: Ph.rows, page: '/booth'),
  ShootMode(
    id: 'double',
    name: 'double',
    icon: Ph.circlesThree,
    words: const {'double'},
    press: pressDouble,
    leave: leaveGrowing,
    says: (run) => run.have == 0 ? 'Take the first exposure' : 'Take exposure ${run.have + 1}',
    panel: (_) => const DoublePanel(),
  ),
  ShootMode(
    id: 'half',
    name: 'half',
    icon: Ph.columns,
    words: const {'half'},
    press: pressHalf,
    leave: leaveGrowing,
    says: (run) => run.have == 0 ? 'Take the first half' : 'Take the second half',
    panel: (_) => const HalfPanel(),
    over: (_) => const CountOver(words: 'Two pictures side by side'),
  ),
  ShootMode(
    id: 'four',
    name: 'four',
    icon: Ph.squaresFour,
    words: const {'four in one', 'grid 4'},
    press: pressFour,
    leave: leaveGrowing,
    says: (run) => run.busy ? 'Stop' : 'Take several pictures',
    panel: (_) => const FourPanel(),
  ),
  ShootMode(
    id: 'wiggle',
    name: 'wiggle',
    icon: Ph.vibrate,
    words: const {'wiggle'},
    press: pressWiggle,
    leave: leaveSweeping,
    says: (run) => run.busy ? 'Stop' : 'Begin, then move to the right',
    panel: (_) => const WigglePanel(),
    over: (_) => const WiggleOver(),
  ),
  ShootMode(
    id: 'wide',
    name: 'wide',
    icon: Ph.panorama,
    words: const {'sweep'},
    press: pressWide,
    leave: leaveSweeping,
    says: (run) => run.busy ? 'End the wide picture' : 'Begin a wide picture',
    panel: (_) => const WidePanel(),
    over: (_) => const WideOver(),
    whole: true,
  ),
  ShootMode(
    id: 'clone',
    name: 'clone',
    icon: Ph.users,
    press: pressClone,
    leave: leaveGrowing,
    says: (run) => run.have == 0 ? 'Take the first picture' : 'Take picture ${run.have + 1}',
    panel: (_) => const ClonePanel(),
    over: (_) => const CountOver(words: 'The phone stays, somebody walks on'),
  ),
  ShootMode(
    id: 'slit',
    name: 'slit',
    icon: Ph.splitHorizontal,
    press: pressSlit,
    leave: leaveSweeping,
    says: (run) => run.busy ? 'Stop' : 'Open the slit',
    panel: (_) => const SlitPanel(),
    over: (_) => const SlitOver(),
  ),
  ...proModes,
];
