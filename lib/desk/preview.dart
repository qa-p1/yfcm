import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/photo.dart' as rust;
import '../core/log.dart';
import '../core/look/paper_view.dart' show imageOf;
import '../core/rust.dart';
import '../core/widgets/glass.dart';

/// A photo as the engine develops it. While a finger moves a slider the old one stays, and only the newest wish is made.
class Developed extends StatefulWidget {
  const Developed(this.wish, {super.key, this.fit = BoxFit.contain, this.quality = FilterQuality.medium});

  /// Null while it is not known yet what is wanted.
  final rust.Develop? wish;
  final BoxFit fit;
  final FilterQuality quality;

  @override
  State<Developed> createState() => _DevelopedState();
}

class _DevelopedState extends State<Developed> {
  /// One after the other for all of them, because the card draws only one at a time anyway.
  static Future<void> _line = Future.value();

  ui.Image? _image;
  bool _wrong = false;
  bool _busy = false;
  rust.Develop? _made;

  @override
  void initState() {
    super.initState();
    _go();
  }

  @override
  void didUpdateWidget(Developed old) {
    super.didUpdateWidget(old);
    _go();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  void _go() {
    if (_busy || widget.wish == null || widget.wish == _made) return;
    _busy = true;
    _line = _line.then((_) => _make());
  }

  Future<void> _make() async {
    // What is wanted now, not what was wanted when this was put into the line.
    final wish = mounted ? widget.wish : null;
    try {
      if (wish == null) return;
      await Rust.ready();
      // The first one comes small and at once, then as sharp as it is wanted.
      if (_image == null && wish.longest > 800) await _show(wish, 420);
      await _show(wish, wish.longest);
    } on Object catch (e) {
      Log.say('preview', e);
      if (mounted) setState(() => _wrong = true);
    } finally {
      _made = wish;
      _busy = false;
      if (mounted) scheduleMicrotask(_go);
    }
  }

  Future<void> _show(rust.Develop d, int longest) async {
    final small = rust.Develop(
      from: d.from,
      recipe: d.recipe,
      shape: d.shape,
      mirror: d.mirror,
      zoom: d.zoom,
      longest: longest,
    );
    final image = await imageOf(await rust.developSmall(d: small));
    if (!mounted) return image.dispose();
    setState(() {
      _image?.dispose();
      _image = image;
      _wrong = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.yf;
    return AnimatedSwitcher(
      duration: pace(context, 180),
      child: _wrong
          ? Center(
              child: Icon(Ph.imageBroken, size: 32, color: c.inkFaint, semanticLabel: 'This photo cannot be opened'),
            )
          : _image == null
          ? Center(
              child: Icon(Ph.hourglassMedium, size: 24, color: c.inkFaint, semanticLabel: 'Being developed'),
            )
          : RawImage(image: _image, fit: widget.fit, filterQuality: widget.quality, key: const ValueKey('picture')),
    );
  }
}

/// The small picture of a file as it is. What Flutter cannot open, the engine opens.
class FileThumb extends StatelessWidget {
  const FileThumb(this.path, {super.key, this.size = 160});
  final String path;
  final double size;

  static const _easy = {'.jpg', '.jpeg', '.png', '.webp'};
  static const _plain = '{"version":2,"camera":"","p":{},"seed":1}';

  @override
  Widget build(BuildContext context) => _easy.contains(p.extension(path).toLowerCase())
      ? Image.file(
          File(path),
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          excludeFromSemantics: true,
          errorBuilder: (context, _, _) => Icon(Ph.imageBroken, size: 22, color: context.yf.inkFaint),
        )
      : Developed(
          rust.Develop(from: path, recipe: _plain, shape: 0, mirror: false, zoom: 1, longest: size.round() * 2),
          fit: BoxFit.cover,
        );
}
