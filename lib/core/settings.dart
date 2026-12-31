import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'files/places.dart';
import 'files/whole.dart';
import 'log.dart';

/// One thing to remember. The kind of `usual` is the kind of the value: bool, num, String, List or Map.
class Setting<T extends Object> {
  const Setting(this.name, this.usual);
  final String name;
  final T usual;
}

/// Everything that yfcm remembers between two starts, in `settings.json`. A new version keeps what it does not know.
class Settings extends Notifier<Map<String, Object?>> {
  /// What was on the disk at the start. `main` puts it in, so that the first picture is right.
  Settings([this._first = const {}]);
  final Map<String, Object?> _first;
  Timer? _soon;
  Future<void> _last = Future.value();

  static Future<Map<String, Object?>> read(Places places) async {
    final file = places.file('settings.json');
    try {
      if (file.existsSync()) return jsonDecode(await file.readAsString()) as Map<String, Object?>;
    } on Object catch (e) {
      Log.say('settings', e);
    }
    return {};
  }

  @override
  Map<String, Object?> build() {
    ref.onDispose(() => _soon?.cancel());
    return _first;
  }

  T get<T extends Object>(Setting<T> s) => state.pick(s);

  /// All of it as it is now.
  Map<String, Object?> get all => state;

  void set<T extends Object>(Setting<T> s, T value) {
    state = {...state, s.name: value};
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 300), save);
  }

  /// Puts some back to how they came. All others stay, also those that this version does not know.
  void forget(Iterable<Setting<Object>> some) {
    final names = {for (final s in some) s.name};
    state = {
      for (final e in state.entries)
        if (!names.contains(e.key)) e.key: e.value,
    };
    unawaited(save());
  }

  /// Takes over many at once, from a backup.
  void putAll(Map<String, Object?> values) {
    state = {...state, ...values};
    unawaited(save());
  }

  /// Writes now. Called when the app goes to the back as well.
  Future<void> save() {
    _soon?.cancel();
    final bytes = utf8.encode(const JsonEncoder.withIndent(' ').convert(state));
    return _last = _last
        .then((_) => writeWhole(ref.read(placesProvider).file('settings.json'), bytes))
        .onError((e, _) => Log.say('settings', e));
  }
}

extension Pick on Map<String, Object?> {
  T pick<T extends Object>(Setting<T> s) {
    final v = this[s.name];
    if (v is T) return v;
    if (v is num && s.usual is double) return v.toDouble() as T;
    return s.usual;
  }
}

final settingsProvider = NotifierProvider<Settings, Map<String, Object?>>(Settings.new);

extension Watch on WidgetRef {
  /// The value of a setting, and a new build when it changes.
  T setting<T extends Object>(Setting<T> s) => watch(settingsProvider.select((m) => m.pick(s)));
  void remember<T extends Object>(Setting<T> s, T value) => read(settingsProvider.notifier).set(s, value);
}
