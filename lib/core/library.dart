import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/photo.dart' as rust;
import 'errors.dart';
import 'files/import.dart';
import 'files/places.dart';
import 'log.dart';
import 'rust.dart';
import 'settings.dart';
import 'shots.dart';

/// One photo that yfcm only looks at: in the photo library of a phone, or in a folder on a computer. It is not copied,
/// not changed and not deleted.
@immutable
class LibraryItem {
  const LibraryItem(this.id, this.taken, {this.film = false});

  /// The name that the system gives it, or its path.
  final String id;
  final DateTime taken;
  final bool film;
}

/// What yfcm may see.
enum LibraryAccess {
  /// Nobody was asked yet.
  ask,

  /// Only photos that the person chose in a window of the system.
  some,
  all,
  refused,
}

/// The photos of the device itself.
abstract class PhotoLibrary {
  Future<LibraryAccess> access({bool ask = false});

  /// All of them, the newest first.
  Future<List<LibraryItem>> list();

  /// Something was added or deleted.
  Stream<void> get changes;

  /// A small picture as a file of its own kind, `px` for its shorter side. Null when it cannot be had.
  Future<ui.Codec?> small(LibraryItem item, int px, ImageDecoderCallback decode);

  /// The photo itself in a file that yfcm may read, for an edit or another app. On a phone it is a copy in the cache.
  Future<File?> file(LibraryItem item);

  /// Lets the person choose more photos, where only some are seen.
  Future<void> more() async {}
}

/// The photo library of a phone.
class SystemLibrary extends PhotoLibrary {
  SystemLibrary(this.cache);
  final Directory cache;
  static const _door = MethodChannel('yfcm/library');
  static const _changes = EventChannel('yfcm/library/changes');

  @override
  Future<LibraryAccess> access({bool ask = false}) async {
    try {
      return LibraryAccess.values.asNameMap()[await _door.invokeMethod<String>('access', {'ask': ask})] ??
          LibraryAccess.refused;
    } on Object catch (e) {
      Log.say('library', e);
      return LibraryAccess.refused;
    }
  }

  @override
  late final Stream<void> changes = _changes.receiveBroadcastStream().handleError((Object _) {});

  @override
  Future<List<LibraryItem>> list() async {
    // Three rows of the same length are a hundred times quicker to hand over than a map for each photo.
    final said = await _door.invokeMapMethod<String, Object?>('list');
    final ids = [...?(said?['ids'] as List?)?.cast<String>()];
    final times = said?['times'] as Int64List? ?? Int64List(0), films = said?['films'] as Uint8List? ?? Uint8List(0);
    return [
      for (final (i, id) in ids.indexed)
        LibraryItem(id, DateTime.fromMillisecondsSinceEpoch(times[i]), film: films[i] == 1),
    ];
  }

  @override
  Future<ui.Codec?> small(LibraryItem item, int px, ImageDecoderCallback decode) async {
    final bytes = await _door.invokeMethod<Uint8List>('small', {'id': item.id, 'px': px, 'film': item.film});
    return bytes == null ? null : decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  Future<File?> file(LibraryItem item) async {
    final folder = Directory(p.join(cache.path, 'in'));
    await folder.create(recursive: true);
    final path = await _door.invokeMethod<String>('file', {'id': item.id, 'film': item.film, 'folder': folder.path});
    return path == null ? null : File(path);
  }

  @override
  Future<void> more() => _door.invokeMethod<void>('more');
}

const _films = {'.mov', '.mp4', '.mkv', '.webm', '.m4v'};

/// The time in the name of a photo, as many phones write it: `IMG_20260504_120301.jpg`.
DateTime? timeInName(String name) {
  final m = RegExp(
    r'(?<!\d)(20\d\d)[-_]?(0[1-9]|1[0-2])[-_]?([0-2]\d|3[01])(?:[-_ T]?([01]\d|2[0-3])[-_.]?([0-5]\d)[-_.]?([0-5]\d))?',
  ).firstMatch(name);
  if (m == null) return null;
  int n(int i) => int.parse(m[i] ?? '0');
  return DateTime(n(1), n(2), n(3), n(4), n(5), n(6));
}

/// The time that a camera wrote into the head of a photo, without opening it.
DateTime? timeInHead(Uint8List head) {
  final m = RegExp(r'((?:19|20)\d\d):(\d\d):(\d\d) (\d\d):(\d\d):(\d\d)').firstMatch(latin1.decode(head));
  return m == null ? null : DateTime.tryParse('${m[1]}-${m[2]}-${m[3]} ${m[4]}:${m[5]}:${m[6]}');
}

/// Looks through a folder. `deep` also opens each file for its time, which takes longer.
List<(String, int, bool)> _look(String folder, Set<String> endings, {required bool deep}) {
  final out = <(String, int, bool)>[];
  void walk(Directory d) {
    final List<FileSystemEntity> all;
    try {
      all = d.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in all) {
      if (p.basename(e.path).startsWith('.')) continue;
      if (e is Directory) {
        walk(e);
        continue;
      }
      final end = p.extension(e.path).toLowerCase();
      final film = _films.contains(end);
      if (e is! File || !(film || endings.contains(end))) continue;
      try {
        DateTime? at;
        if (deep && !film) {
          final f = e.openSync();
          try {
            at = timeInHead(f.readSync(1 << 16));
          } finally {
            f.closeSync();
          }
        }
        out.add((e.path, (at ?? timeInName(p.basename(e.path)) ?? e.lastModifiedSync()).millisecondsSinceEpoch, film));
      } on FileSystemException {
        continue;
      }
    }
  }

  walk(Directory(folder));
  return out..sort((a, b) => b.$2.compareTo(a.$2));
}

/// The same on another thread. It stands alone, because a closure would take everything around it along.
Future<List<(String, int, bool)>> _lookAway(String folder, Set<String> endings, {required bool deep}) =>
    Isolate.run(() => _look(folder, endings, deep: deep));

/// The folder with photos that a person chose on a computer, and on a Mac what lets yfcm in after the next start.
const libraryFolder = Setting('libraryFolder', '');
const libraryMark = Setting('libraryMark', '');

/// A folder of a computer, with all folders in it.
class FolderLibrary extends PhotoLibrary {
  FolderLibrary(this.folder, {this.mark = ''});
  final String folder;
  final String mark;
  final _told = StreamController<void>.broadcast();
  StreamSubscription<FileSystemEvent>? _watch;
  Timer? _soon;
  List<LibraryItem>? _exact;
  bool _entered = false;

  static const _desk = MethodChannel('yfcm/desk');

  void close() {
    _soon?.cancel();
    unawaited(_watch?.cancel());
    unawaited(_told.close());
  }

  @override
  Future<LibraryAccess> access({bool ask = false}) async {
    if (folder.isEmpty) return LibraryAccess.ask;
    if (Platform.isMacOS && mark.isNotEmpty && !_entered) {
      _entered = await _desk.invokeMethod<bool>('enter', mark).onError((_, _) => false) ?? false;
    }
    return Directory(folder).existsSync() ? LibraryAccess.all : LibraryAccess.refused;
  }

  @override
  Stream<void> get changes => _told.stream;

  @override
  Future<List<LibraryItem>> list() async {
    if (_exact case final known?) {
      _exact = null;
      return known;
    }
    final (at, endings) = (folder, {for (final e in photoEndings) '.$e'});
    List<LibraryItem> items(List<(String, int, bool)> l) => [
      for (final (path, ms, film) in l) LibraryItem(path, DateTime.fromMillisecondsSinceEpoch(ms), film: film),
    ];
    final quick = await _lookAway(at, endings, deep: false);
    // The page is there at once, and the right order a moment later.
    unawaited(
      _lookAway(at, endings, deep: true).then((l) {
        final exact = items(l);
        if (_told.isClosed || (exact.length == quick.length && _same(l, quick))) return;
        _exact = exact;
        _told.add(null);
      }, onError: (Object e) => Log.say('folder', e)),
    );
    _follow();
    return items(quick);
  }

  static bool _same(List<(String, int, bool)> a, List<(String, int, bool)> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _follow() {
    if (_watch != null || !FileSystemEntity.isWatchSupported) return;
    try {
      _watch = Directory(folder).watch(recursive: !Platform.isLinux).listen((_) {
        _soon?.cancel();
        _soon = Timer(const Duration(seconds: 1), () => _told.add(null));
      }, onError: (Object e) => Log.say('folder', e));
    } on Object catch (e) {
      Log.say('folder', e);
    }
  }

  static const _easy = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'};
  static const _plain = '{"version":2,"camera":"","p":{},"seed":1}';

  @override
  Future<ui.Codec?> small(LibraryItem item, int px, ImageDecoderCallback decode) async {
    if (item.film) return null;
    if (_easy.contains(p.extension(item.id).toLowerCase())) {
      return decode(
        await ui.ImmutableBuffer.fromFilePath(item.id),
        // The shorter side fills the square.
        getTargetSize: (w, h) =>
            w < h ? ui.TargetImageSize(width: w < px ? w : px) : ui.TargetImageSize(height: h < px ? h : px),
      );
    }
    await Rust.ready();
    final s = await rust.developSmall(
      d: rust.Develop(from: item.id, recipe: _plain, shape: 0, mirror: false, zoom: 1, longest: px * 3 ~/ 2),
    );
    final buffer = await ui.ImmutableBuffer.fromUint8List(s.rgba);
    return ui.ImageDescriptor.raw(
      buffer,
      width: s.wide,
      height: s.high,
      pixelFormat: ui.PixelFormat.rgba8888,
    ).instantiateCodec();
  }

  @override
  Future<File?> file(LibraryItem item) async => File(item.id);
}

/// Phones have their library, computers a folder. A test puts another one in.
final photoLibraryProvider = Provider<PhotoLibrary>((ref) {
  if (Platform.isIOS || Platform.isAndroid) return SystemLibrary(ref.watch(placesProvider).cache);
  final (folder, mark) = ref.watch(settingsProvider.select((s) => (s.pick(libraryFolder), s.pick(libraryMark))));
  final l = FolderLibrary(folder, mark: mark);
  ref.onDispose(l.close);
  return l;
});

@immutable
class LibraryState {
  const LibraryState({this.access = LibraryAccess.ask, this.items = const [], this.ready = false});
  final LibraryAccess access;
  final List<LibraryItem> items;

  /// It was looked at once.
  final bool ready;
}

/// The photos of the device, read when the page is opened and again when they change.
class LibraryKeeper extends Notifier<LibraryState> {
  StreamSubscription<void>? _sub;

  @override
  LibraryState build() {
    final l = ref.watch(photoLibraryProvider);
    ref.onDispose(() => unawaited(_sub?.cancel()));
    _sub = null;
    unawaited(Future(() => _read(l)));
    return const LibraryState();
  }

  Future<void> _read(PhotoLibrary l, {bool ask = false}) async {
    if (!ref.mounted) return;
    final may = await l.access(ask: ask);
    if (!ref.mounted) return;
    if (may == LibraryAccess.ask || may == LibraryAccess.refused) {
      state = LibraryState(access: may, ready: true);
      return;
    }
    _sub ??= l.changes.listen((_) => unawaited(_read(l)));
    try {
      final items = await l.list();
      if (ref.mounted) state = LibraryState(access: may, items: items, ready: true);
    } on Object catch (e) {
      Log.say('library', e);
      if (ref.mounted) state = LibraryState(access: may, items: state.items, ready: true);
    }
  }

  /// The system asks the person now.
  Future<void> ask() => _read(ref.read(photoLibraryProvider), ask: true);

  /// The person was in the settings of the system.
  Future<void> again() => _read(ref.read(photoLibraryProvider));

  Future<void> more() async {
    final l = ref.read(photoLibraryProvider);
    await l.more();
    await _read(l);
  }

  /// The shot that was made of a photo, or a new one. Only now it is copied, and developed like every other one.
  Future<Shot> bring(LibraryItem item) async {
    final had = ref
        .read(rollProvider)
        .where((s) => s.rest['library'] == item.id && File(s.originalPath).existsSync())
        .firstOrNull;
    if (had != null) return had;
    final File? f;
    try {
      f = await ref.read(photoLibraryProvider).file(item);
    } on Object catch (e) {
      throw YfTrouble(Trouble.openFailed, e);
    }
    if (f == null) throw YfTrouble(Trouble.openFailed, 'not in the library');
    final (shots, _) = await ref.read(importerProvider).add([f]);
    if (shots.isEmpty) throw YfTrouble(Trouble.openFailed);
    return await ref
            .read(shotsProvider.notifier)
            .change(shots.single.id, (s) => s.copyWith(rest: {...s.rest, 'library': item.id})) ??
        shots.single;
  }
}

final libraryProvider = NotifierProvider<LibraryKeeper, LibraryState>(LibraryKeeper.new);

/// A small picture out of the library, kept by Flutter like every other picture.
@immutable
class LibraryPicture extends ImageProvider<LibraryPicture> {
  const LibraryPicture(this.library, this.item, this.px);
  final PhotoLibrary library;
  final LibraryItem item;
  final int px;

  @override
  Future<LibraryPicture> obtainKey(ImageConfiguration _) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(LibraryPicture key, ImageDecoderCallback decode) => MultiFrameImageStreamCompleter(
    codec: () async {
      final c = await library.small(item, px, decode);
      if (c == null) throw StateError('no picture');
      return c;
    }(),
    scale: 1,
    debugLabel: 'library',
  );

  @override
  bool operator ==(Object other) =>
      other is LibraryPicture && other.item.id == item.id && other.item.taken == item.taken && other.px == px;
  @override
  int get hashCode => Object.hash(item.id, px);
}
