import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/page.dart' as rust;
import '../core/bridge/api/photo.dart' as rust;
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/files/places.dart';
import '../core/files/share.dart';
import '../core/look/pieces.dart';
import '../core/moving.dart';
import '../core/paper.dart';
import '../core/rust.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';
import 'pages.dart';
import 'printing.dart';

const printPaper = Setting('printPaper', 'photo');
const printCuts = Setting('printCuts', true);
const printFill = Setting('printFill', true);

/// Photos on real paper: which paper, how large, how often, and where to cut.
class PaperPage extends ConsumerStatefulWidget {
  const PaperPage({super.key, required this.ids});
  final List<String> ids;

  @override
  ConsumerState<PaperPage> createState() => _PaperPageState();
}

class _PaperPageState extends ConsumerState<PaperPage> {
  PrintSize? _size;
  int _copies = 1;
  double _border = 0;
  bool _busy = false;
  (double, double)? _own;

  List<Shot> get _shots => [for (final id in widget.ids) ?ref.read(shotsProvider).where((s) => s.id == id).firstOrNull];

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  /// A strip knows its size, and two of them make a paper full.
  Future<void> _look() async {
    final s = _shots;
    if (s.length != 1 || !s.single.isPage) return;
    try {
      final mm = (await Pages.open(s.single)).made['mm'] as List?;
      if (mm == null || !mounted) return;
      setState(() {
        _own = ((mm[0] as num).toDouble(), (mm[1] as num).toDouble());
        _size = PrintSize.own;
        if (_own!.$1 <= 50) _copies = 2;
        // The usual paper, or the first one that a long strip fits on.
        final (w, h) = _own!;
        bool fits(PrintPaper p) => many(p, w, h) > 0;
        if (!fits(_paper)) _other = PrintPaper.values.where(fits).firstOrNull;
      });
    } on Object {
      // Then it is printed like a photo.
    }
  }

  /// Another paper than the usual one, for this time.
  PrintPaper? _other;

  PrintPaper get _paper =>
      _other ?? PrintPaper.values.asNameMap()[ref.read(settingsProvider).pick(printPaper)] ?? PrintPaper.photo;
  PrintSize get _now => _size ?? PrintSize.whole;

  List<rust.PrintSheet> _sheets(List<PrintFile> files) => layOut(
    files,
    paper: _paper,
    size: _now,
    own: _own,
    copies: _copies,
    border: _border,
    fill: ref.read(settingsProvider).pick(printFill),
    cuts: ref.read(settingsProvider).pick(printCuts),
  );

  /// The full photos as a PDF.
  Future<(File, rust.PrintSheet)> _make() async {
    final cache = Directory(p.join(ref.read(placesProvider).cache.path, 'print'));
    await cache.create(recursive: true);
    final files = <PrintFile>[];
    for (final s in _shots) {
      if (s.moves) {
        // Paper stands still.
        await Rust.ready();
        await readyPage(s);
        final to = p.join(cache.path, '${s.id}-${s.seen}.jpg');
        await rust.develop(d: developOf(s, await s.recipe()), to: to, quality: 95);
        files.add((path: to, ratio: s.ratio));
      } else {
        files.add((path: (await ref.read(darkroomProvider.notifier).finished(s)).path, ratio: s.ratio));
      }
    }
    final sheets = _sheets(files);
    final to = File(p.join(cache.path, 'yfcm-${_shots.first.id}.pdf'));
    await Rust.ready();
    await rust.printPdf(sheets: sheets, title: 'yfcm', to: to.path);
    return (to, sheets.first);
  }

  Future<void> _go(Future<void> Function(File pdf, rust.PrintSheet sheet) then) async {
    setState(() => _busy = true);
    try {
      final (pdf, sheet) = await _make();
      await then(pdf, sheet);
    } on Object catch (e) {
      final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.printFailed, e).trouble;
      if (mounted) showYfToast(context, '${t.what} ${t.out}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _print() => unawaited(_go((pdf, s) => ref.read(printerProvider)(pdf, 'yfcm', wide: s.wide, high: s.high)));

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(shotsProvider)
      ..watch(settingsProvider);
    final c = context.yf;
    final shots = _shots;
    final sheets = _sheets([for (final s in shots) (path: s.viewPath, ratio: s.ratio)]);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): context.pop,
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): _print,
        const SingleActivator(LogicalKeyboardKey.keyP, meta: true): _print,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: c.bg,
          body: SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth > box.maxHeight && box.maxWidth > 700;
                final paper = _papers(context, sheets);
                final tools = _tools(context);
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                      child: Row(
                        spacing: 12,
                        children: [
                          GlassButton(icon: Ph.x, label: 'Close', size: 44, onTap: context.pop),
                          Expanded(
                            child: YfText('Print', style: YfType.heading.copyWith(color: c.ink)),
                          ),
                          GlassButton(
                            icon: Ph.export,
                            label: 'Share the PDF',
                            size: 44,
                            onTap: _busy ? null : () => unawaited(_go((pdf, _) => shareFiles([pdf.path]))),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: wide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: paper),
                                SizedBox(width: 380, child: tools),
                              ],
                            )
                          : Column(
                              children: [
                                Expanded(flex: 10, child: paper),
                                Expanded(flex: 12, child: tools),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _papers(BuildContext context, List<rust.PrintSheet> sheets) {
    final c = context.yf;
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            itemCount: max(1, sheets.length),
            itemBuilder: (context, i) => i >= sheets.length
                ? const SizedBox()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: sheets[i].wide / sheets[i].high,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Paper.white,
                            boxShadow: [
                              BoxShadow(
                                color: c.ink.withValues(alpha: 0.2),
                                blurRadius: 22,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Semantics(
                            image: true,
                            label: YfWords.of(
                              'Paper ${i + 1} of ${sheets.length}, ${_photos(sheets[i].photos.length)}',
                            ),
                            child: _SheetView(sheets[i]),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: YfText(
            '${sheets.length == 1 ? '1 paper' : '${sheets.length} papers, pull for the next'}, ${_paper.word}${_smaller ? ', made smaller to fit' : ''}',
            style: YfType.caption.copyWith(color: c.inkSoft),
          ),
        ),
      ],
    );
  }

  /// The size that is chosen is larger than the paper.
  bool get _smaller {
    final (w, h) = _now == PrintSize.own ? _own ?? (0.0, 0.0) : (_now.wide, _now.high);
    return w > 0 && many(_paper, w, h) == 0;
  }

  static String _photos(int n) => n == 1 ? 'one photo' : '$n photos';

  Widget _tools(BuildContext context) {
    final c = context.yf;
    final below = MediaQuery.paddingOf(context).bottom;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              children: [
                Named(
                  label: 'Paper',
                  child: Chips<PrintPaper>(
                    label: 'Paper',
                    values: {for (final p in PrintPaper.values) p: p.word},
                    selected: _paper,
                    onTap: (p) => setState(() {
                      _other = null;
                      ref.remember(printPaper, p.name);
                    }),
                  ),
                ),
                Named(
                  label: 'Size of the photos',
                  child: Chips<PrintSize>(
                    label: 'Size',
                    values: {
                      if (_own != null) PrintSize.own: PrintSize.own.word,
                      for (final s in PrintSize.values)
                        if (s != PrintSize.own) s: s.word,
                    },
                    selected: _now,
                    onTap: (s) => setState(() => _size = s),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: YfText(
                        widget.ids.length == 1 ? 'Copies' : 'Copies of each',
                        style: YfType.strong.copyWith(color: c.ink),
                      ),
                    ),
                    GlassButton(
                      icon: Ph.minus,
                      label: 'One less',
                      size: 44,
                      onTap: _copies > 1 ? () => setState(() => _copies--) : null,
                    ),
                    Semantics(
                      liveRegion: true,
                      child: SizedBox(
                        width: 48,
                        child: YfText(
                          '$_copies',
                          textAlign: TextAlign.center,
                          style: YfType.number.copyWith(color: c.ink),
                        ),
                      ),
                    ),
                    GlassButton(
                      icon: Ph.plus,
                      label: 'One more',
                      size: 44,
                      onTap: _copies < 50 ? () => setState(() => _copies++) : null,
                    ),
                  ],
                ),
                Rail(
                  label: 'White border',
                  value: _border,
                  max: 15,
                  says: (v) => '${v.round()} mm',
                  onChanged: (v) => setState(() => _border = v.roundToDouble()),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    SwitchChip('Fill its place', on: ref.setting(printFill), onTap: (o) => ref.remember(printFill, o)),
                    // Whole papers have nothing to cut.
                    if (_now != PrintSize.whole)
                      SwitchChip(
                        'Lines to cut along',
                        on: ref.setting(printCuts),
                        onTap: (o) => ref.remember(printCuts, o),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 6, 16, 14 + below),
            child: YfPrimaryButton(
              label: 'Print',
              icon: Ph.printer,
              busy: _busy,
              onTap: _busy || widget.ids.isEmpty ? null : _print,
            ),
          ),
        ],
      ),
    );
  }
}

/// One paper as it comes out of the printer.
class _SheetView extends StatelessWidget {
  const _SheetView(this.sheet);
  final rust.PrintSheet sheet;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final k = box.maxWidth / sheet.wide;
      return Stack(
        children: [
          for (final f in sheet.photos)
            Positioned(
              left: f.left * k,
              top: f.top * k,
              width: f.wide * k,
              height: f.high * k,
              child: RotatedBox(
                quarterTurns: f.turned ? 1 : 0,
                child: Image.file(
                  File(f.file),
                  fit: f.fill ? BoxFit.cover : BoxFit.contain,
                  cacheWidth: 900,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const ColoredBox(color: Paper.grey),
                ),
              ),
            ),
          Positioned.fill(child: CustomPaint(painter: _CutPainter(sheet, k))),
        ],
      );
    },
  );
}

class _CutPainter extends CustomPainter {
  const _CutPainter(this.sheet, this.k);
  final rust.PrintSheet sheet;
  final double k;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = Paper.grey
      ..strokeWidth = 0.8;
    for (final c in sheet.cuts) {
      canvas.drawLine(Offset(c.x0, c.y0) * k, Offset(c.x1, c.y1) * k, pen);
    }
  }

  @override
  bool shouldRepaint(_CutPainter old) => old.sheet != sheet || old.k != k;
}
