import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import 'painter.dart';

/// Bodies as finished pictures. Each is drawn once for a size, a few at a time, and kept until newer ones need the room. So a shelf with 88 of them only copies pixels while it scrolls.
class BodyCache {
  BodyCache({this.room = 48 << 20});

  static final shared = BodyCache();

  /// How many bytes may be kept.
  final int room;

  final _done = <_Key, ui.Image>{};
  final _asked = <_Key, List<_Ask>>{};

  /// How many are on their way through the graphics card. It takes its time between two frames, so waiting for each
  /// before the next one starts would let a whole shelf come in slowly.
  static const _lanes = 6;
  int _busy = 0;
  int _bytes = 0;

  /// How often a body was really drawn.
  int drawn = 0;
  int get bytes => _bytes;
  int get length => _done.length;

  static int _size(ui.Image i) => i.width * i.height * 4;

  /// A copy of the picture when it is ready. Who takes it disposes it.
  ui.Image? ready(BodySketch s, int width, {BodyLayer layer = BodyLayer.all}) {
    final key = (s, width, layer), i = _done.remove(key);
    if (i == null) return null;
    // Used last, thrown away last.
    _done[key] = i;
    return i.clone();
  }

  /// Draws it, or waits for the one who does. Null when nobody [wants] it any more.
  Future<ui.Image?> draw(BodySketch s, int width, {BodyLayer layer = BodyLayer.all, bool Function()? wants}) async {
    final there = ready(s, width, layer: layer);
    if (there != null) return there;
    final key = (s, width, layer), wait = Completer<ui.Image?>();
    (_asked[key] ??= []).add((wait, wants ?? () => true));
    if (_busy < _lanes) unawaited(_work());
    return wait.future;
  }

  final _drawing = <_Key>{};

  Future<void> _work() async {
    _busy++;
    // Let the frame go first, a drawing can take a few milliseconds.
    await Future<void>.delayed(Duration.zero);
    for (;;) {
      final key = _asked.keys.where((k) => !_drawing.contains(k)).firstOrNull;
      if (key == null) break;
      // Whoever has scrolled away in the meantime costs nothing.
      if (!_asked[key]!.any((a) => a.$2())) {
        _answer(key, null);
        continue;
      }
      _drawing.add(key);
      ui.Image? image;
      try {
        image = await _draw(key);
      } finally {
        _drawing.remove(key);
        if (image != null) _keep(key, image);
        _answer(key, image);
        if (image == null) _busy--;
      }
    }
    _busy--;
  }

  void _keep(_Key key, ui.Image image) {
    _bytes += _size(image);
    _done[key] = image;
    while (_bytes > room && _done.length > 1) {
      final old = _done.remove(_done.keys.first)!;
      _bytes -= _size(old);
      old.dispose();
    }
  }

  void _answer(_Key key, ui.Image? image) {
    for (final (answer, wants) in _asked.remove(key)!) {
      answer.complete(wants() ? image?.clone() : null);
    }
  }

  Future<ui.Image> _draw(_Key key) async {
    final (s, width, layer) = key;
    drawn++;
    final size = Size(width.toDouble(), (width * s.side.size.height / s.side.size.width).ceilToDouble());
    final rec = ui.PictureRecorder();
    final unit = width / s.side.size.width, plan = BodyPlan(s, px: unit);
    plan
      ..paint(ui.Canvas(rec)..scale(unit), const BodyState(), layer)
      ..dispose();
    final p = rec.endRecording();
    try {
      return await p.toImage(size.width.toInt(), size.height.toInt());
    } finally {
      p.dispose();
    }
  }

  /// Forgets everything, for example when the system runs out of memory.
  void clear() {
    for (final i in _done.values) {
      i.dispose();
    }
    _done.clear();
    _bytes = 0;
  }
}

/// A camera from the front as a PNG, for menus and widgets of the system.
Future<Uint8List?> bodyPng(Camera camera, int width) async {
  final image = await BodyCache.shared.draw(BodySketch.of(camera, BodySide.front), width);
  try {
    final data = await image?.toByteData(format: ui.ImageByteFormat.png);
    return data == null ? null : Uint8List.sublistView(data);
  } finally {
    image?.dispose();
  }
}

typedef _Key = (BodySketch, int, BodyLayer);
typedef _Ask = (Completer<ui.Image?>, bool Function());

/// A camera from the front, [size] wide and three quarters of it high. A body larger than [direct] is painted onto the
/// page at once, because an empty place that large would be seen, and becomes a picture as soon as there is one.
class BodyPicture extends StatefulWidget {
  const BodyPicture(this.camera, {super.key, required this.size, this.side = BodySide.front, this.cache});

  final Camera camera;
  final double size;
  final BodySide side;
  final BodyCache? cache;

  static const direct = 320.0;

  @override
  State<BodyPicture> createState() => _BodyPictureState();
}

class _BodyPictureState extends State<BodyPicture> {
  BodySketch? _sketch;
  int _width = 0;
  ui.Image? _image;
  bool _late = false;

  BodyCache get _cache => widget.cache ?? BodyCache.shared;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _look();
  }

  @override
  void didUpdateWidget(BodyPicture old) {
    super.didUpdateWidget(old);
    _look();
  }

  void _look() {
    final sketch = BodySketch.of(widget.camera, widget.side);
    final width = (widget.size * MediaQuery.devicePixelRatioOf(context)).ceil();
    if (width <= 0 || (sketch == _sketch && width == _width)) return;
    _sketch = sketch;
    _width = width;
    final there = _cache.ready(sketch, width);
    if (there != null) return _show(there, late: false);
    unawaited(
      _cache.draw(sketch, width, wants: () => mounted && _sketch == sketch && _width == width).then((i) {
        if (i != null) setState(() => _show(i, late: _image == null));
      }),
    );
  }

  void _show(ui.Image i, {required bool late}) {
    _image?.dispose();
    _image = i;
    _late = late;
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.side.size, w = widget.size;
    final box = Size(w, w * s.height / s.width);
    if (_image == null && w > BodyPicture.direct) {
      return RepaintBoundary(
        child: CustomPaint(
          size: box,
          painter: BodyPainter(
            BodySketch.of(widget.camera, widget.side),
            ratio: MediaQuery.devicePixelRatioOf(context),
          ),
        ),
      );
    }
    final picture = RawImage(
      image: _image,
      width: box.width,
      height: box.height,
      fit: BoxFit.contain,
      // While it grows into another size the picture of the old one is stretched.
      filterQuality: FilterQuality.medium,
    );
    if (w > BodyPicture.direct) return picture;
    if (_image == null || !_late) return SizedBox.fromSize(size: box, child: _image == null ? null : picture);
    return TweenAnimationBuilder(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: context.yfCalm ? 120 : 180),
      builder: (_, v, child) => Opacity(opacity: v, child: child),
      child: picture,
    );
  }
}

/// The back of a camera with the live picture as [child] in its window. The still part is one image, so only the parts
/// that move and the live picture are drawn for a frame.
class BodyBack extends StatefulWidget {
  const BodyBack(this.camera, {super.key, this.state = const BodyState(), this.child, this.cache});

  final Camera camera;
  final BodyState state;
  final Widget? child;
  final BodyCache? cache;

  @override
  State<BodyBack> createState() => _BodyBackState();
}

class _BodyBackState extends State<BodyBack> {
  BodySketch? _sketch;
  int _width = 0;
  ui.Image? _image;

  void _look(BodySketch s, int width) {
    if (s == _sketch && width == _width) return;
    _sketch = s;
    _width = width;
    _image?.dispose();
    final cache = widget.cache ?? BodyCache.shared;
    _image = cache.ready(s, width, layer: BodyLayer.still);
    if (_image != null) return;
    unawaited(
      cache.draw(s, width, layer: BodyLayer.still, wants: () => mounted && _sketch == s && _width == width).then((i) {
        if (i != null) setState(() => _image = i);
      }),
    );
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      final s = BodySketch.of(widget.camera, BodySide.back), ratio = MediaQuery.devicePixelRatioOf(context);
      final whole = applyBoxFit(BoxFit.contain, s.side.size, room.biggest).destination;
      if (whole.isEmpty) return const SizedBox();
      final unit = whole.width / s.side.size.width, layout = BodyPainter.layoutOf(s), p = layout.picture;
      _look(s, (whole.width * ratio).ceil());
      return Center(
        child: SizedBox.fromSize(
          size: whole,
          child: Stack(
            children: [
              Positioned.fill(
                child: _image == null
                    ? CustomPaint(
                        painter: BodyPainter(s, ratio: ratio, layer: BodyLayer.still),
                      )
                    : RawImage(image: _image, fit: BoxFit.fill),
              ),
              if (widget.child != null)
                Positioned(
                  left: p.left * unit,
                  top: p.top * unit,
                  width: p.width * unit,
                  height: p.height * unit,
                  child: ClipRRect(borderRadius: BorderRadius.circular(layout.round * unit), child: widget.child),
                ),
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: BodyPainter(s, state: widget.state, ratio: ratio, layer: BodyLayer.moving),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
