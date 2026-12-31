import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bridge/api/scope.dart' as rust;
import '../capture/pro.dart';
import '../shooter.dart';
import '../settings.dart';
import 'by_hand.dart';

/// Counts of the light of a live picture by its number. Tests put their own here.
final scopeReaderProvider = Provider<rust.ScopeNow? Function(int live)>(
  (ref) =>
      (id) => rust.liveScope(id: id),
);

/// What the engine counts, fifteen times a second while somebody looks at it.
final scopeProvider = NotifierProvider.autoDispose<ScopeFeed, rust.ScopeNow?>(ScopeFeed.new);

class ScopeFeed extends Notifier<rust.ScopeNow?> {
  @override
  rust.ScopeNow? build() {
    final t = Timer.periodic(const Duration(milliseconds: 66), (_) {
      final live = ref.read(shooterProvider).live;
      final now = live == null ? null : ref.read(scopeReaderProvider)(live.id);
      if (now != null) state = now;
    });
    ref.onDispose(t.cancel);
    return null;
  }
}

/// Which chart lies on the picture: `off`, `bright`, `colours` or `wave`.
const chartSetting = Setting('chart', 'off');

/// Stripes on what is too bright, on what is too dark, and the picture in steps of light.
const blownSetting = Setting('blown', false);
const drownedSetting = Setting('drowned', false);
const bandsSetting = Setting('bands', false);

/// The colour of sharp edges: 0 none, 1 red, 2 yellow, 3 green, 4 blue, 5 white. It is on while the focus is set by hand,
/// and with [edgesAlways] all the time.
const edgesSetting = Setting<num>('edges', 1);
const edgesAlways = Setting('edgesAlways', false);
const loupeSetting = Setting('loupe', true);

/// Keeps white from being lost: it takes light away while too much of the picture is white, and gives it back slowly.
/// The camera page keeps it awake.
class Guard extends Notifier<void> {
  Timer? _look;

  /// A lamp may be white. More than this part of the picture may not.
  static const most = 0.006;

  @override
  void build() {
    ref
      ..onDispose(() => _look?.cancel())
      ..listen(askProvider.select((a) => a.meter == Meter.highlights), (_, on) {
        _look?.cancel();
        if (on) _look = Timer.periodic(const Duration(milliseconds: 260), (_) => look());
        // Not while this is still being made.
        if (!on) Future.microtask(() => ref.mounted ? ref.read(shooterProvider.notifier).guard(0) : null);
      }, fireImmediately: true);
  }

  void look() {
    final s = ref.read(shooterProvider);
    final live = s.live;
    if (live == null || !s.capture.runs) return;
    final now = ref.read(scopeReaderProvider)(live.id);
    if (now == null) return;
    // Large steps far away and small ones near, so that it does not swing.
    final by = now.blown > most * 6
        ? -0.5
        : now.blown > most
        ? -0.17
        : now.blown < most * 0.3
        ? 0.1
        : 0.0;
    ref.read(shooterProvider.notifier).guard(s.guarded + by);
  }
}

final guardProvider = NotifierProvider<Guard, void>(Guard.new);
