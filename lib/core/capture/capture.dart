import 'package:flutter/foundation.dart';

import 'pro.dart';

export 'pro.dart';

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
    this.light = true,
    this.pro = const ProCan(),
    this.fastest = 30,
    this.cinema = false,
    this.pairs = false,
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
    light: (m['light'] as bool?) ?? true,
    pro: ProCan.read(m['pro']),
    fastest: ((m['fastest'] as num?) ?? 30).round(),
    cinema: (m['cinema'] as bool?) ?? false,
    pairs: (m['pairs'] as bool?) ?? false,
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

  /// Whether a person can make it brighter or darker. Some webcams cannot.
  final bool light;

  /// What can be set by hand.
  final ProCan pro;

  /// The most pictures in a second that it films.
  final int fastest;

  /// The system can film with a soft background, and lets the focus go from one person to another.
  final bool cinema;

  /// The camera of the other side can run beside it.
  final bool pairs;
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
    this.cut = 1,
    this.raw = false,
    this.aperture,
    this.turned = 0,
    this.pro = const ProNow(),
    this.depth = false,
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

  /// Zoom that the device leaves to the engine.
  final double cut;

  /// A photo without the processing of the system can be taken now.
  final bool raw;
  final double? aperture;

  /// Quarters clockwise that things on the screen turn to stand upright, however the device is held.
  final int turned;
  final ProNow pro;

  /// The frames come with how far away everything is. It was asked for, and this lens can do it.
  final bool depth;

  bool get runs => status == CaptureStatus.running;

  CaptureState copyWith({
    CaptureStatus? status,
    int? wide,
    int? high,
    int? quarters,
    double? iso,
    double? shutter,
    bool? focusing,
    bool? dark,
    bool? hot,
    double? cut,
    bool? raw,
    double? aperture,
    int? turned,
    ProNow? pro,

    /// The device does not say the time any more.
    bool unsaid = false,
    bool? depth,
  }) => CaptureState(
    status: status ?? this.status,
    wide: wide ?? this.wide,
    high: high ?? this.high,
    quarters: quarters ?? this.quarters,
    cut: cut ?? this.cut,
    raw: raw ?? this.raw,
    aperture: aperture ?? this.aperture,
    turned: turned ?? this.turned,
    pro: pro ?? this.pro,
    depth: depth ?? this.depth,
    iso: iso ?? this.iso,
    shutter: unsaid ? null : shutter ?? this.shutter,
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
    this.natural = false,
    this.pro = const ProAsk(),
    this.quick = false,
    this.quiet = false,
    this.hold,
    this.depth = false,
  });

  /// Seen from the usual lens. The device may change its lens for it.
  final double zoom;
  final double ev;
  final FlashMode flash;

  /// Places in the upright feed, 0 to 1. Null is up to the device.
  final (double, double)? focusAt;
  final (double, double)? lightAt;
  final bool locked;

  /// Photos without the processing of the system: one lens, one moment, RAW.
  final bool natural;

  /// Light, focus and white by hand.
  final ProAsk pro;

  /// Many photos in a row: speed counts more than the best of each.
  final bool quick;

  /// No sound of a shutter, where the law of the country lets the system leave it out.
  final bool quiet;

  /// For long light: light, colour and focus stay as they are, and each frame takes up to this many seconds. Null is up to
  /// the device.
  final double? hold;

  /// How far away things are is wanted with each frame and each photo, where the device knows it.
  final bool depth;

  CaptureSettings copyWith({
    double? zoom,
    double? ev,
    FlashMode? flash,
    (double, double)? Function()? focusAt,
    (double, double)? Function()? lightAt,
    bool? locked,
    bool? natural,
    ProAsk? pro,
    bool? quick,
    double? Function()? hold,
    bool? depth,
  }) => CaptureSettings(
    zoom: zoom ?? this.zoom,
    ev: ev ?? this.ev,
    flash: flash ?? this.flash,
    focusAt: focusAt == null ? this.focusAt : focusAt(),
    lightAt: lightAt == null ? this.lightAt : lightAt(),
    locked: locked ?? this.locked,
    natural: natural ?? this.natural,
    pro: pro ?? this.pro,
    quick: quick ?? this.quick,
    quiet: quiet,
    hold: hold == null ? this.hold : hold(),
    depth: depth ?? this.depth,
  );
}

/// A photo as the camera wrote it.
@immutable
class Taken {
  const Taken(this.path, {this.raw, this.film, this.quarters = 0});

  /// The original. Never changed after this.
  final String path;

  /// The same moment without the processing of the system.
  final String? raw;

  /// The moment around a live photo.
  final String? film;

  /// Quarters clockwise that the device was turned. The file itself stands upright.
  final int quarters;
}

/// A button of the device that presses the shutter.
enum Press { down, up, cancel }

/// The camera of a device. One implementation for each system, and one for machines without a camera.
abstract interface class Capture {
  Stream<CaptureState> get states;
  Stream<Press> get buttons;

  /// Something else is in front of the camera now, so a place that was tapped means nothing any more.
  Stream<void> get moved;

  /// How many degrees the horizon stands off the picture, while somebody listens.
  Stream<double> get tilt;

  /// All lenses, the usual one first. Empty when there is no camera.
  Future<List<Lens>> lenses();

  /// Starts the feed of a lens into the live picture `live`. Asks for permission at the first real use.
  Future<void> open(Lens lens, int live, CaptureSettings settings);
  Future<void> set(CaptureSettings settings);

  /// Takes a photo into `folder`. It is whole on the disk when this is done.
  Future<Taken> take(String folder);
  Future<void> close();
}
