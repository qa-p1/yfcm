import 'package:flutter/foundation.dart';

import 'capture.dart';

/// How a photo is made: up to the device, one moment without its processing, several joined in the dark, or as large as
/// it goes.
enum PhotoKind { auto, natural, night, max }

/// What the original is written as. `both` is a RAW file with a finished picture beside it.
enum PhotoFormat { usual, jpeg, heif10, raw, both }

/// Which part of the picture says how light it becomes.
enum Meter { whole, centre, spot, highlights }

/// The lens for things that are very close.
enum CloseUp { auto, on, off }

(double, double)? _pair(Object? v) =>
    v is List && v.length == 2 ? ((v[0]! as num).toDouble(), (v[1]! as num).toDouble()) : null;

Set<T> _some<T extends Enum>(List<T> all, Object? v) => {
  for (final name in v is List ? v : const <Object?>[]) ?all.asNameMap()[name],
};

/// What of the light and the lens a person can set by hand, as the device says it. What is null cannot be set, and then
/// nothing of it is shown.
@immutable
class ProCan {
  const ProCan({
    this.iso,
    this.shutter,
    this.focus = false,
    this.apertures = const [],
    this.kelvin,
    this.tint = false,
    this.grey = false,
    this.meters = const {},
    this.kinds = const {},
    this.formats = const {},
    this.sizes = const [],
    this.closeUp = false,
    this.joinsNight = false,
  });

  factory ProCan.read(Object? m) => m is! Map
      ? const ProCan()
      : ProCan(
          iso: _pair(m['iso']),
          shutter: _pair(m['shutter']),
          focus: m['focus'] == true,
          apertures: [for (final a in (m['apertures'] as List?) ?? const []) (a as num).toDouble()],
          kelvin: _pair(m['kelvin']),
          tint: m['tint'] == true,
          grey: m['grey'] == true,
          meters: _some(Meter.values, m['meters']),
          kinds: _some(PhotoKind.values, m['kinds']),
          formats: _some(PhotoFormat.values, m['formats']),
          sizes: [for (final s in (m['sizes'] as List?) ?? const []) (s as num).toInt()],
          closeUp: m['closeUp'] == true,
          joinsNight: m['joinsNight'] == true,
        );

  final (double, double)? iso;

  /// Seconds, the shortest first.
  final (double, double)? shutter;
  final bool focus;

  /// More than one only where the lens really opens and closes.
  final List<double> apertures;
  final (double, double)? kelvin;
  final bool tint;

  /// White can be measured on a grey card.
  final bool grey;
  final Set<Meter> meters;
  final Set<PhotoKind> kinds;
  final Set<PhotoFormat> formats;

  /// Megapixels, the smallest first.
  final List<int> sizes;
  final bool closeUp;

  /// The device joins nothing in the dark by itself, so yfcm takes several pictures and joins them.
  final bool joinsNight;

  bool get aperture => apertures.length > 1;

  /// Whether there is any wheel to turn.
  bool get wheels => iso != null || shutter != null || focus || aperture || kelvin != null;
}

/// What a person set by hand. Null is up to the device.
@immutable
class ProAsk {
  const ProAsk({
    this.iso,
    this.shutter,
    this.focus,
    this.aperture,
    this.kelvin,
    this.tint = 0,
    this.meter = Meter.whole,
    this.kind = PhotoKind.auto,
    this.format = PhotoFormat.usual,
    this.size = 0,
    this.closeUp = CloseUp.auto,
    this.oneLens = false,
  });

  final double? iso;
  final double? shutter;

  /// 0 is as far as the lens goes, 1 as near.
  final double? focus;
  final double? aperture;
  final double? kelvin;

  /// From -100, green, to 100, magenta. It counts only with [kelvin].
  final double tint;
  final Meter meter;
  final PhotoKind kind;
  final PhotoFormat format;

  /// Megapixels, 0 is the usual size.
  final int size;
  final CloseUp closeUp;

  /// The lens stays the same, whatever is close or dark.
  final bool oneLens;

  bool get wantsRaw => kind == PhotoKind.natural || format == PhotoFormat.raw || format == PhotoFormat.both;

  /// The RAW is the photo, and nothing is kept beside it.
  bool get onlyRaw => format != PhotoFormat.both && wantsRaw;

  /// Both are held, so the light does not change by itself any more.
  bool get heldLight => iso != null && shutter != null;

  Map<String, Object?> write() => {
    'iso': iso,
    'shutter': shutter,
    'focus': focus,
    'aperture': aperture,
    'kelvin': kelvin,
    'tint': tint,
    'meter': meter.name,
    'kind': kind.name,
    'format': format.name,
    'size': size,
    'closeUp': closeUp.name,
  };

  ProAsk copyWith({
    double? Function()? iso,
    double? Function()? shutter,
    double? Function()? focus,
    double? Function()? aperture,
    double? Function()? kelvin,
    double? tint,
    Meter? meter,
    PhotoKind? kind,
    PhotoFormat? format,
    int? size,
    CloseUp? closeUp,
    bool? oneLens,
  }) => ProAsk(
    iso: iso == null ? this.iso : iso(),
    shutter: shutter == null ? this.shutter : shutter(),
    focus: focus == null ? this.focus : focus(),
    aperture: aperture == null ? this.aperture : aperture(),
    kelvin: kelvin == null ? this.kelvin : kelvin(),
    tint: tint ?? this.tint,
    meter: meter ?? this.meter,
    kind: kind ?? this.kind,
    format: format ?? this.format,
    size: size ?? this.size,
    closeUp: closeUp ?? this.closeUp,
    oneLens: oneLens ?? this.oneLens,
  );

  /// What is asked of a lens that cannot do all of it, for example after turning around.
  ProAsk within(ProCan can) {
    double? into(double? v, (double, double)? range) => v == null || range == null ? null : v.clamp(range.$1, range.$2);
    return ProAsk(
      iso: into(iso, can.iso),
      shutter: into(shutter, can.shutter),
      focus: can.focus ? focus : null,
      aperture: can.apertures.contains(aperture) ? aperture : null,
      kelvin: into(kelvin, can.kelvin),
      tint: can.tint ? tint : 0,
      meter: can.meters.contains(meter) ? meter : Meter.whole,
      kind: can.kinds.contains(kind) ? kind : PhotoKind.auto,
      format: can.formats.contains(format) ? format : PhotoFormat.usual,
      size: can.sizes.contains(size) ? size : 0,
      closeUp: can.closeUp ? closeUp : CloseUp.auto,
      oneLens: oneLens,
    );
  }

  @override
  bool operator ==(Object other) => other is ProAsk && mapEquals(other.write(), write()) && other.oneLens == oneLens;
  @override
  int get hashCode => Object.hash(iso, shutter, focus, kelvin, tint, meter, kind, format, size);
}

/// What the lens and the light stand at now, also while the device decides.
@immutable
class ProNow {
  const ProNow({this.focus, this.kelvin, this.tint, this.off, this.closeUp = false, this.lens});

  ProNow read(Map<Object?, Object?> m) {
    double? number(String k, double? was) => m.containsKey(k) ? (m[k] as num?)?.toDouble() : was;
    return ProNow(
      focus: number('focus', focus),
      kelvin: number('kelvin', kelvin),
      tint: number('tint', tint),
      off: number('off', off),
      closeUp: (m['closeUp'] as bool?) ?? closeUp,
      lens: number('lens', lens),
    );
  }

  final double? focus;
  final double? kelvin;
  final double? tint;

  /// Steps of light away from what the meter wants.
  final double? off;

  /// The lens for close things is in use.
  final bool closeUp;

  /// The factor of the lens in use.
  final double? lens;
}

/// One picture of a row that belongs together.
@immutable
class RowStep {
  const RowStep({this.ev = 0, this.focus});

  /// Steps of light from the usual picture.
  final double ev;
  final double? focus;
}

/// A slider or a list on the camera button of a phone was moved.
@immutable
class ButtonTurn {
  const ButtonTurn(this.what, this.value);

  /// `camera`, `light` or `zoom`.
  final String what;
  final double value;
}

/// What more a camera of a device can do. One that cannot does not say that it is one.
abstract interface class ProCapture {
  /// Takes several photos into `folder`, one right after the other, each with its own light or distance. The first is the
  /// usual one. Null when this must be done with one photo after the other.
  Future<List<Taken>?> row(String folder, List<RowStep> steps);

  /// Measures white on what is in the middle, and holds it: kelvin and tint. `middle` is the light that the engine sees
  /// there. Null when it is too dark or too bright.
  Future<(double, double)?> grey(List<double> middle);

  /// The volume keys and the like belong to the shutter while this is on.
  Future<void> keys({required bool on});

  Stream<ButtonTurn> get turns;

  /// The names for the list on the camera button, and which of them is in use.
  Future<void> offer(List<String> names, int now);
}
