import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/bridge/api/own.dart' as rust;
import '../core/cameras.dart';
import '../core/files/places.dart';
import '../core/files/whole.dart';
import '../core/log.dart';
import '../core/looks.dart';
import '../core/rust.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/words.dart';

/// What widgets, tiles and menus of the system show of yfcm while it is closed: a folder `glance` with `glance.json` and the
/// pictures it names. The code of each system reads it and nothing else, so no widget ever opens the roll itself.
@immutable
class Glance {
  const Glance({this.cameras = const [], this.now, this.last, this.memories = const {}});

  /// The favourites for the long press on the icon, and for the widget with cameras.
  final List<Camera> cameras;

  /// The camera in use, for the small camera of the Lock Screen.
  final Camera? now;
  final Shot? last;

  /// A photo for each of the next days, by month and day, `12-31`.
  final Map<String, Shot> memories;

  static const _ahead = 14;

  static String dayName(DateTime d) => '${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  static Glance of(List<Camera> hearts, List<Shot> roll, DateTime now, {Camera? use}) {
    final photos = [
      for (final s in roll)
        if (s.seen > 0 && s.gone == null && !s.isFilm) s,
    ];
    final memories = <String, Shot>{};
    final loved = [
      for (final s in photos)
        if (s.heart && now.difference(s.taken).inDays > 30) s,
    ];
    for (var i = 0; i < _ahead; i++) {
      final day = DateTime(now.year, now.month, now.day + i);
      final then = [
        for (final s in photos)
          if (s.taken.month == day.month && s.taken.day == day.day && s.taken.year < day.year) s,
      ];
      // One with a heart says more than the others. Without a photo of that day, one that was loved long ago stands in.
      final it = then.where((s) => s.heart).firstOrNull ?? then.firstOrNull;
      if (it != null) {
        memories[dayName(day)] = it;
      } else if (loved.isNotEmpty) {
        memories[dayName(day)] = loved[(day.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay) % loved.length];
      }
    }
    return Glance(cameras: hearts.take(4).toList(), now: use, last: photos.firstOrNull, memories: memories);
  }

  /// Under a memory: how long ago it was, or its day.
  static String said(Shot s, DateTime day) {
    final years = day.year - s.taken.year;
    return s.taken.month == day.month && s.taken.day == day.day && years > 0
        ? several(years, 'One year ago', '{n} years ago')
        : daySaid(s.taken);
  }

  /// Nothing on the pictures has changed when these are the same.
  String get mark => jsonEncode([
    Words.now.language,
    [for (final c in cameras) (c.id, c.name, c.body.write()).toString()],
    now?.id,
    last == null ? null : '${last!.id} ${last!.seen}',
    [for (final e in memories.entries) '${e.key} ${e.value.id} ${e.value.seen}'],
  ]);
}

/// Writes the folder and tells the system, a moment after something changed.
class GlanceKeeper {
  GlanceKeeper(this._ref);
  final Ref _ref;
  static const door = MethodChannel('yfcm/around');

  Timer? _soon;
  String _mark = '';
  bool _busy = false;

  Directory get folder => Directory(p.join(_ref.read(placesProvider).data.path, 'glance'));

  void start() {
    _ref
      ..onDispose(() => _soon?.cancel())
      ..listen(heartsProvider, (_, _) => later())
      ..listen(chosenProvider, (_, _) => later())
      ..listen(rollProvider, (_, _) => later());
    later();
  }

  void later() {
    _soon?.cancel();
    // Never in the way of the start or of a row of photos.
    _soon = Timer(const Duration(seconds: 4), () => unawaited(now()));
  }

  /// The menu behind the icon of a computer: favourites, then pages.
  static List<List<String>> menu(Glance g) => [
    for (final c in g.cameras) [c.name, 'yfcm://camera/${Uri.encodeComponent(c.id)}'],
    ['Take a photo'.t, 'yfcm://shoot'],
    ['All photos'.t, 'yfcm://roll'],
    ['Photo booth'.t, 'yfcm://booth'],
    ['Steal a look'.t, 'yfcm://steal'],
  ];

  Future<void> now() async {
    if (_busy) return later();
    final g = Glance.of(
      _ref.read(heartsProvider),
      _ref.read(rollProvider),
      DateTime.now(),
      use: Platform.isIOS ? _ref.read(chosenProvider) : null,
    );
    final mark = '${Glance.dayName(DateTime.now())} ${g.mark}';
    if (mark == _mark) return;
    _busy = true;
    try {
      if (Platform.isWindows || Platform.isMacOS) {
        // Computers have no widgets of yfcm, only that menu.
        await door.invokeMethod<void>('menu', menu(g));
        _mark = mark;
        return;
      }
      await write(g, DateTime.now());
      _mark = mark;
      await door.invokeMethod<void>('glance', folder.path);
    } on MissingPluginException {
      // This system has nothing that shows it.
    } on Object catch (e) {
      Log.say('glance', e);
    } finally {
      _busy = false;
    }
  }

  /// The colours of a camera, small enough for the few kilobytes that iPhones carry to the camera of the Lock Screen.
  Future<Map<String, Object?>> _lookNow(Camera c) async {
    final f = File(p.join(_ref.read(placesProvider).cache.path, 'now.cube'));
    try {
      await Rust.ready();
      await f.parent.create(recursive: true);
      await rust.cubeOut(recipe: recipeFor(c, const {}, seed: 1).write(), title: 'now', size: 17, to: f.path);
      return {'id': c.id, 'name': c.name, 'cube': base64Encode(nineSteps(await f.readAsString()))};
    } on Object catch (e) {
      // The photo gets its look in the app anyway.
      Log.say('glance', e);
      return {'id': c.id, 'name': c.name};
    }
  }

  Future<void> write(Glance g, DateTime now) async {
    final draw = _ref.read(bodyPngProvider);
    final cameras = <Map<String, Object?>>[];
    for (final c in g.cameras) {
      final name = 'camera-${Uri.encodeComponent(c.id)}.png';
      final png = await draw?.call(c, 256);
      if (png != null) await writeWhole(File(p.join(folder.path, name)), png);
      cameras.add({'id': c.id, 'name': c.name, 'picture': png == null ? null : name});
    }
    // Copies, because a widget may be drawn while a photo is developed anew, and on iPhones it lives in another house.
    final names = <String>{for (final c in cameras) '${c['picture']}', 'glance.json'};
    Future<Map<String, Object?>> photo(Shot s, Map<String, Object?> more) async {
      final name = 'photo-${s.id}-${s.seen}.jpg', to = File(p.join(folder.path, name));
      if (names.add(name) && !to.existsSync()) await copyWhole(File(s.viewPath), to);
      return {'id': s.id, 'picture': name, 'taken': s.taken.toIso8601String(), ...more};
    }

    final memories = <String, Object?>{};
    for (final MapEntry(key: day, value: s) in g.memories.entries) {
      final [m, d] = day.split('-').map(int.parse).toList();
      final at = DateTime(now.year, m, d);
      memories[day] = await photo(s, {
        'words': Glance.said(s, at.isBefore(now) && m < now.month ? DateTime(now.year + 1, m, d) : at),
      });
    }
    final said = {
      'cameras': cameras,
      if (Platform.isIOS && g.now != null) 'now': await _lookNow(g.now!),
      'last': g.last == null ? null : await photo(g.last!, const {}),
      'memories': memories,
      'words': {
        'open': 'Open the camera'.t,
        'none': 'Your next photo shows up here.'.t,
        'quiet': 'No photo of this day yet.'.t,
        'shoot': 'Take a photo'.t,
        'roll': 'All photos'.t,
        'booth': 'Photo booth'.t,
        'steal': 'Steal a look'.t,
      },
    };
    await writeWhole(File(p.join(folder.path, 'glance.json')), utf8.encode(jsonEncode(said)));
    await for (final f in folder.list()) {
      if (f is File && !names.contains(p.basename(f.path))) await f.delete();
    }
  }
}

/// Every second corner of a table with 17 steps, three bytes for each corner, red first.
Uint8List nineSteps(String cube) {
  final corners = [
    for (final l in cube.split('\n'))
      if (RegExp(r'^\s*-?\d').hasMatch(l)) [for (final n in l.trim().split(RegExp(r'\s+'))) double.parse(n)],
  ];
  final out = BytesBuilder();
  for (var b = 0; b < 17; b += 2) {
    for (var g = 0; g < 17; g += 2) {
      for (var r = 0; r < 17; r += 2) {
        for (final v in corners[(b * 17 + g) * 17 + r]) {
          out.addByte((v.clamp(0, 1) * 255).round());
        }
      }
    }
  }
  return out.takeBytes();
}

final glanceProvider = Provider<GlanceKeeper>((ref) => GlanceKeeper(ref)..start());
