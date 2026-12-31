import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yf_kit/yf_kit.dart';

import 'cameras.dart';
import 'looks.dart';
import 'errand.dart';
import 'shooter.dart';

/// One way to shoot. A new one is one entry in the list that `main.dart` gives to [modesProvider], and nothing else.
@immutable
class ShootMode {
  const ShootMode({
    required this.id,
    required this.name,
    required this.icon,
    this.words = const {},
    this.here,
    this.press,
    this.leave,
    this.says,
    this.panel,
    this.over,
    this.page,
    this.whole = false,
    this.films = false,
  });

  final String id;

  /// The word on the strip.
  final String name;
  final IconData icon;

  /// Words of a camera (`mode` and `frame` in its line) that switch this mode on by itself.
  final Set<String> words;

  /// Whether this device can do it. What it cannot is not on the strip.
  final bool Function(Shooting now)? here;

  /// What the shutter does, after the timer. Null takes one photo. It is called again while the mode is busy, and then it
  /// should come to an end.
  final Future<void> Function(Ref ref)? press;

  /// Another mode was chosen, or the page went away.
  final void Function(Ref ref)? leave;

  /// What the shutter does, for screen readers.
  final String Function(ModeRun run)? says;

  /// Its own few controls, a row over the lens buttons.
  final WidgetBuilder? panel;

  /// What it draws on the live picture. It must let fingers through.
  final WidgetBuilder? over;

  /// A page of its own in place of the camera page.
  final String? page;

  /// The finder shows all that the lens sees, whatever shape is chosen.
  final bool whole;

  /// The shutter is red, and the finder shows the size and the movement of a film.
  final bool films;
}

/// One photo with each press, as ever.
const photoMode = ShootMode(id: 'photo', name: 'photo', icon: Ph.camera);

/// All modes of this app in the order of the strip.
final modesProvider = Provider<List<ShootMode>>((ref) => const [photoMode]);

/// Those that this device can do now.
final modesHereProvider = Provider<List<ShootMode>>((ref) {
  ref.watch(shooterProvider.select((s) => (s.side, s.lenses)));
  final now = ref.read(shooterProvider), errand = ref.watch(errandProvider);
  return [
    for (final m in ref.watch(modesProvider))
      if (errand.shoots(m.id, page: m.page != null) && (m.here?.call(now) ?? true)) m,
  ];
});

/// What a mode is doing: how many pictures it has, how many it wants, and whether the shutter would stop it.
@immutable
class ModeRun {
  const ModeRun({this.busy = false, this.have = 0, this.want = 0, this.done = 0, this.ends = true});
  final bool busy;
  final int have;
  final int want;

  /// 0 to 1, for what goes on by itself.
  final double done;

  /// A press brings it to an end. A row of pictures is over by itself in a moment, and cannot be stopped.
  final bool ends;

  /// It has begun and waits for the next press, or goes on by itself.
  bool get on => busy || have > 0;

  @override
  bool operator ==(Object other) =>
      other is ModeRun &&
      other.busy == busy &&
      other.have == have &&
      other.want == want &&
      other.done == done &&
      other.ends == ends;
  @override
  int get hashCode => Object.hash(busy, have, want, done, ends);
}

class ModeRuns extends Notifier<ModeRun> {
  @override
  ModeRun build() => const ModeRun();

  /// Ends what is on its way when that did not begin with the shutter of the mode, like a film that came out of a photo.
  Future<void> Function()? stop;

  void put(ModeRun now) => state = now;
  void end() {
    stop = null;
    state = const ModeRun();
  }
}

/// The hands of a mode. What it does may listen to the camera and to the choice of the mode, so neither of them may read it
/// by itself, or they would wait for each other.
final modeHandsProvider = Provider<Ref>((ref) => ref);

final runProvider = NotifierProvider<ModeRuns, ModeRun>(ModeRuns.new);

/// The mode that is on. The app always starts with a photo.
class ModeChoice extends Notifier<ShootMode> {
  /// The mode came with the camera, and goes with it.
  bool _ofCamera = false;

  @override
  ShootMode build() {
    ref.listen(chosenProvider, (a, b) {
      if (b != null && a?.id != b.id) _follow(b);
    });
    // The camera that was in use when the app was closed. `state` is not there yet, so this waits for a moment.
    Future.microtask(() {
      final c = ref.mounted ? ref.read(chosenProvider) : null;
      if (c != null) _follow(c);
    });
    return photoMode;
  }

  void _follow(Camera c) {
    final own = ref
        .read(modesHereProvider)
        .where((m) => m.words.contains(c.mode) || m.words.contains(c.frame))
        .firstOrNull;
    if (own != null) {
      if (own.id != state.id) _put(own);
      _ofCamera = true;
    } else if (_ofCamera) {
      _put(photoMode);
      _ofCamera = false;
    }
  }

  void _put(ShootMode m) {
    if (m.id == state.id) return;
    state.leave?.call(ref.read(modeHandsProvider));
    ref.read(runProvider.notifier).end();
    state = m;
    final lying = ref.read(shooterProvider).lying;
    ref.read(finderProvider.notifier).ask(shape: !m.whole ? null : (lying ? 4 / 3 : 3 / 4), film: m.films);
  }

  void use(ShootMode m) {
    _ofCamera = false;
    _put(m);
  }

  /// The one before or after. A mode with a page of its own is not entered by a swipe.
  ShootMode? step(int by) {
    final all = [
      for (final m in ref.read(modesHereProvider))
        if (m.page == null) m,
    ];
    final i = all.indexWhere((m) => m.id == state.id) + by;
    if (i < 0 || i >= all.length) return null;
    use(all[i]);
    return state;
  }

  /// The camera page goes to the back: what was begun is ended.
  void rest() {
    state.leave?.call(ref.read(modeHandsProvider));
    ref.read(runProvider.notifier).end();
  }
}

final modeProvider = NotifierProvider<ModeChoice, ShootMode>(ModeChoice.new);
