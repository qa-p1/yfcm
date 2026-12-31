import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'looks.dart';
import 'settings.dart';
import 'shots.dart';

/// The album that new shots go into, or an empty word.
const albumSetting = Setting('album', '');

/// Albums that keep a camera of their own, because the person asked for it: their names with ids of cameras.
const albumLooks = Setting<Map<String, Object?>>('albumLooks', {});

/// An album or trip that is being filled now.
@immutable
class Album {
  const Album(this.name, {this.look});
  final String name;

  /// The camera it remembers. Null when it was not asked to.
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
    // A camera that is chosen while the album is open is the one it remembers.
    ref.listen(chosenProvider.select((c) => c?.id), (_, id) {
      final looks = _looks;
      if (id != null && looks.containsKey(name) && looks[name] != id) _set({...looks, name: id});
    });
    return Album(name, look: ref.watch(settingsProvider.select((s) => s.pick(albumLooks)[name] as String?)));
  }

  Map<String, Object?> get _looks => ref.read(settingsProvider).pick(albumLooks);
  void _set(Map<String, Object?> to) => ref.read(settingsProvider.notifier).set(albumLooks, to);

  /// New shots go into [name] from now on. Null is no album.
  void open(String? name) {
    final to = name?.trim() ?? '';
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

/// Every album that has a photo, the newest first.
final albumNamesProvider = Provider<List<String>>(
  (ref) => {for (final s in ref.watch(rollProvider)) ...s.albums}.toList(),
);
