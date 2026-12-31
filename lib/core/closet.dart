import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cameras.dart';
import 'settings.dart';

// What the person did with the cameras: hearts, groups, versions, and what was put away. The shelf changes it, the
// camera button and everything that shows cameras reads it.

/// The hearts, in the order the person gave them.
const favourites = Setting<List<Object?>>('favourites', ['marigold', 'ruby', 'plate', 'neon', 'ink']);

/// What the person changed on each camera: its id, and names with numbers.
const tweaks = Setting<Map<String, Object?>>('tweaks', {});

/// Another camera on the same shot: its id in `camera`, and how much of it in `mix`.
const secondSetting = Setting<Map<String, Object?>>('second', {});

/// Own groups: each has a `name` and its `ids` in order.
const groupsSetting = Setting<List<Object?>>('groups', []);

/// Cameras that the person does not want to see.
const hiddenSetting = Setting<List<Object?>>('hidden', []);

/// Versions of cameras: each has an `id`, the camera it is `of`, a `name`, and its own numbers in `tweak`.
const versionsSetting = Setting<List<Object?>>('versions', []);

/// The three cameras that stand in no list, as far as they were found.
const foundSetting = Setting<List<Object?>>('found', []);

/// Cameras that the person made, stole or received. The folder that makes them puts them in.
final ownCamerasProvider = Provider<List<Camera>>((ref) => const []);

/// Three more cameras. Nothing in the app speaks of them before they are found.
final secretCamerasProvider = FutureProvider<List<Camera>>(
  (ref) async => readCameras(await rootBundle.loadString('assets/hidden.jsonl')),
);

@immutable
class Version {
  const Version({required this.id, required this.of, required this.name, this.tweak = const {}});
  factory Version.read(Map<String, Object?> j) => Version(
    id: j['id']! as String,
    of: j['of']! as String,
    name: j['name']! as String,
    tweak: (j['tweak'] as Map<String, Object?>?) ?? const {},
  );
  final String id;
  final String of;
  final String name;
  final Map<String, Object?> tweak;
  Map<String, Object?> write() => {'id': id, 'of': of, 'name': name, 'tweak': tweak};

  static List<Version> all(Map<String, Object?> settings) => [
    for (final v in settings.pick(versionsSetting))
      if (v is Map<String, Object?> && v['id'] is String && v['of'] is String && v['name'] is String) Version.read(v),
  ];
}

/// An own group of cameras.
@immutable
class CameraGroup {
  const CameraGroup(this.name, this.ids);
  final String name;
  final List<String> ids;
  Map<String, Object?> write() => {'name': name, 'ids': ids};

  static List<CameraGroup> all(Map<String, Object?> settings) => [
    for (final g in settings.pick(groupsSetting))
      if (g case {'name': final String name, 'ids': final List<Object?> ids})
        CameraGroup(name, [
          for (final i in ids)
            if (i is String) i,
        ]),
  ];
}

/// Every camera there is on this device: the 88, their versions right behind them, own ones, and what was found.
final everyCameraProvider = Provider<List<Camera>>((ref) {
  final base = ref.watch(camerasProvider).value ?? const <Camera>[];
  if (base.isEmpty) return const [];
  final own = ref.watch(ownCamerasProvider);
  ref.watch(settingsProvider.select((s) => s[versionsSetting.name]));
  ref.watch(settingsProvider.select((s) => s[foundSetting.name]));
  final settings = ref.read(settingsProvider);
  final found = settings.pick(foundSetting);
  final secret = found.isEmpty ? const <Camera>[] : ref.watch(secretCamerasProvider).value ?? const <Camera>[];
  final versions = Version.all(settings);
  return [
    for (final c in [
      ...base,
      ...own,
      for (final s in secret)
        if (found.contains(s.id)) s,
    ]) ...[
      c,
      for (final v in versions)
        if (v.of == c.id) c.version(id: v.id, name: v.name),
    ],
  ];
});

/// The same by their ids.
final cameraByIdProvider = Provider<Map<String, Camera>>(
  (ref) => {for (final c in ref.watch(everyCameraProvider)) c.id: c},
);

/// What a camera of an old shot is called, also when its version is gone.
final cameraNameProvider = Provider.family<String, String>((ref, id) {
  final all = ref.watch(cameraByIdProvider);
  return (all[id] ?? all[id.split('~').first])?.name ?? id;
});

/// The cameras that are not put away. What is in use or has a heart is never hidden.
final shownCamerasProvider = Provider<List<Camera>>((ref) {
  final all = ref.watch(everyCameraProvider);
  ref
    ..watch(settingsProvider.select((s) => s[hiddenSetting.name]))
    ..watch(settingsProvider.select((s) => s[favourites.name]));
  final settings = ref.read(settingsProvider);
  final hidden = settings.pick(hiddenSetting).toSet()..removeAll(settings.pick(favourites));
  return hidden.isEmpty
      ? all
      : [
          for (final c in all)
            if (!hidden.contains(c.id)) c,
        ];
});

/// Changes what the person keeps.
class Closet {
  Closet(this._settings);
  final Settings _settings;

  void heart(String id, {bool? on}) {
    final all = _settings.get(favourites);
    final now = on ?? !all.contains(id);
    _settings.set(favourites, [
      for (final h in all)
        if (h != id) h,
      if (now) id,
    ]);
    if (now) show(id);
  }

  /// Moves a heart from one place to another one.
  void order(List<String> ids) => _settings.set(favourites, ids);

  void hide(String id) {
    heart(id, on: false);
    _settings.set(hiddenSetting, {..._settings.get(hiddenSetting), id}.toList());
  }

  void show(String id) => _settings.set(hiddenSetting, [
    for (final h in _settings.get(hiddenSetting))
      if (h != id) h,
  ]);

  void showAll() => _settings.set(hiddenSetting, const []);

  void groups(List<CameraGroup> all) => _settings.set(groupsSetting, [for (final g in all) g.write()]);

  /// Puts a camera into a group, or takes it out. A group that is not there is made.
  void inGroup(String name, String id, {required bool on}) {
    final all = CameraGroup.all(_settings.all);
    final has = all.any((g) => g.name == name);
    groups([
      for (final g in all)
        g.name != name
            ? g
            : CameraGroup(name, [
                for (final i in g.ids)
                  if (i != id) i,
                if (on) id,
              ]),
      if (!has) CameraGroup(name, [if (on) id]),
    ]);
  }

  /// With the name of another group, both become one.
  void renameGroup(String from, String to) {
    if (from == to) return;
    final all = CameraGroup.all(_settings.all);
    final moved = all.where((g) => g.name == from).expand((g) => g.ids).toList();
    final there = all.any((g) => g.name == to);
    groups([
      for (final g in all)
        if (g.name == to)
          CameraGroup(to, {...g.ids, ...moved}.toList())
        else if (g.name != from)
          g
        else if (!there)
          CameraGroup(to, g.ids),
    ]);
  }

  void removeGroup(String name) => groups([
    for (final g in CameraGroup.all(_settings.all))
      if (g.name != name) g,
  ]);

  /// Keeps the numbers of a camera under a name. The version can be used like a camera of its own.
  Version keep(Camera c, String name, Map<String, Object?> tweak) {
    final of = c.of ?? c.id;
    final all = Version.all(_settings.all);
    // Never the id of an older one: photos that were taken with that still name it.
    var n = DateTime.now().millisecondsSinceEpoch;
    while (all.any((v) => v.id == '$of~${n.toRadixString(36)}')) {
      n++;
    }
    final v = Version(id: '$of~${n.toRadixString(36)}', of: of, name: name, tweak: tweak);
    _settings.set(versionsSetting, [for (final o in all) o.write(), v.write()]);
    return v;
  }

  void renameVersion(String id, String name) => _settings.set(versionsSetting, [
    for (final v in Version.all(_settings.all))
      (v.id == id ? Version(id: id, of: v.of, name: name, tweak: v.tweak) : v).write(),
  ]);

  void removeVersion(String id) {
    _settings
      ..set(versionsSetting, [
        for (final v in Version.all(_settings.all))
          if (v.id != id) v.write(),
      ])
      ..set(favourites, [
        for (final h in _settings.get(favourites))
          if (h != id) h,
      ])
      ..set(tweaks, {
        for (final e in _settings.get(tweaks).entries)
          if (e.key != id) e.key: e.value,
      });
    show(id);
    if (_settings.get(secondSetting)['camera'] == id) _settings.set(secondSetting, const {});
    groups([
      for (final g in CameraGroup.all(_settings.all)) CameraGroup(g.name, [...g.ids.where((i) => i != id)]),
    ]);
  }

  /// True when it was not known before.
  bool find(String id) {
    final all = _settings.get(foundSetting);
    if (all.contains(id)) return false;
    _settings.set(foundSetting, [...all, id]);
    return true;
  }
}

final closetProvider = Provider<Closet>((ref) => Closet(ref.watch(settingsProvider.notifier)));

/// One camera of the 88 for each day, the same all day. When it was put away, the next one stands in for it. It is only
/// shown on the shelf.
Camera? cameraOfDay(List<Camera> all, DateTime now, {List<Object?> away = const []}) {
  final own = [
    for (final c in all)
      if (c.of == null && c.group != 'found' && c.group != 'own') c,
  ];
  if (own.isEmpty) return null;
  // Each round of so many days shows all of them once, in an order of its own.
  final day = DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  final order = [...own]..shuffle(Random(day ~/ own.length));
  final at = day % own.length;
  return [...order.skip(at), ...order.take(at)].where((c) => !away.contains(c.id)).firstOrNull;
}
