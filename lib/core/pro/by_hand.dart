import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../capture/pro.dart';
import '../settings.dart';

/// How photos are made and written. These stay until the person changes them.
const kindSetting = Setting('photoKind', 'auto');
const formatSetting = Setting('photoFormat', 'usual');
const sizeSetting = Setting<num>('photoSize', 0);
const meterSetting = Setting('meter', 'whole');
const closeUpSetting = Setting('closeUp', 'auto');
const oneLensSetting = Setting('oneLens', false);

/// The row of wheels stands over the lens buttons.
const wheelsSetting = Setting('wheels', false);

/// Light, focus and white that are held by hand. They end with the app, so that nobody opens it the next day and finds a
/// dark picture. A set of controls keeps them for longer.
class ByHand extends Notifier<ProAsk> {
  @override
  ProAsk build() => const ProAsk();

  void change(ProAsk Function(ProAsk now) how) => state = how(state);

  /// Everything is up to the device again.
  void clear() => state = const ProAsk();
}

final byHandProvider = NotifierProvider<ByHand, ProAsk>(ByHand.new);

T _of<T extends Enum>(List<T> all, String name) => all.asNameMap()[name] ?? all.first;

/// All that is asked of the camera beyond its zoom and its flash.
final askProvider = Provider<ProAsk>((ref) {
  final s = ref.watch(
    settingsProvider.select(
      (s) => (
        s.pick(kindSetting),
        s.pick(formatSetting),
        s.pick(sizeSetting),
        s.pick(meterSetting),
        s.pick(closeUpSetting),
        s.pick(oneLensSetting),
      ),
    ),
  );
  return ref
      .watch(byHandProvider)
      .copyWith(
        kind: _of(PhotoKind.values, s.$1),
        format: _of(PhotoFormat.values, s.$2),
        size: s.$3.toInt(),
        meter: _of(Meter.values, s.$4),
        closeUp: _of(CloseUp.values, s.$5),
        oneLens: s.$6,
      );
});

/// `1/250`, `0.5 s`, `4 s`.
String shutterWords(double s) {
  if (s >= 0.95) return '${s < 9.5 && (s - s.roundToDouble()).abs() > 0.05 ? s.toStringAsFixed(1) : s.round()} s';
  if (s > 0.29) return '${s.toStringAsFixed(1)} s';
  return '1/${_usual(1 / s)}';
}

/// The numbers that stand on cameras, where one is near.
int _usual(double v) {
  for (final u in const [
    4, 5, 6, 8, 10, 13, 15, 20, 25, 30, 40, 50, 60, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, //
    1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 24000, 32000,
  ]) {
    if ((v / u - 1).abs() < 0.07) return u;
  }
  return v.round();
}

String evWords(double v) => v.abs() < 0.05 ? '0' : '${v > 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)}';
