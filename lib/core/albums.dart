import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'looks.dart';
import 'settings.dart';
import 'shots.dart';
import 'waiting.dart';

/// The album that new shots go into, or an empty word.
const albumSetting = Setting('album', '');

/// Albums that keep a camera of their own, because the person asked for it: their names with ids of cameras.
const albumLooks = Setting<Map<String, Object?>>('albumLooks', {});

/// An album or trip that is being filled now.
@immutable
class Album {
  const Album(this.name, {this.look});
  final String name;

  /// The camera that was in use when it was open last. Null when it was not asked to remember one.
  final String? look;

  @override
  bool operator ==(Object other) => other is Album && other.name == name && other.look == look;
  @override
  int get hashCode => Object.hash(name, look);
}

/// yfcm suggests nothing by itself. Only when an album was asked to keep its look, going back to it brings back the camera
/// that was used there last.
class AlbumState extends Notifier<Album?> {
  @override
  Album? build() {
    final name = ref.watch(settingsProvider.select((s) => s.pick(albumSetting)));
    if (name.isEmpty) return null;
    return Album(name, look: ref.watch(settingsProvider.select((s) => s.pick(albumLooks)[name] as String?)));
  }

  Map<String, Object?> get _looks => ref.read(settingsProvider).pick(albumLooks);
  void _set(Map<String, Object?> to) => ref.read(settingsProvider.notifier).set(albumLooks, to);

  /// New shots go into [name] from now on. Null is no album.
  void open(String? name) {
    final to = name?.trim() ?? '';
    // The camera in the hand is the one that the album left behind remembers.
    if (state case final old? when old.look != null && old.name != to) remember(true);
    ref.read(settingsProvider.notifier).set(albumSetting, to);
    if (_looks[to] case final String id) {
      ref.read(chosenProvider.notifier).useId(id);
    }
  }

  /// Whether the open album keeps its camera.
  void remember(bool on) {
    final a = state;
    final camera = ref.read(chosenProvider)?.id;
    if (a == null) return;
    _set({
      for (final e in _looks.entries)
        if (e.key != a.name) e.key: e.value,
      if (on) a.name: ?camera,
    });
  }
}

final albumProvider = NotifierProvider<AlbumState, Album?>(AlbumState.new);

/// What the person said about albums, by their names: `trip`, and `cover` with the id of a photo.
const albumsSetting = Setting<Map<String, Object?>>('albums', {});

/// An album, a trip or a developed roll of film, with its photos, the newest first.
@immutable
class PhotoAlbum {
  const PhotoAlbum(this.name, this.shots, {this.trip = false, this.cover, this.roll});
  final String name;
  final List<Shot> shots;
  final bool trip;

  /// The photo that stands for it: the one the person chose, or its newest one.
  final Shot? cover;

  /// Set when it is a roll of film.
  final FilmRoll? roll;
}

/// Every album of the person, the one with the newest photo first, and those without a photo at the end.
final albumsProvider = Provider<List<PhotoAlbum>>((ref) {
  final said = ref.watch(settingsProvider.select((s) => s.pick(albumsSetting)));
  final open = ref.watch(settingsProvider.select((s) => s.pick(albumSetting)));
  final all = <String, List<Shot>>{};
  for (final s in ref.watch(rollProvider)) {
    for (final a in s.albums) {
      (all[a] ??= []).add(s);
    }
  }
  for (final name in [if (open.isNotEmpty) open, ...said.keys]) {
    all[name] ??= [];
  }
  return [
    for (final MapEntry(key: name, value: shots) in all.entries)
      () {
        final j = said[name] is Map ? (said[name]! as Map).cast<String, Object?>() : const <String, Object?>{};
        final cover = shots.where((s) => s.id == j['cover']).firstOrNull ?? shots.firstOrNull;
        return PhotoAlbum(name, shots, trip: j['trip'] == true, cover: cover);
      }(),
  ];
});

/// Rolls of film that were developed. The first photo of a roll stands for it, as on a bag from the lab.
final filmRollsProvider = Provider<List<PhotoAlbum>>((ref) {
  final all = <FilmRoll, List<Shot>>{};
  for (final s in ref.watch(rollProvider)) {
    if (FilmRoll.read(s) case final r?) (all[r] ??= []).add(s);
  }
  return [
    for (final MapEntry(key: roll, value: shots) in all.entries)
      PhotoAlbum('Roll of ${roll.of}', shots, cover: shots.last, roll: roll),
  ];
});

/// What can be done with albums. Photos themselves are never deleted by any of it.
class Albums {
  Albums(this._ref);
  final Ref _ref;

  Map<String, Object?> get _said => _ref.read(settingsProvider).pick(albumsSetting);
  void _say(Map<String, Object?> to) => _ref.read(settingsProvider.notifier).set(albumsSetting, to);
  Map<String, Object?> _of(String name) =>
      _said[name] is Map ? (_said[name]! as Map).cast<String, Object?>() : const {};

  void make(String name, {bool trip = false}) => _say({
    ..._said,
    name: {..._of(name), 'trip': trip},
  });
  void cover(String name, Shot shot) => _say({
    ..._said,
    name: {..._of(name), 'cover': shot.id},
  });

  /// Gives it another name everywhere. Two albums with one name become one.
  Future<void> rename(String from, String to) async {
    final name = to.trim();
    if (name.isEmpty || name == from) return;
    final settings = _ref.read(settingsProvider.notifier);
    Map<String, Object?> moved(Map<String, Object?> m) => {
      for (final e in m.entries)
        if (e.key != from) e.key: e.value,
      if (m.containsKey(from) && !m.containsKey(name)) name: m[from],
    };
    _say(moved(_said));
    settings.set(albumLooks, moved(settings.get(albumLooks)));
    if (settings.get(albumSetting) == from) settings.set(albumSetting, name);
    await _each(from, (a) => {for (final x in a) x == from ? name : x}.toList());
  }

  /// The album goes, its photos stay in the roll.
  Future<void> dissolve(String name) async {
    final settings = _ref.read(settingsProvider.notifier);
    Map<String, Object?> without(Map<String, Object?> m) => {
      for (final e in m.entries)
        if (e.key != name) e.key: e.value,
    };
    _say(without(_said));
    settings.set(albumLooks, without(settings.get(albumLooks)));
    if (settings.get(albumSetting) == name) settings.set(albumSetting, '');
    await _each(name, (a) => [...a]..remove(name));
  }

  Future<void> _each(String name, List<String> Function(List<String>) how) async {
    final shots = _ref.read(shotsProvider.notifier);
    // Those in the bin and those that wait as well.
    for (final s in _ref.read(shotsProvider)) {
      if (s.albums.contains(name)) await shots.change(s.id, (x) => x.copyWith(albums: how(x.albums)));
    }
  }
}

final albumsDoer = Provider<Albums>(Albums.new);

/// Every album that has a photo, the newest first.
final albumNamesProvider = Provider<List<String>>(
  (ref) => {for (final s in ref.watch(rollProvider)) ...s.albums}.toList(),
);
