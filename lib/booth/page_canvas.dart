import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/page.dart' as rust;
import '../core/log.dart';
import '../core/look/paper_view.dart' show imageOf;
import '../core/moving.dart';
import '../core/paper.dart';
import '../core/rust.dart';
import '../core/shots.dart';
import 'page_doc.dart';
import 'window.dart';

/// The photos of a page in a size for the screen. A photo that is shown already is not opened again.
class PagePhotos extends ChangeNotifier {
  PagePhotos({this.folder});

  /// The folder of the page, once it has one.
  String? folder;
  Map<String, Shot> _shots = const {};
  final _made = <String, ui.Image>{};
  final _wide = <String, int>{};
  final _asked = <String>{};
  bool _over = false;

  /// The file that stands for the photo of a cell.
  String? pathOf(Part cell) {
    if (cell['view'] ?? cell['files'] case final Object v) {
      final name = v is List ? (v.isEmpty ? null : v.first) : v;
      if (name is String && folder != null) return p.join(folder!, name);
    }
    final shot = _shots[cell['shot']];
    // Of a shot that moves, the part that all its views have.
    return shot == null ? null : (shot.moves && shot.seen > 0 ? shot.movingPath : shot.viewPath);
  }

  ui.Image? of(Part cell) => _made[pathOf(cell)];

  /// Opens what the cells need, `sharp` pixels on the longer side of a page that is seen whole.
  void want(PageDoc d, Iterable<Shot> shots, double sharp) {
    _shots = {for (final s in shots) s.id: s};
    final seen = <String>{};
    for (final c in d.cells) {
      final path = pathOf(c);
      if (path == null) continue;
      seen.add(path);
      final at = placeOf(c);
      final need = max(at.width, at.height) * sharp * max(1.0, c.number('zoom', 1)) * 1.3;
      // In steps, so that a zoom does not open it for each move of the finger.
      final wide = (1 << (log(max(need, 160)) / ln2).ceil()).clamp(256, 1600);
      if ((_wide[path] ?? 0) >= wide || !_asked.add('$path $wide')) continue;
      unawaited(_open(path, wide));
    }
    final gone = _made.keys.where((k) => !seen.contains(k)).toList();
    // A few stay, for the way back.
    for (final k in gone.take(max(0, gone.length - 6))) {
      _made.remove(k)?.dispose();
      _wide.remove(k);
      _asked.removeWhere((a) => a.startsWith('$k '));
    }
  }

  Future<void> _open(String path, int wide) async {
    try {
      final data = await ui.ImmutableBuffer.fromUint8List(await File(path).readAsBytes());
      final about = await ui.ImageDescriptor.encoded(data);
      final lying = about.width >= about.height;
      final codec = await about.instantiateCodec(
        targetWidth: lying ? min(wide, about.width) : null,
        targetHeight: lying ? null : min(wide, about.height),
      );
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      if (_over || (_wide[path] ?? 0) >= wide) return image.dispose();
      _made[path]?.dispose();
      _made[path] = image;
      _wide[path] = wide;
      notifyListeners();
    } on Object catch (e) {
      Log.say('page photo', e);
    }
  }

  @override
  void dispose() {
    _over = true;
    for (final i in _made.values) {
      i.dispose();
    }
    super.dispose();
  }
}

/// A page as it will be printed. The engine draws the ground and what lies on the photos, Flutter the photos, so that
/// they follow a finger.
class PageCanvas extends StatefulWidget {
  const PageCanvas({
    super.key,
    required this.doc,
    required this.photos,
    required this.shots,
    this.chosen,
    this.ink,
    this.plus = true,
  });
  final PageDoc doc;
  final PagePhotos photos;
  final Iterable<Shot> shots;

  /// What is chosen, for a line around it.
  final Mark? chosen;

  /// The line that a pen is writing right now.
  final Part? ink;

  /// Empty windows ask for a photo.
  final bool plus;

  @override
  State<PageCanvas> createState() => _PageCanvasState();
}

/// Something on the page: a photo, words or a sticker.
@immutable
class Mark {
  const Mark(this.list, this.at);
  const Mark.cell(this.at) : list = 'cells';
  final String list;
  final int at;

  @override
  bool operator ==(Object other) => other is Mark && other.list == list && other.at == at;
  @override
  int get hashCode => Object.hash(list, at);
}

class _PageCanvasState extends State<PageCanvas> {
  late final _ground = _Sheet(this, over: false);
  late final _over = _Sheet(this, over: true);

  void changed() => setState(() {});

  @override
  void dispose() {
    _ground.dispose();
    _over.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final d = widget.doc;
      final size = box.biggest;
      final sharp = MediaQuery.devicePixelRatioOf(context);
      final wide = (size.width * sharp).round().clamp(16, 1440);
      widget.photos.want(d, widget.shots, size.longestSide * sharp);
      _ground.want(d, widget.photos, wide);
      _over.want(d, widget.photos, wide);
      return RepaintBoundary(
        child: CustomPaint(
          size: size,
          painter: PagePainter(
            d,
            widget.photos,
            ground: _ground.image,
            over: _over.image,
            chosen: widget.chosen,
            line: context.yf.accent,
            ink: widget.ink,
            plus: widget.plus,
          ),
        ),
      );
    },
  );
}

/// One layer of the engine. Only the newest wish is made, and the last picture stays until then.
class _Sheet {
  _Sheet(this.state, {required this.over});
  final _PageCanvasState state;
  final bool over;
  ui.Image? image;
  String _made = '';
  (String, String, int)? _next;
  bool _busy = false;

  void want(PageDoc d, PagePhotos photos, int wide) {
    final cells = d.cells;
    final blur = d.ground['blur'] as int?;
    final part = <String, Object?>{
      'ratio': d.ratio,
      'seed': d.seed,
      if (!over) ...{'ground': d.ground, 'films': d.films},
      if (over) ...{'words': d.words, 'stickers': d.stickers, 'strokes': d.strokes},
      'cells': [
        for (final (i, c) in cells.indexed)
          if (over && c['tape'] == true)
            windowOf(c)
          else if (!over && i == blur)
            {
              'files': [?_name(photos.pathOf(c))],
            }
          else
            const <String, Object?>{},
      ],
    };
    final json = jsonEncode(part);
    final folder = blur != null && blur < cells.length ? p.dirname(photos.pathOf(cells[blur]) ?? '') : '';
    if ('$json$folder$wide' == _made) {
      _next = null;
      return;
    }
    _next = (json, folder, wide);
    unawaited(_work());
  }

  static String? _name(String? path) => path == null ? null : p.basename(path);

  Future<void> _work() async {
    if (_busy) return;
    _busy = true;
    // Not while the page is being built.
    await Future<void>.delayed(Duration.zero);
    try {
      while (_next != null && state.mounted) {
        final (json, folder, wide) = _next!;
        _next = null;
        final key = '$json$folder$wide';
        if (key == _made) continue;
        _made = key;
        await Rust.ready();
        final small = await rust.pagePart(page: json, folder: folder, over: over, wide: wide);
        final now = await imageOf(small);
        if (!state.mounted) return now.dispose();
        final old = image;
        image = now;
        state.changed();
        // The painter may still hold it in this frame.
        WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
      }
    } on Object catch (e) {
      Log.say('page', e);
    } finally {
      _busy = false;
    }
  }

  void dispose() => image?.dispose();
}

class PagePainter extends CustomPainter {
  PagePainter(this.doc, this.photos, {this.ground, this.over, this.chosen, this.line, this.ink, this.plus = true})
    : super(repaint: photos);
  final PageDoc doc;
  final PagePhotos photos;
  final ui.Image? ground;
  final ui.Image? over;
  final Mark? chosen;
  final Color? line;
  final Part? ink;
  final bool plus;

  static void _sheet(Canvas canvas, Size size, ui.Image i) => canvas.drawImageRect(
    i,
    Offset.zero & Size(i.width.toDouble(), i.height.toDouble()),
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.medium,
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    if (ground case final g?) {
      _sheet(canvas, size, g);
    } else {
      canvas.drawRect(Offset.zero & size, Paint()..color = Paper.read(doc.ground['colour'] as String? ?? '#f6f5f1'));
    }
    for (final c in doc.cells) {
      _cell(canvas, size, c);
    }
    if (over case final o?) _sheet(canvas, size, o);
    if (ink case final i?) {
      final n = [...(i['points']! as List).cast<double>()];
      final path = Path()..moveTo(n[0] * size.width, n[1] * size.height);
      for (var k = 0; k + 1 < n.length; k += 2) {
        path.lineTo(n[k] * size.width, n[k + 1] * size.height);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = Paper.read(i['ink']! as String)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = i.number('wide') * size.width,
      );
    }
    canvas.restore();
    _chosen(canvas, size);
  }

  void _cell(Canvas canvas, Size size, Part c) {
    final w = Window(c, size);
    canvas.save();
    if (w.turn != 0) {
      canvas
        ..translate(w.box.center.dx, w.box.center.dy)
        ..rotate(w.turn)
        ..translate(-w.box.center.dx, -w.box.center.dy);
    }
    final dark = c.number('shadow').clamp(0.0, 1.0);
    if (dark > 0) {
      for (final (dy, sigma, a) in const [(0.0022, 0.0028, 0.30), (0.0070, 0.0100, 0.26)]) {
        final off = turnedBy(Offset(dy * 0.4, dy) * size.width, -w.turn);
        canvas.drawPath(
          (w.paper ?? w.path).shift(off),
          Paint()
            ..color = Paper.black.withValues(alpha: a * dark)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma * size.width),
        );
      }
    }
    if (w.paper case final paper?) canvas.drawPath(paper, Paint()..color = Paper.read(c['edge']! as String));
    final image = photos.of(c);
    if (image == null) {
      canvas.drawPath(w.path, Paint()..color = Paper.grey.withValues(alpha: 0.22));
      if (plus && !hasPhoto(c)) _plus(canvas, w.inner);
    } else {
      final own = Size(image.width.toDouble(), image.height.toDouble());
      canvas
        ..clipPath(w.path)
        ..drawImageRect(image, Offset.zero & own, w.photo(own), Paint()..filterQuality = FilterQuality.medium);
    }
    canvas.restore();
  }

  /// A photo goes here.
  void _plus(Canvas canvas, Rect r) {
    final k = min(r.shortestSide * 0.16, 14.0);
    final pen = Paint()
      ..color = Paper.grey
      ..strokeWidth = max(1.5, k * 0.16)
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(r.center - Offset(k, 0), r.center + Offset(k, 0), pen)
      ..drawLine(r.center - Offset(0, k), r.center + Offset(0, k), pen);
  }

  void _chosen(Canvas canvas, Size size) {
    final m = chosen;
    if (m == null || line == null) return;
    final Path path;
    final Offset middle;
    final double turn;
    if (m.list == 'cells') {
      if (m.at >= doc.cells.length) return;
      final w = Window(doc.cells[m.at], size);
      (path, middle, turn) = (w.paper ?? w.path, w.box.center, w.turn);
    } else {
      final r = boxOf(doc, m, size);
      if (r == null) return;
      (path, middle, turn) = (
        Path()..addRRect(RRect.fromRectAndRadius(r.$1, const Radius.circular(8))),
        r.$1.center,
        r.$2,
      );
    }
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..rotate(turn)
      ..translate(-middle.dx, -middle.dy)
      ..drawPath(
        path,
        Paint()
          ..color = Paper.white.withValues(alpha: 0.9)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5,
      )
      ..drawPath(
        path,
        Paint()
          ..color = line!
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(PagePainter old) =>
      old.doc != doc || old.ground != ground || old.over != over || old.chosen != chosen || old.ink != ink;
}

/// About where words or a sticker are, and how they are turned. The letters are measured by the engine only, so this
/// takes their usual width.
(Rect, double)? boxOf(PageDoc d, Mark m, Size size) {
  final all = m.list == 'words' ? d.words : d.stickers;
  if (m.at < 0 || m.at >= all.length) return null;
  final t = all[m.at];
  final (x, y) = pairOf(t, 'at', (0.5, m.list == 'words' ? 0.9 : 0.5));
  final middle = Offset(x * size.width, y * size.height);
  if (m.list == 'stickers') {
    final s = t.number('size', 0.16) * size.width;
    return (Rect.fromCenter(center: middle, width: s * 1.05, height: s * 1.05), t.number('angle') * pi / 180);
  }
  final lines = '${t['text'] ?? ''}'.split('\n');
  final high = t.number('size', 0.08) * size.width;
  final each = switch (t['font']) {
    'plain' => 0.45,
    'bold' => 0.47,
    _ => 0.40,
  };
  final wide = max(24.0, lines.map((l) => l.length).reduce(max) * each * high) + high * 0.4;
  final left = switch (t['align']) {
    'left' => middle.dx,
    'right' => middle.dx - wide,
    _ => middle.dx - wide / 2,
  };
  return (
    Rect.fromLTWH(left, middle.dy - high * lines.length * 0.55, wide, high * lines.length * 1.1),
    t.number('turn') * pi / 180,
  );
}
