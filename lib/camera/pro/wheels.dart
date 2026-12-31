import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/capture/capture.dart';
import '../../core/pro/by_hand.dart';
import '../../core/pro/scope.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';
import 'wheel.dart';

/// The things that a wheel turns, in the order they stand.
enum WheelKind {
  iso('ISO', 'ISO'),
  shutter('Shutter', 'S'),
  aperture('Aperture', 'f'),
  focus('Focus', 'AF'),
  white('White', 'WB'),
  light('Light', 'EV');

  const WheelKind(this.words, this.short);
  final String words;
  final String short;

  /// Whether the lens in use has it.
  bool here(Shooting s) => switch (this) {
    iso => s.can.iso != null,
    shutter => s.can.shutter != null,
    aperture => s.can.aperture,
    focus => s.can.focus,
    white => s.can.kelvin != null,
    light => s.canLight,
  };

  double? held(ProAsk a) => switch (this) {
    iso => a.iso,
    shutter => a.shutter,
    aperture => a.aperture,
    focus => a.focus,
    white => a.kelvin,
    light => null,
  };

  /// What the device uses at this moment. Null when it does not say, as webcams do while they find it themselves.
  double? told(Shooting s) => switch (this) {
    iso => s.capture.iso,
    shutter => s.capture.shutter,
    aperture => s.capture.aperture,
    focus => s.capture.pro.focus,
    white => s.capture.pro.kelvin,
    light => s.ev,
  };

  /// Where the wheel begins.
  double now(Shooting s) =>
      told(s) ??
      switch (this) {
        iso => 100,
        shutter => 1 / 60,
        aperture => s.can.apertures.firstOrNull ?? 2,
        focus => 0.2,
        white => 5000,
        light => 0,
      };

  String says(double v) => switch (this) {
    iso => '${v.round()}',
    shutter => shutterWords(v),
    aperture => v.toStringAsFixed(1),
    focus =>
      v <= 0.005
          ? 'Far'
          : v >= 0.995
          ? 'Near'
          : '${(v * 100).round()}',
    white => '${v.round()}',
    light => evWords(v),
  };

  ProAsk put(ProAsk a, double? v) => switch (this) {
    iso => a.copyWith(iso: () => v),
    shutter => a.copyWith(shutter: () => v),
    aperture => a.copyWith(aperture: () => v),
    focus => a.copyWith(focus: () => v),
    white => a.copyWith(kelvin: () => v),
    light => a,
  };

  List<double> steps(ProCan can) => switch (this) {
    iso => thirds(can.iso!.$1, can.iso!.$2, 100),
    // The longest time is on the right, where there is more light.
    shutter => thirds(can.shutter!.$1, can.shutter!.$2, 1),
    aperture => can.apertures,
    focus => [for (var i = 0; i <= 100; i++) i / 100],
    white => [for (var k = can.kelvin!.$1; k <= can.kelvin!.$2 + 1; k += 100) k],
    light => [for (var i = -9; i <= 9; i++) i / 3],
  };

  bool long(List<double> all, int i) => switch (this) {
    iso || shutter || light => _whole(all, i),
    aperture => true,
    focus => i % 10 == 0,
    white => (all[i] / 100).round() % 10 == 0,
  };

  bool _whole(List<double> all, int i) {
    if (this == light) return i % 3 == 0;
    final from = this == iso ? 100 : 1;
    final third = log(all[i] / from) / ln2 * 3;
    return (third - third.round()).abs() < 0.02 && third.round() % 3 == 0;
  }

  /// Steps of a third from `least` to `most`, counted from `middle`, with both ends.
  static List<double> thirds(double least, double most, double middle) {
    final first = (log(least / middle) / ln2 * 3 - 0.05).ceil(), last = (log(most / middle) / ln2 * 3 + 0.05).floor();
    final all = [for (var i = first; i <= last; i++) middle * pow(2, i / 3).toDouble()];
    return [
      if (all.isEmpty || least < all.first * 0.97) least,
      for (final v in all) v.clamp(least, most).toDouble(),
      if (all.isNotEmpty && most > all.last * 1.03) most,
    ];
  }
}

/// The wheel that is open, if one is.
class OpenWheel extends Notifier<WheelKind?> {
  @override
  WheelKind? build() {
    // Another lens may not have it.
    ref.listen(shooterProvider.select((s) => (s.side, s.can)), (_, _) {
      if (state != null && !state!.here(ref.read(shooterProvider))) state = null;
    });
    return null;
  }

  void open(WheelKind? k) => state = k;

  /// The next one, and none after the last.
  void next() {
    final all = [
      for (final k in WheelKind.values)
        if (k.here(ref.read(shooterProvider))) k,
    ];
    if (all.isEmpty) return;
    final i = state == null ? 0 : all.indexOf(state!) + 1;
    state = i < all.length ? all[i] : null;
  }
}

final openWheelProvider = NotifierProvider<OpenWheel, WheelKind?>(OpenWheel.new);

/// Turns the open wheel, for keys.
void turnWheel(WidgetRef ref, int by) {
  final k = ref.read(openWheelProvider);
  final s = ref.read(shooterProvider);
  if (k == null || !k.here(s)) return;
  final steps = k.steps(s.can);
  final now = k.held(ref.read(byHandProvider)) ?? k.now(s);
  _put(ref, k, steps[(Wheel.nearest(steps, now) + by).clamp(0, steps.length - 1)]);
}

void _put(WidgetRef ref, WheelKind k, double v) {
  if (k == WheelKind.light) return ref.read(shooterProvider.notifier).light(v);
  ref.read(byHandProvider.notifier).change((a) => k.put(a, v));
}

/// The row of numbers over the lens buttons. A tap on one opens its wheel above it.
class WheelStrip extends ConsumerWidget {
  const WheelStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(shooterProvider);
    if (!ref.setting(wheelsSetting) || !s.capture.runs) return const SizedBox();
    final ask = ref.watch(byHandProvider).within(s.can);
    final open = ref.watch(openWheelProvider);
    final here = [
      for (final k in WheelKind.values)
        if (k.here(s)) k,
    ];
    if (here.isEmpty) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: pace(context, 240),
              curve: YfMotion.curve,
              alignment: Alignment.bottomCenter,
              child: AnimatedSwitcher(
                duration: pace(context, 180),
                child: open == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        key: ValueKey(open),
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Glass(
                          radius: 20,
                          padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                          child: _OpenWheel(kind: open, ask: ask, s: s),
                        ),
                      ),
              ),
            ),
            Glass(
              radius: 22,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [for (final k in here) _Number(kind: k, ask: ask, s: s, open: k == open)],
                      ),
                    ),
                  ),
                  // The way back is always in view, also beside more numbers than there is room for.
                  if (ask != const ProAsk())
                    Tap(
                      label: 'All automatic',
                      onTap: () => ref.read(byHandProvider.notifier).clear(),
                      child: const Icon(Ph.arrowCounterClockwise, size: 18, color: CameraColours.ink),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Number extends ConsumerWidget {
  const _Number({required this.kind, required this.ask, required this.s, required this.open});
  final WheelKind kind;
  final ProAsk ask;
  final Shooting s;
  final bool open;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final held = kind.held(ask);
    // With both held there is nothing left to set, and the number says how far away the light is.
    final meter = kind == WheelKind.light && ask.heldLight;
    final value = meter ? (s.capture.pro.off ?? 0) : held ?? kind.now(s);
    final own = held != null || (kind == WheelKind.light && !meter && s.ev != 0);
    final unsaid = held == null && !meter && kind.told(s) == null;
    final says = unsaid ? 'Auto' : kind.says(value);
    return Tap(
      label: meter ? 'Light meter' : kind.words,
      value: own || meter
          ? says
          : unsaid
          ? 'automatic'
          : '$says, automatic',
      selected: open,
      round: 14,
      tip: false,
      onTap: meter ? null : () => ref.read(openWheelProvider.notifier).open(open ? null : kind),
      child: AnimatedContainer(
        duration: pace(context, 160),
        constraints: const BoxConstraints(minWidth: 50),
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: open ? CameraColours.shade : CameraColours.clear,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            YfText(
              // Not only by colour: what the device decides has an A before it.
              own || meter || unsaid ? kind.short : (kind == WheelKind.focus ? 'AF' : 'A ${kind.short}'),
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
              style: YfType.small.copyWith(fontSize: 10, color: CameraColours.inkSoft, height: 1.2),
            ),
            YfText(
              says,
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
              style: YfType.small.copyWith(
                height: 1.25,
                color: own ? CameraColours.lamp : CameraColours.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OpenWheel extends ConsumerWidget {
  const _OpenWheel({required this.kind, required this.ask, required this.s});
  final WheelKind kind;
  final ProAsk ask;
  final Shooting s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!kind.here(s)) return const SizedBox();
    final steps = kind.steps(s.can);
    final held = kind.held(ask);
    final isLight = kind == WheelKind.light;
    final hand = held != null || (isLight && s.ev != 0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (kind == WheelKind.white) _Whites(ask: ask, s: s),
        if (kind == WheelKind.focus) const _Sharpness(),
        Row(
          children: [
            Tap(
              label: isLight ? 'As measured' : '${kind.words} automatic',
              selected: !hand,
              round: 14,
              tip: false,
              onTap: () {
                if (isLight) return ref.read(shooterProvider.notifier).light(0);
                // Turned off, it holds what the device has just now.
                ref.read(byHandProvider.notifier).change((a) => kind.put(a, hand ? null : kind.now(s)));
              },
              child: _Pill(text: isLight ? '0' : 'A', on: !hand),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                  colors: [CameraColours.clear, CameraColours.ink, CameraColours.ink, CameraColours.clear],
                  stops: [0, 0.12, 0.88, 1],
                ).createShader(r),
                child: Wheel(
                  key: ValueKey(kind),
                  label: '${kind.words} wheel',
                  steps: steps,
                  value: held ?? kind.now(s),
                  held: hand,
                  says: kind.says,
                  long: (i) => kind.long(steps, i),
                  onChanged: (v) => _put(ref, kind, v),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.on});
  final String text;
  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: pace(context, 160),
    height: 32,
    constraints: const BoxConstraints(minWidth: 36),
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(12),
      color: on ? CameraColours.lamp : CameraColours.ink.withValues(alpha: 0.12),
    ),
    child: YfText(
      text,
      maxLines: 1,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
      style: YfType.small.copyWith(color: on ? CameraColours.ground : CameraColours.ink),
    ),
  );
}

/// Lamps that people know, the grey card, and the wheel between green and magenta.
class _Whites extends ConsumerStatefulWidget {
  const _Whites({required this.ask, required this.s});
  final ProAsk ask;
  final Shooting s;

  @override
  ConsumerState<_Whites> createState() => _WhitesState();
}

class _WhitesState extends ConsumerState<_Whites> {
  bool _busy = false;

  static const _known = {'Lamp': 2900.0, 'Tube': 4000.0, 'Sun': 5500.0, 'Cloud': 6500.0, 'Shade': 7500.0};

  Future<void> _card() async {
    final capture = ref.read(captureProvider);
    final live = ref.read(shooterProvider).live;
    if (_busy || live == null || capture is! ProCapture) return;
    setState(() => _busy = true);
    // Measured without the white that is held now would be another picture, so a fresh count is waited for.
    final read = ref.read(scopeReaderProvider);
    read(live.id);
    await Future<void>.delayed(const Duration(milliseconds: 220));
    final now = read(live.id);
    final found = now == null ? null : await (capture as ProCapture).grey(now.middle);
    if (!mounted) return;
    setState(() => _busy = false);
    if (found == null) {
      showYfToast(context, 'Hold something grey or white into the middle, in even light.');
      return;
    }
    ref.read(byHandProvider.notifier).change((a) => a.copyWith(kelvin: () => found.$1, tint: found.$2));
    showYfToast(context, 'White measured: ${found.$1.round()} kelvin.');
  }

  @override
  Widget build(BuildContext context) {
    final can = widget.s.can, ask = widget.ask;
    void put(double k) => ref.read(byHandProvider.notifier).change((a) => a.copyWith(kelvin: () => k, tint: 0));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 6,
            children: [
              if (can.grey)
                Tap(
                  label: 'Measure on a grey card',
                  round: 12,
                  tip: false,
                  onTap: _busy ? null : _card,
                  child: _Pill(text: _busy ? 'Measuring' : 'Grey card', on: false),
                ),
              for (final k in _known.entries)
                if (k.value >= can.kelvin!.$1 && k.value <= can.kelvin!.$2)
                  Tap(
                    label: k.key,
                    selected: ask.kelvin == k.value && ask.tint == 0,
                    round: 12,
                    tip: false,
                    onTap: () => put(k.value),
                    child: _Pill(text: k.key, on: ask.kelvin == k.value && ask.tint == 0),
                  ),
            ],
          ),
        ),
        if (can.tint && ask.kelvin != null)
          Row(
            children: [
              Tap(
                label: 'No tint',
                selected: ask.tint == 0,
                round: 14,
                tip: false,
                onTap: () => ref.read(byHandProvider.notifier).change((a) => a.copyWith(tint: 0)),
                child: _Pill(text: 'Tint', on: ask.tint == 0),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Wheel(
                  key: const ValueKey('tint'),
                  label: 'Tint wheel',
                  steps: _tints,
                  value: ask.tint,
                  says: (v) => v == 0 ? '0' : '${v < 0 ? 'G' : 'M'} ${v.abs().round()}',
                  long: (i) => i % 5 == 0,
                  onChanged: (v) => ref.read(byHandProvider.notifier).change((a) => a.copyWith(tint: v)),
                ),
              ),
            ],
          ),
      ],
    );
  }

  static final _tints = [for (var i = -25; i <= 25; i++) i * 4.0];
}

/// The loupe, and the colour of what is sharp.
class _Sharpness extends ConsumerWidget {
  const _Sharpness();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edges = ref.setting(edgesSetting).toInt();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Tap(
            label: 'Loupe',
            selected: ref.setting(loupeSetting),
            onTap: () => ref.remember(loupeSetting, !ref.read(settingsProvider).pick(loupeSetting)),
            child: Icon(
              Ph.magnifyingGlassPlus,
              size: 20,
              color: ref.setting(loupeSetting) ? CameraColours.lamp : CameraColours.inkSoft,
            ),
          ),
          const SizedBox(width: 6),
          YfText('Sharp edges', style: YfType.small.copyWith(color: CameraColours.inkSoft)),
          for (final (i, (name, colour)) in CameraColours.edges.indexed)
            Tap(
              label: '$name for sharp edges',
              selected: i == edges,
              tip: false,
              onTap: () => ref.remember(edgesSetting, i),
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == 0 ? CameraColours.shade : colour,
                  border: Border.all(color: i == edges ? CameraColours.ink : CameraColours.clear, width: 2),
                ),
                child: i == 0
                    ? const Icon(Ph.x, size: 12, color: CameraColours.ink)
                    : i == edges
                    ? const Icon(Ph.check, size: 12, color: CameraColours.ground)
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}
