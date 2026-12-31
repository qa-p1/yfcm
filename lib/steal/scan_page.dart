import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/live.dart' as rust;
import '../core/errors.dart';
import '../core/files/import.dart';
import '../core/links.dart';
import '../core/live.dart';
import '../core/own_cameras.dart';
import '../core/paper.dart';
import '../core/shooter.dart';
import '../core/widgets/glass.dart';
import 'receive.dart';

/// Reads the code of a camera from the live picture, or from a photo of it.
class ScanPage extends ConsumerStatefulWidget {
  const ScanPage({super.key});

  @override
  ConsumerState<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends ConsumerState<ScanPage> {
  Timer? _clock;
  bool _busy = false;
  String _last = '';

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(milliseconds: 280), (_) => unawaited(_look()));
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _look() async {
    final live = ref.read(shooterProvider).live;
    if (_busy || live == null) return;
    final text = rust.liveCode(id: live.id);
    rust.liveSeekCode(id: live.id);
    if (text == null || text == _last) return;
    _last = text;
    _busy = true;
    try {
      final o = await ref.read(receiverProvider).fromText(text);
      if (!mounted) return;
      // The code of another device, or any other link of yfcm.
      if (o == null && await ref.read(followLinkProvider)(GoRouter.of(context), text)) return;
      if (!mounted) return;
      if (o == null) return showYfToast(context, 'This code is no camera of yfcm.');
      await _show(o);
    } finally {
      _busy = false;
    }
  }

  Future<void> _show(Own o) async {
    final kept = await receiveCamera(context, o);
    if (kept && mounted) return context.pop();
    // The same code may be looked at once more.
    _last = '';
  }

  Future<void> _photo() async {
    try {
      final files = await ref.read(pickPhotosProvider)(PhotoSource.here.first, most: 1);
      if (files.isEmpty || !mounted) return;
      _busy = true;
      final o = await ref.read(receiverProvider).fromPhoto(files.first);
      if (!mounted) return;
      if (o == null) return showYfToast(context, 'No camera of yfcm was found on this photo.');
      await _show(o);
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(shooterProvider);
    final live = s.live;
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: Builder(
        builder: (context) => Scaffold(
          backgroundColor: Paper.black,
          body: BackdropGroup(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (live != null) ...[
                  FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(width: 900 * s.ratio, height: 900, child: LiveView(live)),
                  ),
                  const CustomPaint(painter: _Window()),
                ],
                SafeArea(
                  minimum: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: GlassButton(icon: Ph.x, label: 'Close', size: 44, onTap: context.pop),
                      ),
                      const Spacer(),
                      Glass(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        child: YfText(
                          live == null
                              ? 'There is no live picture now. A photo of the code works as well.'
                              : 'Hold the code of a camera or of another device into the frame.',
                          textAlign: TextAlign.center,
                          style: YfType.body.copyWith(color: context.yf.ink),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: YfPrimaryButton(
                          label: 'Read it from a photo',
                          icon: Ph.image,
                          onTap: () => unawaited(_photo()),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dark around a clear square, so that one knows where the code belongs.
class _Window extends CustomPainter {
  const _Window();

  @override
  void paint(Canvas canvas, Size size) {
    final side = (size.shortestSide * 0.72).clamp(180.0, 420.0);
    final hole = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(size.width / 2, size.height * 0.43), width: side, height: side),
      const Radius.circular(24),
    );
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRRect(hole),
        Paint()..color = Paper.black.withValues(alpha: 0.55),
      )
      ..drawRRect(
        hole,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = Paper.white,
      );
  }

  @override
  bool shouldRepaint(_Window old) => false;
}
