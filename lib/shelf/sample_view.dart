import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/closet.dart';
import '../core/looks.dart';
import '../core/samples.dart';
import '../core/settings.dart';
import '../core/widgets/glass.dart';

/// What a camera makes of a picture. Until it is made, [waiting] stands in its place; when a setting changes, the old one
/// stays until the new one is there.
class SampleView extends ConsumerStatefulWidget {
  const SampleView({
    super.key,
    required this.camera,
    required this.subject,
    required this.waiting,
    this.longest = 640,
    this.over,
    this.onSeen,
  });

  final Camera camera;
  final Subject subject;
  final Widget waiting;
  final int longest;

  /// Drawn over the picture once it is there.
  final Widget? over;

  /// The first picture is there.
  final VoidCallback? onSeen;

  @override
  ConsumerState<SampleView> createState() => _SampleViewState();
}

class _SampleViewState extends ConsumerState<SampleView> {
  File? _file;
  String? _name;
  Timer? _rest;

  @override
  void dispose() {
    _rest?.cancel();
    super.dispose();
  }

  void _ask(SampleOrder o) {
    if (o.name == _name) return;
    final samples = ref.read(samplesProvider);
    final first = _name == null;
    _name = o.name;
    _rest?.cancel();
    final there = samples.ready(o);
    if (there != null) {
      _file = there;
      if (first) scheduleMicrotask(() => widget.onSeen?.call());
      return;
    }
    void go() => unawaited(
      samples.make(o, wants: () => mounted && _name == o.name).then((f) {
        if (!mounted || f == null || _name != o.name) return;
        setState(() => _file = f);
        widget.onSeen?.call();
      }),
    );
    first ? go() : _rest = Timer(const Duration(milliseconds: 140), go);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.camera;
    // Only its own settings make a new picture necessary.
    ref.watch(settingsProvider.select((s) => '${s.pick(tweaks)[c.id]}'));
    if (widget.subject == lastPhoto) ref.watch(lastShotProvider);
    final settings = ref.read(settingsProvider);
    var order = sampleOf(c, widget.subject, settings, longest: widget.longest);
    if (widget.subject == lastPhoto) {
      final shot = ref.read(lastShotProvider);
      if (shot == null) return widget.waiting;
      order = SampleOrder(
        subject: shot.originalPath,
        recipe: order.recipe,
        shape: shot.ratio < 1 && c.shape != null && c.shape! > 1 ? 1 / c.shape! : c.shape ?? shot.ratio,
        longest: widget.longest,
      );
    }
    _ask(order);
    final f = _file;
    final paper = order.recipe.rest.containsKey('frame');
    return AnimatedSwitcher(
      duration: pace(context, 260),
      layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, ?now]),
      child: f == null
          ? KeyedSubtree(key: const ValueKey('waiting'), child: widget.waiting)
          : Stack(
              key: ValueKey(f.path),
              fit: StackFit.expand,
              children: [
                _Laid(file: f, paper: paper, longest: widget.longest),
                ?widget.over,
              ],
            ),
    );
  }
}

/// A picture that fills its room. One with paper around it lies in the middle, whole, with its shadow.
class _Laid extends StatelessWidget {
  const _Laid({required this.file, required this.paper, required this.longest});
  final File file;
  final bool paper;
  final int longest;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final image = Image.file(
      file,
      fit: paper ? BoxFit.contain : BoxFit.cover,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => const SizedBox(),
    );
    if (!paper) return image;
    return CustomPaint(
      painter: _Lit([Color.lerp(p.raised, p.ink, 0.14)!, p.raised]),
      child: Padding(padding: const EdgeInsets.all(14), child: image),
    );
  }
}

/// The ground a camera stands on: a little of its own colour, lit from the upper left.
class Stage extends StatelessWidget {
  const Stage({super.key, required this.camera, this.child});
  final Camera camera;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, own = Color(camera.body.main), second = Color(camera.body.second);
    // Black and white bodies borrow the second colour, so that no stage is grey.
    final hue = HSLColor.fromColor(own).saturation > 0.18 ? own : second;
    return CustomPaint(
      painter: _Lit([
        for (final (own, light) in const [(0.36, 0.12), (0.27, 0.05), (0.17, 0.0), (0.07, 0.0)])
          Color.lerp(Color.lerp(p.surface, hue, own), p.ink, light)!,
        p.surface,
      ]),
      child: child,
    );
  }
}

/// Light from the upper left. It is drawn small and made large by the canvas: on OpenGL the numbers of a gradient over more
/// than about 250 px do not fit into its half floats, and it breaks off (seen with Flutter 3.50 on Linux).
class _Lit extends CustomPainter {
  const _Lit(this.colours);
  final List<Color> colours;

  static const _room = Rect.fromLTWH(0, 0, 32, 32);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas
      ..save()
      ..scale(size.width / _room.width, size.height / _room.height)
      ..drawRect(
        _room,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.55, -0.8),
            radius: 1.15,
            colors: colours,
          ).createShader(_room),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_Lit old) => !listEquals(old.colours, colours);
}

/// Whether a camera has settings of its own that differ from how it came.
bool changed(Map<String, Object?> settings, Camera c) {
  final t = Tweak.of(settings, c.id);
  final came = Version.all(settings).where((v) => v.id == c.id).firstOrNull?.tweak ?? const <String, Object?>{};
  return Tweak.names.keys.any((k) => t.at(k) != ((came[k] as num?) ?? 1));
}
