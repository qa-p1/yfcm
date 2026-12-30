import 'package:flutter/foundation.dart';

/// Which way a lens looks.
enum Side { back, front, outside }

/// One lens of this device and what it can do.
@immutable
class Lens {
  const Lens({
    required this.id,
    required this.side,
    required this.factor,
    this.focal35 = 24,
    this.flash = false,
    this.focus = true,
    this.raw = false,
    this.maxZoom = 5,
    this.name = '',
  });

  factory Lens.read(Map<Object?, Object?> m) => Lens(
    id: m['id']! as String,
    side: Side.values.byName((m['side'] as String?) ?? 'outside'),
    factor: ((m['factor'] as num?) ?? 1).toDouble(),
    focal35: ((m['focal35'] as num?) ?? 24).round(),
    flash: (m['flash'] as bool?) ?? false,
    focus: (m['focus'] as bool?) ?? false,
    raw: (m['raw'] as bool?) ?? false,
    maxZoom: ((m['maxZoom'] as num?) ?? 5).toDouble(),
    name: (m['name'] as String?) ?? '',
  );

  final String id;
  final Side side;

  /// 1 is the usual lens, 0.5 sees twice as much.
  final double factor;
  final int focal35;
  final bool flash;
  final bool focus;
  final bool raw;
  final double maxZoom;
  final String name;
}

enum FlashMode { off, on, auto, always }

enum CaptureStatus { closed, opening, running, refused, limited, taken, missing, failed }

/// What the camera is doing now.
@immutable
class CaptureState {
  const CaptureState({
    this.status = CaptureStatus.closed,
    this.wide = 4,
    this.high = 3,
    this.quarters = 0,
    this.iso,
    this.shutter,
    this.focusing = false,
    this.dark = false,
    this.hot = false,
  });

  final CaptureStatus status;

  /// Size of the feed as the sensor gives it, and the quarters clockwise that bring it upright.
  final int wide;
  final int high;
  final int quarters;
  final double? iso;

  /// Seconds.
  final double? shutter;
  final bool focusing;

  /// So dark that a photo is joined from several.
  final bool dark;

  /// The device is hot: the live picture gets smaller, never the photo.
  final bool hot;

  CaptureState copyWith({CaptureStatus? status, double? iso, double? shutter, bool? focusing, bool? dark, bool? hot}) =>
      CaptureState(
        status: status ?? this.status,
        wide: wide,
        high: high,
        quarters: quarters,
        iso: iso ?? this.iso,
        shutter: shutter ?? this.shutter,
        focusing: focusing ?? this.focusing,
        dark: dark ?? this.dark,
        hot: hot ?? this.hot,
      );
}

/// What a person can set. What a device cannot do is left alone.
@immutable
class CaptureSettings {
  const CaptureSettings({
    this.zoom = 1,
    this.ev = 0,
    this.flash = FlashMode.off,
    this.focusAt,
    this.lightAt,
    this.locked = false,
  });

  /// Seen from the usual lens. The device may change its lens for it.
  final double zoom;
  final double ev;
  final FlashMode flash;

  /// Places in the upright feed, 0 to 1. Null is up to the device.
  final (double, double)? focusAt;
  final (double, double)? lightAt;
  final bool locked;

  CaptureSettings copyWith({
    double? zoom,
    double? ev,
    FlashMode? flash,
    (double, double)? Function()? focusAt,
    (double, double)? Function()? lightAt,
    bool? locked,
  }) => CaptureSettings(
    zoom: zoom ?? this.zoom,
    ev: ev ?? this.ev,
    flash: flash ?? this.flash,
    focusAt: focusAt == null ? this.focusAt : focusAt(),
    lightAt: lightAt == null ? this.lightAt : lightAt(),
    locked: locked ?? this.locked,
  );
}

/// A photo as the camera wrote it.
@immutable
class Taken {
  const Taken(this.path, {this.raw, this.film});

  /// The original. Never changed after this.
  final String path;

  /// The same moment without the processing of the system.
  final String? raw;

  /// The moment around a live photo.
  final String? film;
}

/// The camera of a device. One implementation for each system, and one for machines without a camera.
abstract interface class Capture {
  Stream<CaptureState> get states;

  /// All lenses, the usual one first. Empty when there is no camera.
  Future<List<Lens>> lenses();

  /// Starts the feed of a lens into the live picture `live`. Asks for permission at the first real use.
  Future<void> open(Lens lens, int live, CaptureSettings settings);
  Future<void> set(CaptureSettings settings);

  /// Takes a photo into `folder`. It is whole on the disk when this is done.
  Future<Taken> take(String folder);
  Future<void> close();
}
