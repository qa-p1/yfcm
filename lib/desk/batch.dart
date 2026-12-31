import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/bridge/api/desk.dart' as rust;
import '../core/bridge/api/photo.dart' as rust;
import '../core/cameras.dart';
import '../core/errors.dart';
import '../core/files/bring.dart';
import '../core/files/places.dart';
import '../core/log.dart';
import '../core/look/extras.dart';
import '../core/looks.dart';
import '../core/recipe.dart';
import '../core/rust.dart';
import '../core/settings.dart';
import 'door.dart';

/// How many photos are finished: with which camera, how large, and where to.
@immutable
class BatchLook {
  const BatchLook({
    required this.camera,
    this.strength = 1,
    this.date = true,
    this.paper = true,
    this.longest = 0,
    this.quality = 95,
    this.name = usualName,
    this.folder,
    this.roll = false,
  });

  factory BatchLook.read(Map<String, Object?> j, {required String camera}) => BatchLook(
    camera: (j['camera'] as String?) ?? camera,
    strength: ((j['strength'] as num?) ?? 1).toDouble().clamp(0, 1),
    date: (j['date'] as bool?) ?? true,
    paper: (j['paper'] as bool?) ?? true,
    longest: ((j['longest'] as num?) ?? 0).toInt(),
    quality: ((j['quality'] as num?) ?? 95).toInt().clamp(1, 100),
    name: (j['name'] as String?) ?? usualName,
    folder: j['folder'] as String?,
    roll: (j['roll'] as bool?) ?? false,
  );

  static const usualName = '{name}-{camera}';

  final String camera;
  final double strength;

  /// The date, paper and glass that belong to the camera, or that were chosen on the camera page.
  final bool date;
  final bool paper;

  /// Longest side in pixels. 0 keeps the size.
  final int longest;
  final int quality;
  final String name;

  /// Where the finished ones go. Null is the folder for pictures of yfcm.
  final String? folder;

  /// Into the roll in place of a folder, with the original.
  final bool roll;

  BatchLook copyWith({
    String? camera,
    double? strength,
    bool? date,
    bool? paper,
    int? longest,
    int? quality,
    String? name,
    String? Function()? folder,
    bool? roll,
  }) => BatchLook(
    camera: camera ?? this.camera,
    strength: strength ?? this.strength,
    date: date ?? this.date,
    paper: paper ?? this.paper,
    longest: longest ?? this.longest,
    quality: quality ?? this.quality,
    name: name ?? this.name,
    folder: folder == null ? this.folder : folder(),
    roll: roll ?? this.roll,
  );

  Map<String, Object?> write() => {
    'strength': strength,
    'date': date,
    'paper': paper,
    'longest': longest,
    'quality': quality,
    'name': name,
    'folder': ?folder,
    'roll': roll,
  };

  @override
  bool operator ==(Object other) => other is BatchLook && other.camera == camera && mapEquals(other.write(), write());
  @override
  int get hashCode => Object.hash(camera, strength, date, paper, longest, quality, name, folder, roll);

  /// The settings of the camera page as this look wants them.
  Map<String, Object?> settings(Map<String, Object?> from) {
    var extras = Extras.of(from);
    if (!date) extras = extras.put(Extra.stamp, Extra.without);
    if (!paper) extras = extras.put(Extra.frame, Extra.without).put(Extra.glass, Extra.without);
    final own = (from.pick(tweaks)[camera] as Map<String, Object?>?) ?? const {};
    final much = ((own['strength'] as num?) ?? 1) * strength;
    return {
      ...from,
      extrasSetting.name: extras.own,
      tweaks.name: {
        ...from.pick(tweaks),
        camera: {...own, if (much != 1) 'strength': much},
      },
    };
  }

  /// How one photo is developed. The preview and the file come out of the same.
  (Recipe, double) recipe(Camera c, Map<String, Object?> from, String path, rust.PhotoHead head) {
    final set = settings(from);
    final own = head.wide / head.high;
    final r = recipeFor(
      c,
      set,
      seed: rust.seedOf(photo: path),
      now: DateTime.tryParse(head.taken),
    );
    return (r, shapeFor(c, set, own: own) ?? own);
  }
}

enum BatchStep { waiting, working, done, failed }

@immutable
class BatchItem {
  const BatchItem(this.path, {this.step = BatchStep.waiting, this.look, this.out, this.wrong});
  final String path;
  final BatchStep step;

  /// Set for photos that a watched folder brought: they keep their own look, and nobody has to start them.
  final BatchLook? look;

  /// The finished file.
  final String? out;

  /// What went wrong, as a sentence.
  final String? wrong;

  BatchItem to(BatchStep step, {String? out, String? wrong}) =>
      BatchItem(path, step: step, look: look, out: out, wrong: wrong);
}

/// Makes one photo and says where it is.
typedef BatchMaker = Future<String> Function(String path, BatchLook look, int number);

/// What is said about a photo that could not be made.
String batchWords(Object e) {
  if (e is YfTrouble) return e.trouble.what;
  final s = '$e';
  if (s.contains('not known here')) return 'It is damaged, or of a kind that yfcm does not know.';
  if (s.contains('saved')) return 'It could not be saved there.';
  if (s.contains('No such file') || s.contains('os error 2)')) return 'It is not there any more.';
  if (s.contains('cannot be read')) return 'This file is damaged or closed for yfcm.';
  return 'It could not be developed.';
}

bool _noRoom(Object e) =>
    e is YfTrouble ? e.trouble == Trouble.diskFull : RegExp(r'os error (28|39|112)\)').hasMatch('$e');

/// Where finished photos go while nobody chose a folder. Null is beside each photo.
String? usualFolder(Places places) => (places.pictures ?? places.many)?.path;

final batchMakerProvider = Provider<BatchMaker>(
  (ref) => (path, look, number) async {
    await Rust.ready();
    final all = await ref.read(camerasProvider.future);
    final c = all.firstWhere((c) => c.id == look.camera, orElse: () => all.first);
    final from = ref.read(settingsProvider);
    if (look.roll) {
      final shot = await ref.read(bringProvider).photo(path, as: c, settings: look.settings(from));
      return shot.folder;
    }
    final head = await rust.photoHead(path: path);
    final (recipe, shape) = look.recipe(c, from, path, head);
    final folder = Directory(look.folder ?? usualFolder(ref.read(placesProvider)) ?? p.dirname(path));
    await ref.read(batchProvider.notifier).enter(folder.path);
    await folder.create(recursive: true);
    final name = rust.finishedName(pattern: look.name, photo: path, camera: c.id, number: number, taken: head.taken);
    var to = p.join(folder.path, '$name.jpg');
    // Neither an original nor an earlier photo is ever written over.
    for (var n = 2; File(to).existsSync(); n++) {
      to = p.join(folder.path, '$name-$n.jpg');
    }
    await rust.develop(
      d: rust.Develop(from: path, recipe: recipe.write(), shape: shape, mirror: false, zoom: 1, longest: look.longest),
      to: to,
      quality: look.quality,
    );
    return to;
  },
);

@immutable
class BatchState {
  const BatchState({this.items = const [], this.running = false, this.trouble, this.pace});
  final List<BatchItem> items;
  final bool running;

  /// Why it stopped by itself.
  final Trouble? trouble;

  /// How long one photo takes, slowly following.
  final Duration? pace;

  int count(BatchStep s) => items.where((i) => i.step == s).length;

  /// Those that a person has to start.
  int get asking => items.where((i) => i.step == BatchStep.waiting && i.look == null).length;

  /// Something is being made, by the button or by a watched folder.
  bool get busy => running || count(BatchStep.working) > 0;
  int get over => items.length - count(BatchStep.waiting) - count(BatchStep.working);
  bool get finished => items.isNotEmpty && over == items.length;

  /// `about 3 min left`
  String? get left {
    if (pace == null || finished) return null;
    final s = pace!.inMilliseconds * (items.length - over) / 1000;
    if (s < 50) return 'under a minute left';
    return s < 5400 ? 'about ${(s / 60).round().clamp(1, 90)} min left' : 'about ${(s / 3600).round()} h left';
  }

  BatchState copyWith({List<BatchItem>? items, bool? running, Trouble? Function()? trouble, Duration? pace}) =>
      BatchState(
        items: items ?? this.items,
        running: running ?? this.running,
        trouble: trouble == null ? this.trouble : trouble(),
        pace: pace ?? this.pace,
      );
}

const _look = Setting<Map<String, Object?>>('batch', {});

/// The folder that was chosen, and what lets yfcm into it after the next start of a Mac.
const _mark = Setting<Map<String, Object?>>('batchFolder', {});

/// Many photos with one look, one after the other. It goes on while other pages are open.
class Batch extends Notifier<BatchState> {
  bool _busy = false;
  int _number = 0;

  @override
  BatchState build() => const BatchState();

  /// The look for photos without one of their own. The camera is the one in use until another was chosen here.
  BatchLook get look {
    final j = ref.read(settingsProvider).pick(_look);
    return BatchLook.read(j, camera: _camera ?? ref.read(chosenProvider)?.id ?? 'marigold');
  }

  String? _camera;

  /// The person chose where finished photos go.
  Future<void> into(String folder) async {
    use(look.copyWith(folder: () => folder));
    _entered = folder;
    final mark = await ref.read(deskDoorProvider).remember(folder);
    if (mark != null) ref.read(settingsProvider.notifier).set(_mark, {'folder': folder, 'mark': mark});
  }

  String? _entered;

  /// Asks the Mac once in each start to let yfcm into that folder. Elsewhere nobody has to be asked.
  Future<void> enter(String folder) async {
    if (_entered == folder) return;
    _entered = folder;
    final j = ref.read(settingsProvider).pick(_mark);
    if (j['folder'] == folder && j['mark'] is String) await ref.read(deskDoorProvider).enter(j['mark']! as String);
  }

  void use(BatchLook look) {
    if (look.camera != this.look.camera) _camera = look.camera;
    ref.read(settingsProvider.notifier).set(_look, look.write());
    // For who watches the look while only the camera changed.
    state = state.copyWith();
  }

  /// Adds photos that are not there yet. After a finished round the next one starts anew.
  void add(Iterable<String> paths, {BatchLook? look}) {
    final keep = state.finished ? const <BatchItem>[] : state.items;
    if (keep.isEmpty) _number = 0;
    final there = {for (final i in keep) i.path};
    state = state.copyWith(
      items: [
        ...keep,
        for (final p in paths)
          if (there.add(p)) BatchItem(p, look: look),
      ],
      trouble: () => null,
    );
  }

  void remove(String path) => state = state.copyWith(
    items: [
      for (final i in state.items)
        if (i.path != path || i.step == BatchStep.working) i,
    ],
  );

  void clear() {
    state = BatchState(
      items: [
        for (final i in state.items)
          if (i.step == BatchStep.working || (i.step == BatchStep.waiting && i.look != null)) i,
      ],
    );
    startOwn();
  }

  /// Those that went wrong get another try.
  void again() {
    state = state.copyWith(
      items: [for (final i in state.items) i.step == BatchStep.failed ? i.to(BatchStep.waiting) : i],
    );
    start();
  }

  void start() {
    state = state.copyWith(running: true, trouble: () => null);
    unawaited(_work());
  }

  /// Makes only the photos with a look of their own. Those that a person still chooses a look for wait on.
  void startOwn() {
    state = state.copyWith(trouble: () => null);
    unawaited(_work());
  }

  /// The photo that is being made is finished first.
  void pause() => state = state.copyWith(running: false);

  void _put(String path, BatchItem Function(BatchItem) how) {
    if (!ref.mounted) return;
    state = state.copyWith(items: [for (final i in state.items) i.path == path ? how(i) : i]);
  }

  Future<void> _work() async {
    if (_busy) return;
    _busy = true;
    try {
      while (ref.mounted && state.trouble == null) {
        final next = state.items
            .where((i) => i.step == BatchStep.waiting && (state.running || i.look != null))
            .firstOrNull;
        if (next == null) {
          if (state.running) state = state.copyWith(running: false);
          break;
        }
        _put(next.path, (i) => i.to(BatchStep.working));
        final began = DateTime.now();
        try {
          final out = await ref.read(batchMakerProvider)(next.path, next.look ?? look, _number + 1);
          _number++;
          _put(next.path, (i) => i.to(BatchStep.done, out: out));
          final took = DateTime.now().difference(began);
          if (ref.mounted) state = state.copyWith(pace: state.pace == null ? took : (state.pace! * 7 + took * 3) ~/ 10);
        } on Object catch (e) {
          if (e is! YfTrouble) Log.say('batch', '${p.basename(next.path)}: $e');
          if (_noRoom(e)) {
            // All others would fail as well. They wait until there is room.
            _put(next.path, (i) => i.to(BatchStep.waiting));
            if (ref.mounted) state = state.copyWith(running: false, trouble: () => Trouble.diskFull);
          } else {
            _put(next.path, (i) => i.to(BatchStep.failed, wrong: batchWords(e)));
          }
        }
      }
    } finally {
      _busy = false;
    }
  }
}

final batchProvider = NotifierProvider<Batch, BatchState>(Batch.new);

/// The look of the batch, newly read when anything of it changes.
final batchLookProvider = Provider<BatchLook>((ref) {
  ref
    ..watch(settingsProvider.select((s) => s.pick(_look)))
    ..watch(chosenProvider)
    ..watch(batchProvider);
  return ref.read(batchProvider.notifier).look;
});
