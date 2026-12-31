import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bridge/api/photo.dart' as rust;
import 'bridge/api/sight.dart' as rust;
import 'darkroom.dart';
import 'files/places.dart';
import 'files/whole.dart';
import 'log.dart';
import 'moving.dart';
import 'place.dart';
import 'rust.dart';
import 'shots.dart';

/// What was found in a finished photo, on this device. Everything here can be found again at any time.
@immutable
class Seen {
  const Seen({
    required this.of,
    this.colours = const {},
    this.light = 0.5,
    this.spread = 0.2,
    this.chroma = 0.1,
    this.sky = 0,
    this.edge = 0,
    this.sign = '',
    this.fields = '',
    this.words = const [],
    this.faces,
    this.spot,
    this.iso,
    this.focal,
  });

  factory Seen.read(Map<String, Object?> j) {
    double n(String name, double usual) => ((j[name] as num?) ?? usual).toDouble();
    return Seen(
      of: ((j['of'] as num?) ?? 0).toInt(),
      colours: {
        for (final MapEntry(:key, :value) in ((j['colours'] as Map?) ?? const {}).entries)
          if (value is num) key as String: value.toDouble(),
      },
      light: n('light', 0.5),
      spread: n('spread', 0.2),
      chroma: n('chroma', 0.1),
      sky: n('sky', 0),
      edge: n('edge', 0),
      sign: (j['sign'] as String?) ?? '',
      fields: (j['fields'] as String?) ?? '',
      words: [...?(j['words'] as List?)?.whereType<String>()],
      faces: (j['faces'] as num?)?.toInt(),
      spot: Spot.read(j['place']),
      iso: (j['iso'] as num?)?.toInt(),
      focal: (j['focal'] as num?)?.toInt(),
    );
  }

  /// `Shot.seen` when it was looked at. Another number means that the picture is another one now.
  final int of;

  /// Names of colours with the part of the picture they take, those that count.
  final Map<String, double> colours;
  final double light;
  final double spread;
  final double chroma;

  /// The part of it that is sky.
  final double sky;

  /// See `Sight.edge` in the engine.
  final double edge;

  /// To find doubles by, in hex.
  final String sign;
  final String fields;

  /// What the system says is in it, in English, on iPhones and Macs.
  final List<String> words;

  /// How many faces the system found, or null where it does not look for any.
  final int? faces;

  /// The place in its data, for photos from elsewhere.
  final Spot? spot;
  final int? iso;
  final int? focal;

  bool get grey => chroma < 0.012;
  bool get dark => light < 0.3;
  bool get bright => light > 0.62;

  Map<String, Object?> write() {
    double short(double v) => (v * 1000).round() / 1000;
    return {
      'of': of,
      'colours': {for (final e in colours.entries) e.key: short(e.value)},
      'light': short(light),
      'spread': short(spread),
      'chroma': short(chroma),
      'sky': short(sky),
      'edge': short(edge),
      'sign': sign,
      'fields': fields,
      if (words.isNotEmpty) 'words': words,
      'faces': ?faces,
      'place': ?spot?.write(),
      'iso': ?iso,
      'focal': ?focal,
    };
  }
}

/// What the system can say about a photo. Each system says what it can and nothing else.
class SystemEyes {
  const SystemEyes();
  static const _door = MethodChannel('yfcm/sight');

  /// Whether it finds faces, and whether it names things.
  Future<({bool faces, bool words})> can() async {
    if (Platform.isLinux || Platform.isWindows) return (faces: false, words: false);
    try {
      final said = await _door.invokeMapMethod<String, bool>('can');
      return (faces: said?['faces'] ?? false, words: said?['words'] ?? false);
    } on Object {
      return (faces: false, words: false);
    }
  }

  Future<({int? faces, List<String> words})> look(String path) async {
    if (Platform.isLinux || Platform.isWindows) return (faces: null, words: const <String>[]);
    try {
      final said = await _door.invokeMapMethod<String, Object?>('look', {'path': path});
      return (faces: (said?['faces'] as num?)?.toInt(), words: [...?(said?['words'] as List?)?.whereType<String>()]);
    } on MissingPluginException {
      return (faces: null, words: const <String>[]);
    } on PlatformException catch (e) {
      Log.say('eyes', e.code);
      return (faces: null, words: const <String>[]);
    }
  }

  /// Whether the device hangs on a cable, so that work in the background costs nobody anything.
  Future<bool> charging() async {
    if (Platform.isLinux) return _linuxPower();
    try {
      return await _door.invokeMethod<bool>('charging') ?? false;
    } on Object {
      return false;
    }
  }

  static Future<bool> _linuxPower() async {
    try {
      final all = Directory('/sys/class/power_supply');
      if (!all.existsSync()) return true;
      var battery = false;
      await for (final f in all.list()) {
        final type = (await File('${f.path}/type').readAsString()).trim();
        if (type == 'Mains' && (await File('${f.path}/online').readAsString()).trim() == '1') return true;
        battery = battery || type == 'Battery';
      }
      return !battery;
    } on Object {
      return false;
    }
  }
}

final systemEyesProvider = Provider<SystemEyes>((ref) => const SystemEyes());
final eyesCanProvider = FutureProvider((ref) => ref.watch(systemEyesProvider).can());

@immutable
class SeenState {
  const SeenState({this.all = const {}, this.left = 0, this.busy = false});

  /// By the ids of the shots.
  final Map<String, Seen> all;

  /// Photos that nobody looked at yet, while it works.
  final int left;
  final bool busy;
}

/// Looks at finished photos one after the other: while the device is charging, or when the person asks for it by opening a
/// page that needs it. A photo that is taken or developed goes first.
class SeenKeeper extends Notifier<SeenState> {
  Timer? _soon;
  Timer? _again;
  bool _asked = false;
  Future<void> _last = Future.value();

  File get _file => File('${ref.read(placesProvider).cache.path}/seen.json');

  @override
  SeenState build() {
    ref.onDispose(() {
      _soon?.cancel();
      _again?.cancel();
    });
    try {
      if (_file.existsSync()) {
        final j = jsonDecode(_file.readAsStringSync()) as Map<String, Object?>;
        return SeenState(all: {for (final e in j.entries) e.key: Seen.read((e.value! as Map).cast<String, Object?>())});
      }
    } on Object catch (e) {
      Log.say('seen', e);
    }
    return const SeenState();
  }

  List<Shot> _missing() {
    final all = state.all;
    return [
      for (final s in ref.read(rollProvider))
        if (s.seen > 0 && !s.isFilm && all[s.id]?.of != s.seen) s,
    ];
  }

  /// The person wants to know now.
  Future<void> ask() {
    _asked = true;
    return _work();
  }

  /// The page that needed it is closed.
  void enough() => _asked = false;

  /// Looks now and then whether it may work. Started once by the app.
  void watch() {
    _again ??= Timer.periodic(const Duration(minutes: 1), (_) => unawaited(_work()));
  }

  Future<void> _work() async {
    if (state.busy || !ref.mounted) return;
    var still = _missing();
    if (still.isEmpty) return;
    final eyes = ref.read(systemEyesProvider);
    if (!_asked && !await eyes.charging()) return;
    if (!ref.mounted || state.busy) return;
    state = SeenState(all: state.all, left: still.length, busy: true);
    try {
      await Rust.loaded();
      while (still.isNotEmpty && ref.mounted) {
        if (!_asked && !await eyes.charging()) break;
        // Developing is more urgent, and both would fight for the same memory.
        if (!ref.mounted || ref.read(darkroomProvider).waiting > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        final shot = still.removeAt(0);
        final seen = await lookAt(shot, eyes);
        if (!ref.mounted) return;
        state = SeenState(all: {...state.all, shot.id: seen}, left: still.length, busy: true);
        _save();
        if (still.isEmpty) still = _missing();
        // The page stays smooth on small machines.
        if (!_asked) await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    } finally {
      if (ref.mounted) state = SeenState(all: state.all);
    }
  }

  static Future<Seen> lookAt(Shot shot, SystemEyes eyes) async {
    try {
      final names = rust.sightColours();
      final (s, told, data) = await (
        rust.sightOf(view: shot.viewPath, original: shot.isPage ? null : shot.originalPath),
        eyes.look(shot.viewPath),
        rust.facts(path: shot.isPage ? shot.viewPath : shot.originalPath),
      ).wait;
      final f = data == null ? const <String, Object?>{} : jsonDecode(data) as Map<String, Object?>;
      return Seen(
        of: shot.seen,
        colours: {
          for (final (i, v) in s.colours.indexed)
            if (v >= 0.06) names[i]: v,
        },
        light: s.light,
        spread: s.spread,
        chroma: s.chroma,
        sky: s.sky,
        edge: s.edge,
        sign: [for (final b in s.sign) b.toRadixString(16).padLeft(2, '0')].join(),
        fields: base64Encode(s.fields),
        words: told.words,
        faces: told.faces,
        spot: Spot.read(f['place']),
        iso: (f['iso'] as num?)?.toInt(),
        focal: (f['focal35'] as num?)?.toInt(),
      );
    } on Object catch (e) {
      Log.say('look', e);
      // Written down as well, or a broken file would be tried again and again.
      return Seen(of: shot.seen);
    }
  }

  /// Forgets photos that went into the private album or are gone for good.
  void forget(Iterable<String> ids) {
    final gone = ids.toSet();
    if (!state.all.keys.any(gone.contains)) return;
    state = SeenState(
      all: {
        for (final e in state.all.entries)
          if (!gone.contains(e.key)) e.key: e.value,
      },
      left: state.left,
      busy: state.busy,
    );
    unawaited(save());
  }

  void _save() => _soon ??= Timer(const Duration(seconds: 2), save);

  Future<void> save() {
    _soon?.cancel();
    _soon = null;
    final here = {for (final s in ref.read(shotsProvider)) s.id};
    final j = {
      for (final e in state.all.entries)
        if (here.contains(e.key)) e.key: e.value.write(),
    };
    final file = _file;
    return _last = _last
        .then((_) => writeWhole(file, utf8.encode(jsonEncode(j))))
        .onError((e, _) => Log.say('seen', e));
  }
}

final seenProvider = NotifierProvider<SeenKeeper, SeenState>(SeenKeeper.new);

/// Where a photo was taken: what yfcm noted down, or what its own data say.
final spotOfProvider = Provider<Spot? Function(Shot)>((ref) {
  final seen = ref.watch(seenProvider.select((s) => s.all));
  return (s) => s.spot ?? seen[s.id]?.spot;
});
