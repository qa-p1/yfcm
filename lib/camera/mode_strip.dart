import 'dart:async';
import 'dart:math';

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/modes.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';

/// The ways to shoot, in a glass capsule under the shutter. The one that is on stands in the middle. A pull shows all of
/// them and goes to the one that comes to stand there.
class ModeStrip extends ConsumerStatefulWidget {
  const ModeStrip({super.key});

  /// How high it is, with nothing tappable smaller than a finger.
  static const height = 44.0;

  @override
  ConsumerState<ModeStrip> createState() => _ModeStripState();
}

class _ModeStripState extends ConsumerState<ModeStrip> with SingleTickerProviderStateMixin {
  /// Where the row stands: the place of the middle of the capsule on it.
  late final _at = AnimationController.unbounded(vsync: this);
  bool _wide = false;
  Timer? _narrow;
  List<double> _middles = const [];
  bool _placed = false;

  @override
  void dispose() {
    _narrow?.cancel();
    _at.dispose();
    super.dispose();
  }

  static const _room = 14.0;

  TextStyle get _style => YfType.strong.copyWith(fontSize: 14);

  /// The width of each word, so that the row is exact at any size of text.
  List<double> _widths(BuildContext context, List<ShootMode> modes) {
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6);
    return [
      for (final m in modes)
        max(
          44,
          (TextPainter(
                text: TextSpan(text: YfWords.say(m.name), style: _style),
                textScaler: scaler,
                textDirection: TextDirection.ltr,
              )..layout()).width +
              2 * _room,
        ),
    ];
  }

  void _go(double to, [double speed = 0]) {
    if (context.yfCalm) {
      _at.value = to;
      return;
    }
    unawaited(_at.animateWith(SpringSimulation(spring, _at.value, to, speed)));
  }

  void _open() {
    _narrow?.cancel();
    if (!_wide) setState(() => _wide = true);
  }

  void _later() {
    _narrow?.cancel();
    _narrow = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _wide = false);
    });
  }

  void _use(ShootMode m) {
    HapticFeedback.selectionClick();
    if (m.page case final page?) {
      // It opens a page of its own, and the strip stays with what the camera does.
      final modes = ref.read(modesHereProvider);
      // Those pages take plain photos, so no blur or long light goes with them.
      if (modes.where((x) => x.id == 'photo').firstOrNull case final plain?) ref.read(modeProvider.notifier).use(plain);
      unawaited(context.push(page));
      _go(_middles[modes.indexWhere((x) => x.id == ref.read(modeProvider).id)]);
    } else {
      ref.read(modeProvider.notifier).use(m);
    }
    _later();
  }

  /// Where the strip stops when a finger lets go. A page is opened by a tap, never by letting go, so it goes past one.
  int _nearest(double at, List<ShootMode> modes, int here) {
    var best = 0;
    for (final (i, m) in _middles.indexed) {
      if ((m - at).abs() < (_middles[best] - at).abs()) best = i;
    }
    final on = best < here ? -1 : 1;
    for (var i = best; i >= 0 && i < modes.length; i += on) {
      if (modes[i].page == null) return i;
    }
    return here;
  }

  @override
  Widget build(BuildContext context) {
    final modes = ref.watch(modesHereProvider);
    final now = ref.watch(modeProvider);
    final run = ref.watch(runProvider);
    final widths = _widths(context, modes);
    var x = 0.0;
    _middles = [for (final w in widths) (x += w) - w / 2];
    final all = x;
    final here = modes.indexWhere((m) => m.id == now.id);
    ref.listen(modeProvider, (_, m) {
      final i = modes.indexWhere((o) => o.id == m.id);
      if (i >= 0) _go(_middles[i]);
    });
    if (!_placed && here >= 0) {
      _placed = true;
      _at.value = _middles[here];
    }
    if (modes.length < 2) return const SizedBox(height: ModeStrip.height);
    return LayoutBuilder(
      builder: (context, box) {
        // Closed, it shows the neighbours on both sides.
        final wide = min(box.maxWidth, _wide ? 520.0 : min(box.maxWidth * 0.62, 248.0));
        return Center(
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: YfWords.of('Ways to shoot'),
            child: AnimatedOpacity(
              // While something is on its way the strip steps back.
              opacity: run.busy ? 0.35 : 1,
              duration: pace(context, 200),
              child: IgnorePointer(
                ignoring: run.busy,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (_) {
                    _at.stop();
                    _open();
                  },
                  onHorizontalDragUpdate: (d) => _at.value = (_at.value - d.delta.dx).clamp(-30.0, all + 30),
                  onHorizontalDragEnd: (d) {
                    final speed = -d.velocity.pixelsPerSecond.dx;
                    final i = _nearest((_at.value + speed * 0.12).clamp(0.0, all), modes, max(0, here));
                    _go(_middles[i], speed);
                    modes[i].id == now.id ? _later() : _use(modes[i]);
                  },
                  child: AnimatedContainer(
                    duration: pace(context, 260),
                    curve: YfMotion.curve,
                    width: wide,
                    height: ModeStrip.height,
                    child: Glass(
                      radius: 22,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: LayoutBuilder(
                          builder: (context, inner) => AnimatedBuilder(
                            animation: _at,
                            builder: (context, _) => Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // The place in the middle, where a mode is on.
                                Center(
                                  child: Container(
                                    width: here < 0 ? 44 : widths[here] - 4,
                                    height: ModeStrip.height - 8,
                                    decoration: BoxDecoration(
                                      color: CameraColours.shade,
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                  ),
                                ),
                                for (final (i, m) in modes.indexed)
                                  if (_seen(_middles[i], widths[i], inner.maxWidth))
                                    Positioned(
                                      left: inner.maxWidth / 2 + _middles[i] - widths[i] / 2 - _at.value,
                                      width: widths[i],
                                      top: 0,
                                      bottom: 0,
                                      child: _word(m, on: m.id == now.id, far: _middles[i] - _at.value, half: wide / 2),
                                    ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Words beside the capsule are not there, neither for fingers nor for readers, until it opens.
  bool _seen(double middle, double wide, double room) => (middle - _at.value).abs() - wide / 2 < room / 2;

  Widget _word(ShootMode m, {required bool on, required double far, required double half}) => Tap(
    label: m.name,
    selected: on,
    round: 18,
    tip: false,
    onTap: () => _use(m),
    child: Center(
      child: Opacity(
        // They fade at both ends of the capsule.
        opacity: on ? 1 : (1 - (far.abs() / half - 0.55) * 1.6).clamp(0.25, 1.0),
        child: YfText(
          m.name,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.visible,
          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6),
          style: _style.copyWith(color: on ? CameraColours.lamp : CameraColours.ink),
        ),
      ),
    ),
  );
}
