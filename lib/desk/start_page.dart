import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/capture/capture.dart';
import '../core/keys.dart';
import '../core/shooter.dart';
import 'files.dart';
import 'keys_page.dart';

/// What a computer shows while there is no camera: a calm place to drop photos.
class StartPage extends ConsumerWidget {
  const StartPage(this.status, {super.key});
  final CaptureStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    // One sentence about the camera, and only a way out that works here.
    final (words, again) = switch (status) {
      CaptureStatus.taken => ('Another program is using the camera. Close it, then try again.', true),
      CaptureStatus.refused => (refusedWords(), true),
      CaptureStatus.limited => ('A rule of this computer keeps the camera closed.', false),
      CaptureStatus.missing => ('Connect a camera, and its picture is here.', false),
      _ => ('The camera did not start.', true),
    };
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomPaint(
                painter: _Dashes(p.inkFaint),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 34, 28, 28),
                  child: Column(
                    children: [
                      const YfBadge(Ph.imagesSquare, size: 64),
                      const SizedBox(height: 18),
                      YfText(
                        'Drop photos here',
                        textAlign: TextAlign.center,
                        style: YfType.heading.copyWith(color: p.ink),
                      ),
                      const SizedBox(height: 6),
                      YfText(
                        'One opens at once. Many, or a folder, get the same look together. The files stay as they are.',
                        textAlign: TextAlign.center,
                        style: YfType.body.copyWith(color: p.inkSoft),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: YfPrimaryButton(
                              label: 'Open photos',
                              icon: Ph.folderOpen,
                              // Large words need the room themselves.
                              trailing: MediaQuery.textScalerOf(context).scale(10) > 12
                                  ? null
                                  : YfKey.open.caps.join(' '),
                              onTap: () => unawaited(ref.read(filesProvider).ask()),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              YfText(
                words,
                textAlign: TextAlign.center,
                style: YfType.body.copyWith(color: p.inkSoft),
              ),
              if (again) ...[
                const SizedBox(height: 10),
                YfQuietButton(label: 'Try again', onTap: () => unawaited(ref.read(shooterProvider.notifier).open())),
              ],
              const SizedBox(height: 14),
              MergeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    const KeyCaps(YfKey.help),
                    Flexible(
                      child: YfText('shows all keys', style: YfType.caption.copyWith(color: p.inkFaint)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dashes extends CustomPainter {
  const _Dashes(this.colour);
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(1), const Radius.circular(28)));
    final paint = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (final m in path.computeMetrics()) {
      const dash = 7.0, gap = 7.0;
      for (var at = 0.0; at < m.length; at += dash + gap) {
        canvas.drawPath(m.extractPath(at, at + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => old.colour != colour;
}
