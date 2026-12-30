import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/bridge/api/live.dart';
import '../core/cameras.dart';
import '../core/capture/fake.dart';
import '../core/capture/capture.dart';
import '../core/live.dart';
import '../core/recipe.dart';

class CameraPage extends ConsumerStatefulWidget {
  const CameraPage({super.key});

  @override
  ConsumerState<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends ConsumerState<CameraPage> {
  LivePicture? _live;
  final _capture = FakeCapture();

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final cameras = await ref.read(camerasProvider.future);
    final live = await LivePicture.open(
      const LiveShape(wide: 540, high: 720, quarters: 0, mirror: false, zoom: 1, seed: 1, fps: 0, film: false),
      Recipe.of(cameras.firstWhere((c) => c.id == 'marigold')),
    );
    await _capture.open((await _capture.lenses()).first, live.id, const CaptureSettings());
    if (mounted) setState(() => _live = live);
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color.from(alpha: 1, red: 0, green: 0, blue: 0),
    child: Center(
      child: AspectRatio(aspectRatio: 3 / 4, child: _live == null ? const SizedBox() : LiveView(_live!)),
    ),
  );
}
