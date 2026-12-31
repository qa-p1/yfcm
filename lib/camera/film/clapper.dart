import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/capture/hands.dart';
import '../../core/film/choices.dart';
import '../../core/looks.dart';
import '../../core/settings.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';

/// A clapper as large as the screen. Hold it before the other cameras and tap it: the arm falls, the screen flashes and a
/// tone is heard, all in the same moment, so that films and sounds of several devices can be laid on each other later.
Future<void> showClapper(BuildContext context) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Close the clapper',
  transitionDuration: pace(context, 260),
  transitionBuilder: (context, a, _, child) => FadeTransition(opacity: a, child: child),
  pageBuilder: (_, _, _) => const Clapper(),
);

class Clapper extends ConsumerStatefulWidget {
  const Clapper({super.key});

  @override
  ConsumerState<Clapper> createState() => _ClapperState();
}

class _ClapperState extends ConsumerState<Clapper> with SingleTickerProviderStateMixin {
  late final _arm = AnimationController(vsync: this, value: 1, duration: const Duration(milliseconds: 700));
  late final Timer _clock;
  bool _flash = false;

  /// The clapper always shows a time. Without a chosen one it is the time of the day.
  int get _picture {
    final settings = ref.read(settingsProvider);
    final now = DateTime.now(), fps = _fps;
    return (settings.pick(filmCode) == 'free' ? codeAt(now, fps, settings) : null) ??
        codeAt(now, fps, {...settings, filmCode.name: 'clock'})!;
  }

  double get _fps => fpsOf(ref.read(chosenProvider), ref.read(settingsProvider));

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(milliseconds: 33), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    _arm.dispose();
    super.dispose();
  }

  Future<void> _clap() async {
    if (_flash || _arm.isAnimating) return;
    // The arm falls quickly, and everything happens when it lands.
    await _arm.animateTo(0, duration: const Duration(milliseconds: 70), curve: Curves.easeIn);
    if (!mounted) return;
    unawaited(HapticFeedback.heavyImpact());
    unawaited(ref.read(handsProvider).beep());
    setState(() => _flash = true);
    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (!mounted) return;
    setState(() => _flash = false);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    ref.remember(clapTake, ref.read(settingsProvider).pick(clapTake) + 1);
    unawaited(_arm.animateTo(1, curve: YfMotion.curve));
  }

  void _scene(int by) {
    final n = (int.tryParse(ref.read(settingsProvider).pick(clapScene)) ?? 1) + by;
    ref
      ..remember(clapScene, '${max(1, n)}')
      ..remember(clapTake, 1);
  }

  @override
  Widget build(BuildContext context) {
    final scene = ref.setting(clapScene), take = ref.setting(clapTake).toInt();
    final now = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    final small = YfType.caption.copyWith(color: CameraColours.inkSoft, decoration: TextDecoration.none);
    final large = YfType.number.copyWith(color: CameraColours.ink, decoration: TextDecoration.none);
    Widget count(String name, String value, VoidCallback less, VoidCallback more) => Expanded(
      child: Column(
        children: [
          YfText(name, style: small),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Step(icon: Ph.minus, label: '$name, one less', onTap: less),
              Flexible(
                child: FittedBox(child: YfText(value, style: large.copyWith(fontSize: 44))),
              ),
              _Step(icon: Ph.plus, label: '$name, one more', onTap: more),
            ],
          ),
        ],
      ),
    );
    return Material(
      color: _flash ? CameraColours.ink : CameraColours.ground,
      child: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: Stack(
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 18,
                  children: [
                    Semantics(
                      button: true,
                      label: YfWords.of('Clap'),
                      onTap: () => unawaited(_clap()),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => unawaited(_clap()),
                        child: AspectRatio(aspectRatio: 1.9, child: CustomPaint(painter: _ArmPainter(_arm))),
                      ),
                    ),
                    FittedBox(
                      child: YfText(
                        codeWords(_picture, _fps),
                        textScaler: TextScaler.noScaling,
                        style: large.copyWith(fontSize: 58, color: CameraColours.lamp),
                      ),
                    ),
                    Row(
                      children: [
                        count('Scene', scene, () => _scene(-1), () => _scene(1)),
                        count(
                          'Take',
                          '$take',
                          () => ref.remember(clapTake, max(1, take - 1)),
                          () => ref.remember(clapTake, take + 1),
                        ),
                      ],
                    ),
                    YfText(
                      '${two(now.day)}.${two(now.month)}.${now.year}   ${_fps.round()} pictures a second   '
                      '${ref.watch(chosenProvider)?.name ?? ''}',
                      textAlign: TextAlign.center,
                      style: small,
                    ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: Alignment.topLeft,
              child: GlassButton(
                icon: Ph.x,
                label: 'Close the clapper',
                size: 44,
                onTap: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    label: label,
    onTap: onTap,
    child: SizedBox.square(dimension: 44, child: Icon(icon, size: 18, color: CameraColours.ink)),
  );
}

/// A board with stripes, and an arm with stripes that turns around its left end.
class _ArmPainter extends CustomPainter {
  _ArmPainter(this.open) : super(repaint: open);
  final Animation<double> open;

  static void _stripes(Canvas canvas, Rect box, {required bool lean}) {
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(box, const Radius.circular(6)))
      ..drawRect(box, Paint()..color = CameraColours.ink);
    final dark = Paint()..color = CameraColours.ground;
    final wide = box.width / 7, by = box.height * 0.8 * (lean ? 1 : -1);
    for (var x = box.left - wide; x < box.right + wide; x += wide) {
      canvas.drawPath(
        Path()..addPolygon([
          Offset(x + by / 2, box.top),
          Offset(x + by / 2 + wide / 2, box.top),
          Offset(x - by / 2 + wide / 2, box.bottom),
          Offset(x - by / 2, box.bottom),
        ], true),
        dark,
      );
    }
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final high = size.height * 0.17;
    final joint = Offset(size.width * 0.03, size.height * 0.48);
    // The lower bar and the board.
    final board = Rect.fromLTRB(0, joint.dy, size.width, size.height);
    canvas
      ..drawRRect(RRect.fromRectAndRadius(board, const Radius.circular(10)), Paint()..color = CameraColours.line)
      ..drawRRect(
        RRect.fromRectAndRadius(board.deflate(1.5), const Radius.circular(9)),
        Paint()..color = CameraColours.ground,
      );
    _stripes(canvas, Rect.fromLTWH(0, joint.dy, size.width, high), lean: false);
    canvas
      ..save()
      ..translate(joint.dx, joint.dy)
      ..rotate(-0.42 * open.value);
    _stripes(canvas, Rect.fromLTWH(-joint.dx, -high, size.width, high), lean: true);
    canvas
      ..restore()
      ..drawCircle(joint + Offset(high * 0.25, 0), high * 0.16, Paint()..color = CameraColours.inkSoft);
  }

  @override
  bool shouldRepaint(_ArmPainter old) => false;
}
