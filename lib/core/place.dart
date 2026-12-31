import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'log.dart';
import 'settings.dart';
import 'shots.dart';

/// Whether new photos remember where they were taken, and photos are shown on a map. Off until the person turns it on.
const placeSetting = Setting('place', false);

/// A place on the earth, in degrees to the north and to the east.
@immutable
class Spot {
  const Spot(this.north, this.east);

  static Spot? read(Object? j) => switch (j) {
    [final num n, final num e, ...] when n.abs() <= 90 && e.abs() <= 180 => Spot(n.toDouble(), e.toDouble()),
    _ => null,
  };

  final double north;
  final double east;

  List<double> write() => [north, east];

  /// Kilometres along the ground.
  double to(Spot o) {
    double rad(double d) => d * pi / 180;
    final a =
        pow(sin(rad(o.north - north) / 2), 2) +
        cos(rad(north)) * cos(rad(o.north)) * pow(sin(rad(o.east - east) / 2), 2);
    return 12742 * asin(min(1, sqrt(a)));
  }

  /// `22.72 N, 75.86 E`
  String get words =>
      '${north.abs().toStringAsFixed(2)} ${north < 0 ? 'S' : 'N'}, ${east.abs().toStringAsFixed(2)} ${east < 0 ? 'W' : 'E'}';

  @override
  bool operator ==(Object other) => other is Spot && other.north == north && other.east == east;
  @override
  int get hashCode => Object.hash(north, east);
}

extension Placed on Shot {
  /// Where it was taken, when it is known.
  Spot? get spot => Spot.read(rest['place']);
}

/// A town of the small map.
@immutable
class Town {
  const Town(this.name, this.country, this.size, this.at);
  final String name;
  final String country;

  /// 0 is a village, 9 the largest cities.
  final int size;
  final Spot at;
}

/// What a line on the map is. The numbers are those of `tool/map.py`.
enum MapLine { far, land, lake, river, border, openBorder, state }

/// One line in degrees, east and north in turn, with the box that it fits into.
class MapWay {
  MapWay(this.points) {
    for (var i = 0; i < points.length; i += 2) {
      left = min(left, points[i]);
      right = max(right, points[i]);
      low = min(low, points[i + 1]);
      high = max(high, points[i + 1]);
    }
  }
  final Float32List points;
  double left = 180, right = -180, low = 90, high = -90;
}

/// The small map that comes with yfcm: coasts, borders and towns. It needs no network.
class World {
  World._(this.ways, this.towns);

  factory World.read(Uint8List bytes) {
    if (bytes.length < 4 || String.fromCharCodes(bytes, 0, 4) != 'YFM1') throw const FormatException('no map');
    var at = 4;
    int number() {
      var n = 0;
      for (var shift = 0; ; shift += 7) {
        final b = bytes[at++];
        n |= (b & 127) << shift;
        if (b < 128) return n;
      }
    }

    int signed() {
      final n = number();
      return n.isOdd ? -((n + 1) >> 1) : n >> 1;
    }

    String word() {
      final n = number();
      at += n;
      return String.fromCharCodes(_letters(bytes, at - n, at));
    }

    final ways = <MapLine, List<MapWay>>{};
    for (var layers = number(); layers > 0; layers--) {
      final kind = MapLine.values[number()];
      ways[kind] = [
        for (var lines = number(); lines > 0; lines--)
          () {
            final n = number(), p = Float32List(n * 2);
            var x = 0, y = 0;
            for (var i = 0; i < n; i++) {
              p[i * 2] = (x += signed()) / _steps;
              p[i * 2 + 1] = (y += signed()) / _steps;
            }
            return MapWay(p);
          }(),
      ];
    }
    final countries = [for (var n = number(); n > 0; n--) word()];
    final towns = [
      for (var n = number(); n > 0; n--)
        () {
          final name = word(), country = countries[number()], size = number();
          final east = signed() / _steps, north = signed() / _steps;
          return Town(name, country, size, Spot(north, east));
        }(),
    ];
    return World._(ways, towns);
  }

  static const _steps = 180;

  /// UTF-8 by hand, because the words are short and many.
  static Iterable<int> _letters(Uint8List b, int from, int to) sync* {
    for (var i = from; i < to;) {
      final c = b[i];
      final (more, first) = c < 0x80 ? (0, c) : (c < 0xE0 ? (1, c & 31) : (c < 0xF0 ? (2, c & 15) : (3, c & 7)));
      var letter = first;
      for (var k = 1; k <= more; k++) {
        letter = letter << 6 | b[i + k] & 63;
      }
      yield letter;
      i += more + 1;
    }
  }

  final Map<MapLine, List<MapWay>> ways;

  /// The largest first.
  final List<Town> towns;

  final _known = <(int, int), (Town, double)?>{};

  /// The next town and how far it is, or null when there is none within 300 km.
  (Town, double)? near(Spot at) => _known.putIfAbsent(((at.north * 50).round(), (at.east * 50).round()), () {
    (Town, double)? best;
    for (final t in towns) {
      if ((t.at.north - at.north).abs() > 3) continue;
      final far = t.at.to(at);
      if (far < (best?.$2 ?? 300)) best = (t, far);
    }
    return best;
  });

  /// `Indore, India`, `Near Manali, India`, or the numbers where no town is.
  String nameOf(Spot at) => switch (near(at)) {
    (final t, final far) when far < 25 => '${t.name}, ${t.country}',
    (final t, _) => 'Near ${t.name}, ${t.country}',
    null => at.words,
  };
}

/// What the system knows of where this device is. It is asked only while places are on.
class Whereabouts {
  const Whereabouts();
  static const _door = MethodChannel('yfcm/place');

  /// Computers with Linux and Windows are not asked.
  Future<bool> can() async => await _ask<bool>('can') ?? false;

  /// Asks the person, the first time. `ok`, `refused`, or `off` when the device has it switched off for all apps.
  Future<String> allow() async => await _ask<String>('allow') ?? 'refused';

  /// Keeps the place fresh while photos are taken, so that no photo waits for it.
  Future<void> follow(bool on) => _ask<void>('follow', {'on': on});

  /// The last place that is not older than two minutes, or null.
  Future<Spot?> here() async => Spot.read(await _ask<List<Object?>>('here'));

  Future<T?> _ask<T>(String what, [Object? with_]) async {
    if (Platform.isLinux || Platform.isWindows) return null;
    try {
      return await _door.invokeMethod<T>(what, with_);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      Log.say('place', e.code);
      return null;
    }
  }
}

final whereaboutsProvider = Provider<Whereabouts>((ref) => const Whereabouts());
final canPlaceProvider = FutureProvider<bool>((ref) => ref.watch(whereaboutsProvider).can());

/// Writes the place into photos that were just taken, while places are on. It never stands between a finger and a photo:
/// the photo is on the disk first, and the place comes after.
class PlaceKeeper extends Notifier<void> {
  final _done = <String>{};

  @override
  void build() {
    final on = ref.watch(settingsProvider.select((s) => s.pick(placeSetting)));
    final where = ref.watch(whereaboutsProvider);
    unawaited(where.follow(on));
    if (!on) return;
    ref.onDispose(() => unawaited(where.follow(false)));
    _done.addAll([for (final s in ref.read(shotsProvider)) s.id]);
    ref.listen(shotsProvider, (_, all) {
      // New ones stand at the top.
      for (final s in all.take(12)) {
        if (!_done.add(s.id)) continue;
        // One that was brought in from elsewhere was not taken here.
        if (s.rest.containsKey('from') || s.spot != null) continue;
        if (DateTime.now().difference(s.taken).abs() < const Duration(minutes: 1)) unawaited(_mark(s.id, where));
      }
    });
  }

  Future<void> _mark(String id, Whereabouts where) async {
    for (var i = 0; i < 6; i++) {
      final at = await where.here();
      if (!ref.mounted) return;
      if (at != null) {
        await ref.read(shotsProvider.notifier).change(id, (s) => s.copyWith(rest: {...s.rest, 'place': at.write()}));
        return;
      }
      // The first photo after the start is quicker than the satellites.
      await Future<void>.delayed(const Duration(seconds: 4));
      if (!ref.mounted) return;
    }
  }
}

final placeKeeperProvider = NotifierProvider<PlaceKeeper, void>(PlaceKeeper.new);

/// Read when something needs it the first time.
final worldProvider = FutureProvider<World>((ref) async {
  final b = await rootBundle.load('assets/world.map');
  return World.read(b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes));
});
