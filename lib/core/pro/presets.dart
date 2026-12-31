import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/capture.dart';
import '../modes.dart';
import '../settings.dart';
import '../shooter.dart';
import 'by_hand.dart';

/// All sets of controls, each with a name.
const setsSetting = Setting<List<Object?>>('controlSets', []);

/// A whole set of controls under a name, for example "concert": what the tools of the camera page say, what is held by
/// hand, the zoom and the way to shoot.
@immutable
class ControlSet {
  const ControlSet({
    required this.name,
    required this.settings,
    this.hand = const {},
    this.mode = 'photo',
    this.zoom = 1,
    this.ev = 0,
  });

  factory ControlSet.read(Map<String, Object?> j) => ControlSet(
    name: (j['name'] as String?) ?? '',
    settings: (j['settings'] as Map<String, Object?>?) ?? const {},
    hand: (j['hand'] as Map<String, Object?>?) ?? const {},
    mode: (j['mode'] as String?) ?? 'photo',
    zoom: ((j['zoom'] as num?) ?? 1).toDouble(),
    ev: ((j['ev'] as num?) ?? 0).toDouble(),
  );

  final String name;

  /// Only what differs from the usual, and `null` for what is usual, so that a set also turns things off.
  final Map<String, Object?> settings;
  final Map<String, Object?> hand;
  final String mode;
  final double zoom;
  final double ev;

  Map<String, Object?> write() => {
    'name': name,
    'settings': settings,
    'hand': hand,
    'mode': mode,
    'zoom': zoom,
    'ev': ev,
  };

  static double? _number(Object? v) => (v as num?)?.toDouble();

  ProAsk get ask => ProAsk(
    iso: _number(hand['iso']),
    shutter: _number(hand['shutter']),
    focus: _number(hand['focus']),
    aperture: _number(hand['aperture']),
    kelvin: _number(hand['kelvin']),
    tint: _number(hand['tint']) ?? 0,
  );
}

class ControlSets extends Notifier<List<ControlSet>> {
  @override
  List<ControlSet> build() => [
    for (final j in ref.watch(settingsProvider.select((s) => s.pick(setsSetting))))
      if (j is Map<String, Object?>) ControlSet.read(j),
  ];

  void _keep(List<ControlSet> all) =>
      ref.read(settingsProvider.notifier).set(setsSetting, [for (final s in all) s.write()]);

  /// Saves what the camera page says now. `names` are the settings that belong to it. The same name is replaced.
  void save(String name, Set<String> names) {
    final settings = ref.read(settingsProvider), now = ref.read(shooterProvider);
    final hand = ref.read(byHandProvider);
    final set = ControlSet(
      name: name,
      settings: {for (final n in names) n: settings[n]},
      hand: {
        for (final e in hand.write().entries)
          if (const {'iso', 'shutter', 'focus', 'aperture', 'kelvin', 'tint'}.contains(e.key) && e.value != null)
            e.key: e.value,
      },
      mode: ref.read(modeProvider).id,
      zoom: now.zoom,
      ev: now.ev,
    );
    _keep([
      for (final s in state)
        if (s.name != name) s,
      set,
    ]);
  }

  void use(ControlSet set) {
    ref.read(settingsProvider.notifier).putAll({for (final e in set.settings.entries) e.key: e.value});
    ref.read(byHandProvider.notifier).change((_) => set.ask);
    final mode = ref.read(modesHereProvider).where((m) => m.id == set.mode && m.page == null).firstOrNull;
    if (mode != null) ref.read(modeProvider.notifier).use(mode);
    ref.read(shooterProvider.notifier)
      ..zoom(set.zoom)
      ..light(set.ev);
  }

  void rename(ControlSet set, String name) => _keep([
    for (final s in state)
      if (s.name == set.name) ControlSet.read({...s.write(), 'name': name}) else if (s.name != name) s,
  ]);

  void remove(ControlSet set) => _keep([
    for (final s in state)
      if (s.name != set.name) s,
  ]);
}

final controlSetsProvider = NotifierProvider<ControlSets, List<ControlSet>>(ControlSets.new);
