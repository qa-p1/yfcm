import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../bridge/api/frame.dart' as rust;
import '../bridge/api/photo.dart' as rust show Small;
import '../log.dart';
import '../rust.dart';
import 'extras.dart';

/// A picture of the engine for the screen. Its colours are already multiplied, as Flutter wants them.
Future<ui.Image> imageOf(rust.Small s) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(s.rgba, s.wide, s.high, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// A picture in its frame, drawn by the same code as the finished photo. The paper lies on top and is open where the
/// picture is, so the picture can be the live one. While a new paper is made, the last one stays.
class PaperView extends StatefulWidget {
  const PaperView({
    super.key,
    required this.frame,
    required this.ratio,
    required this.picture,
    this.seed = 1,
    this.own,
    this.over,
    this.camera = 'yfcm',
    this.taken,
  });

  /// The frame as it stands in a recipe, or null for the picture alone.
  final Part? frame;

  /// Width to height of the picture.
  final double ratio;
  final int seed;

  /// What a data line and a mount say. Now, when nothing is given.
  final String camera;
  final DateTime? taken;

  /// Built once for each place that the frame has for a picture. It fills its place, and what does not fit is cut off.
  final WidgetBuilder picture;

  /// Shape of what [picture] builds, when it is not [ratio].
  final double? own;

  /// Lies on the whole of it, paper and picture.
  final Widget? over;

  @override
  State<PaperView> createState() => _PaperViewState();
}

class _PaperViewState extends State<PaperView> {
  rust.FrameShape? _shape;
  ui.Image? _paper;
  String _made = '';
  bool _busy = false;
  int _wide = 0;

  String get _wanted => '${jsonEncode(widget.frame)} ${widget.ratio} ${widget.seed} $_wide';

  Part _whole(Part f) => Extras.framed(f, taken: widget.taken ?? DateTime.now(), camera: widget.camera);

  Future<void> _make() async {
    if (_busy || _wide == 0) return;
    _busy = true;
    try {
      while (mounted && _made != _wanted) {
        final now = _wanted;
        final f = widget.frame;
        rust.FrameShape? shape;
        ui.Image? paper;
        if (f != null) {
          await Rust.ready();
          final recipe = jsonEncode({'version': 2, 'camera': '-', 'seed': widget.seed, 'frame': _whole(f)});
          shape = await rust.frameShape(recipe: recipe, ratio: widget.ratio);
          final small = await rust.framePaper(recipe: recipe, ratio: widget.ratio, wide: _wide);
          if (small != null) paper = await imageOf(small);
        }
        if (!mounted) {
          paper?.dispose();
          return;
        }
        final old = _paper;
        setState(() {
          _shape = shape;
          _paper = paper;
          _made = now;
        });
        old?.dispose();
      }
    } on Object catch (e) {
      Log.say('paper', e);
      _made = _wanted;
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _paper?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final ratio = _shape?.ratio ?? widget.ratio;
      final size = applyBoxFit(BoxFit.contain, Size(ratio, 1), box.biggest).destination;
      final wide = (size.width * MediaQuery.devicePixelRatioOf(context)).round().clamp(16, 1400);
      // A few pixels more or less are not worth a new one.
      if ((wide - _wide).abs() > _wide ~/ 20) _wide = wide;
      if (_made != _wanted) WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_make()));
      final holes = _shape?.holes ?? const [rust.Hole(left: 0, top: 0, wide: 1, high: 1)];
      Rect at(rust.Hole h) =>
          Rect.fromLTWH(h.left * size.width, h.top * size.height, h.wide * size.width, h.high * size.height);
      Widget filled(BuildContext context) {
        final own = widget.own;
        if (own == null || (own - widget.ratio).abs() < 0.002) return widget.picture(context);
        return ClipRect(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(width: 100 * own, height: 100, child: widget.picture(context)),
          ),
        );
      }

      return Center(
        child: SizedBox.fromSize(
          size: size,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              if (_paper != null && widget.frame?['fill'] == 'blur')
                // Larger than the paper, because the rim of a blur is half see-through.
                Positioned.fromRect(
                  rect: (Offset.zero & size).inflate(size.width / 8),
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: size.width / 24, sigmaY: size.width / 24),
                    child: FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox.fromSize(
                        size: Size(size.width, size.width / widget.ratio),
                        child: filled(context),
                      ),
                    ),
                  ),
                ),
              // Half a pixel more on each side, so that no gap is seen between the picture and its paper.
              for (final h in holes) Positioned.fromRect(rect: at(h).inflate(0.5), child: filled(context)),
              if (_paper != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RawImage(image: _paper, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                  ),
                ),
              if (widget.over case final over?) Positioned.fill(child: over),
            ],
          ),
        ),
      );
    },
  );
}

/// One sticker of the drawn set.
class StickerView extends StatefulWidget {
  const StickerView(this.name, {super.key, this.size = 52});
  final String name;
  final double size;

  static final _made = <String, ui.Image>{};

  @override
  State<StickerView> createState() => _StickerViewState();
}

class _StickerViewState extends State<StickerView> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!StickerView._made.containsKey(widget.name)) unawaited(_make(MediaQuery.devicePixelRatioOf(context)));
  }

  Future<void> _make(double sharp) async {
    try {
      await Rust.ready();
      final s = await rust.sticker(name: widget.name, side: (widget.size * sharp).round());
      if (s != null) StickerView._made[widget.name] = await imageOf(s);
      if (mounted) setState(() {});
    } on Object catch (e) {
      Log.say('sticker', e);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.size,
    child: RawImage(image: StickerView._made[widget.name], fit: BoxFit.contain, filterQuality: FilterQuality.medium),
  );
}
