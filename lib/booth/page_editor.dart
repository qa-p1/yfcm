import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/errors.dart';
import '../core/log.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/shot_picker.dart';
import 'arrange.dart';
import 'editor_tools.dart';
import 'marks.dart';
import 'page_canvas.dart';
import 'page_doc.dart';
import 'pages.dart';
import 'templates.dart';
import 'window.dart';

/// Makes a page of photos, or changes one of the roll. What a finger does here is also a slider or a button below.
class PageEditor extends ConsumerStatefulWidget {
  const PageEditor({super.key, this.kind = PageKind.collage, this.ids = const [], this.open});
  final PageKind kind;

  /// Photos of the roll for a new page.
  final List<String> ids;

  /// The page of the roll that is changed.
  final String? open;

  @override
  ConsumerState<PageEditor> createState() => _PageEditorState();
}

class _PageEditorState extends ConsumerState<PageEditor> implements PageDesk {
  PageDoc? _doc;
  Shot? _into;
  final _before = <PageDoc>[];
  DateTime _put = DateTime(0);
  bool _dirty = false;
  bool _keeping = false;
  late final PagePhotos _photos;
  final _focus = FocusNode();

  @override
  Mark? chosen;
  @override
  PageTool tool = PageTool.layout;
  @override
  PagePen pen = const PagePen();

  /// The next tap puts the chosen photo there.
  @override
  bool swapping = false;

  // ---- a finger on the page
  Size _size = Size.zero;
  Offset _down = Offset.zero;
  Offset _last = Offset.zero;
  int _fingers = 0;
  Mark? _held;
  Part? _from;
  Offset _way = Offset.zero;
  List<double>? _ink;

  /// A photo that was lifted to go to another window.
  (int, Offset)? _lifted;

  @override
  void initState() {
    super.initState();
    _photos = PagePhotos();
    final all = ref.read(shotsProvider);
    if (widget.open case final id?) {
      final s = _into = all.where((s) => s.id == id).firstOrNull;
      if (s != null) unawaited(_open(s));
    } else {
      final by = {for (final s in all) s.id: s};
      _doc = freshPage(
        widget.kind,
        [
          for (final id in widget.ids)
            if (by[id] case final s?) photoFrom(s),
        ],
        seed: Random().nextInt(1 << 20),
        date: dayOf(DateTime.now()),
      );
      tool = PageTool.first(widget.kind);
    }
  }

  Future<void> _open(Shot s) async {
    try {
      final d = await Pages.open(s);
      if (!mounted) return;
      setState(() {
        _photos.folder = s.folder;
        _doc = d;
        tool = PageTool.first(d.kind);
      });
    } on Object catch (e) {
      Log.say('page', e);
      if (!mounted) return;
      showYfToast(context, '${Trouble.openFailed.what} ${Trouble.openFailed.out}');
      context.pop();
    }
  }

  @override
  void dispose() {
    _photos.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ---- changes

  @override
  PageDoc get doc => _doc!;

  /// Small steps of one move are one step back.
  @override
  void put(PageDoc d, {bool step = false}) {
    final now = DateTime.now();
    if (step || now.difference(_put).inMilliseconds > 600) {
      _before.add(_doc!);
      if (_before.length > 60) _before.removeAt(0);
    }
    _put = now;
    setState(() {
      _doc = d;
      _dirty = true;
      if (chosen case final m? when m.at >= _listOf(d, m.list).length) chosen = null;
    });
  }

  static List<Part> _listOf(PageDoc d, String list) => switch (list) {
    'cells' => d.cells,
    'words' => d.words,
    _ => d.stickers,
  };

  void _undo() {
    if (_before.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _doc = _before.removeLast();
      _put = DateTime(0);
      if (chosen case final m? when m.at >= _listOf(_doc!, m.list).length) chosen = null;
    });
  }

  @override
  void choose(Mark? m) => setState(() {
    chosen = m;
    swapping = false;
    if (m != null) {
      tool = switch (m.list) {
        'cells' => PageTool.photo,
        'words' => PageTool.words,
        _ => PageTool.stickers,
      };
    } else if (tool == PageTool.photo) {
      tool = PageTool.first(doc.kind);
    }
  });

  @override
  void take(PageTool t) => setState(() {
    tool = t;
    swapping = false;
    final list = switch (t) {
      PageTool.photo => 'cells',
      PageTool.words => 'words',
      PageTool.stickers => 'stickers',
      _ => null,
    };
    if (chosen?.list != list) chosen = null;
  });

  @override
  void write(PagePen p) => setState(() => pen = p);

  @override
  void swap() => setState(() => swapping = !swapping);

  @override
  Part? get part => chosen == null ? null : _listOf(doc, chosen!.list).elementAtOrNull(chosen!.at);

  /// Changes the chosen thing.
  @override
  void change(Part Function(Part) how) {
    final m = chosen;
    if (m == null) return;
    put(doc.with_(m.list, [for (final (i, p) in _listOf(doc, m.list).indexed) i == m.at ? how(p) : p]));
  }

  @override
  Future<void> addPhotos({int? into}) async {
    final d = doc;
    final room = d.kind == PageKind.contact ? 60 : (into != null ? 1 : max(1, 16 - d.filled));
    final got = await pickShots(
      context,
      title: into != null ? 'A photo for this place' : 'More photos',
      most: room,
      films: true,
    );
    if (got.isEmpty || !mounted) return;
    if (into != null) {
      put(doc.cell(into, (c) => {...windowOf(c), ...photoFrom(got.first)}), step: true);
      choose(Mark.cell(into));
    } else {
      put(withPhotos(doc, [for (final s in got) photoFrom(s)]), step: true);
    }
  }

  void _swapWith(int a, int b) {
    if (a == b) return;
    final x = photoOf(doc.cells[a]), y = photoOf(doc.cells[b]);
    Part to(Part window, Part photo) => {
      ...windowOf(window),
      for (final e in photo.entries)
        // Each window shows the middle of its new photo first.
        if (e.key != 'zoom' && e.key != 'shift') e.key: e.value,
    };
    put(doc.cell(a, (c) => to(c, y)).cell(b, (c) => to(c, x)), step: true);
    HapticFeedback.mediumImpact();
    choose(Mark.cell(b));
  }

  // ---- a finger on the page

  Mark? _hit(Offset o) {
    for (final list in const ['stickers', 'words']) {
      for (var i = _listOf(doc, list).length - 1; i >= 0; i--) {
        final b = boxOf(doc, Mark(list, i), _size);
        if (b == null) continue;
        final q = turnedBy(o - b.$1.center, -b.$2) + b.$1.center;
        if (b.$1.contains(q)) return Mark(list, i);
      }
    }
    return _cellAt(o);
  }

  Mark? _cellAt(Offset o) {
    for (var i = doc.cells.length - 1; i >= 0; i--) {
      if (Window(doc.cells[i], _size).hit(o)) return Mark.cell(i);
    }
    return null;
  }

  bool get _writes => tool == PageTool.pen;

  void _tap(Offset o) {
    _focus.requestFocus();
    if (_writes) {
      final mark = pen.mark;
      if (mark == null) {
        _inkTo(o);
        _inkTo(o + const Offset(0.5, 0.5));
        return _lift();
      }
      final c = _cellAt(o);
      if (c != null) put(marked(doc, mark, c.at), step: true);
      return;
    }
    final hit = _hit(o);
    if (swapping && chosen != null) {
      final c = _cellAt(o);
      if (c != null) return _swapWith(chosen!.at, c.at);
    }
    HapticFeedback.selectionClick();
    if (hit != null && hit.list == 'cells' && !hasPhoto(doc.cells[hit.at])) {
      unawaited(addPhotos(into: hit.at));
      return;
    }
    choose(hit == chosen ? null : hit);
  }

  void _inkTo(Offset o) {
    double part(double v, double of) => short((v / of).clamp(0.0, 1.0));
    setState(() => _ink = [...?_ink, part(o.dx, _size.width), part(o.dy, _size.height)]);
  }

  void _lift() {
    final ink = _ink;
    if (ink != null && ink.length >= 4) {
      put(
        doc.with_('strokes', [
          ...doc.strokes,
          {'ink': pen.ink, 'wide': pen.wide, if (pen.soft) 'soft': true, 'points': ink},
        ]),
        step: true,
      );
    }
    setState(() => _ink = null);
  }

  void _start(ScaleStartDetails d) {
    if (_writes) {
      if (pen.mark == null) _inkTo(_down);
      return;
    }
    // What is chosen goes first, also when it lies under something else.
    final m = chosen;
    final onIt =
        m != null &&
        (m.list == 'cells'
            ? m.at < doc.cells.length && Window(doc.cells[m.at], _size).hit(_down)
            : boxOf(doc, m, _size)?.$1.inflate(14).contains(_down) ?? false);
    _held = onIt || (d.pointerCount > 1 && m != null) ? m : _hit(_down);
    if (_held case final h? when h.list == 'cells' && (!hasPhoto(doc.cells[h.at]) || doc.kind == PageKind.contact)) {
      _held = null;
    }
    if (_held == null) return;
    if (_held != chosen) choose(_held);
    _put = DateTime(0);
    _from = part;
    _way = Offset.zero;
    _last = d.pointerCount == 1 ? _down : d.localFocalPoint;
    _fingers = d.pointerCount;
  }

  void _update(ScaleUpdateDetails d) {
    if (_writes) {
      if (_ink != null && d.pointerCount == 1) _inkTo(d.localFocalPoint);
      return;
    }
    final from = _from, held = _held;
    if (from == null || held == null || held != chosen) return;
    if (d.pointerCount == _fingers) _way += d.localFocalPoint - _last;
    _last = d.localFocalPoint;
    _fingers = d.pointerCount;
    final two = d.pointerCount > 1;
    final scale = two ? d.scale : 1.0, turn = two ? d.rotation * 180 / pi : 0.0;
    change((now) => moved(doc, held, from, _way, scale, turn));
  }

  /// A thing after a finger moved it by `way`, made it larger and turned it.
  Part moved(PageDoc d, Mark m, Part from, Offset way, double scale, double turn) {
    double angle(double v) {
      final a = (v + 540) % 360 - 180;
      // It holds on to straight.
      return a.abs() < 1.6 ? 0 : short(a);
    }

    if (m.list != 'cells') {
      final words = m.list == 'words';
      final (x, y) = pairOf(from, 'at', (0.5, words ? 0.9 : 0.5));
      return {
        ...from,
        'at': [short((x + way.dx / _size.width).clamp(0.0, 1.0)), short((y + way.dy / _size.height).clamp(0.0, 1.0))],
        'size': short((from.number('size', words ? 0.08 : 0.16) * scale).clamp(0.02, words ? 0.5 : 1.2)),
        (words ? 'turn' : 'angle'): angle(from.number(words ? 'turn' : 'angle') + turn),
      };
    }
    final w = Window(from, _size);
    if (d.free) {
      final r = placeOf(from);
      final k = scale.clamp(0.1 / r.width, 1.4 / r.width);
      return {
        ...from,
        'at': shortRect(
          Rect.fromCenter(
            center: Offset(
              (r.center.dx + way.dx / _size.width).clamp(0.0, 1.0),
              (r.center.dy + way.dy / _size.height).clamp(0.0, 1.0),
            ),
            width: r.width * k,
            height: r.height * k,
          ),
        ),
        for (final n in const ['rim', 'foot', 'round'])
          if (from[n] != null) n: short(from.number(n) * k),
        'turn': angle(from.number('turn') + turn),
      };
    }
    // The photo moves inside of its window.
    final zoom = (from.number('zoom', 1) * scale).clamp(1.0, 5.0);
    final image = _photos.of(from);
    final own = image == null ? const Size(3, 4) : Size(image.width.toDouble(), image.height.toDouble());
    final photo = Window({...from, 'zoom': zoom}, _size).photo(own);
    final by = turnedBy(way, -w.turn);
    final (x, y) = pairOf(from, 'shift');
    double to(double v, double by, double room) => room < 0.5 ? 0 : (v - by / room).clamp(-1.0, 1.0);
    return {
      ...from,
      'zoom': short(zoom),
      'shift': [
        short(to(x, by.dx, (photo.width - w.inner.width) / 2)),
        short(to(y, by.dy, (photo.height - w.inner.height) / 2)),
      ],
    };
  }

  void _end() {
    if (_writes) return _lift();
    _from = null;
    _held = null;
    _put = DateTime(0);
  }

  void _nudge(double x, double y) {
    if (chosen == null) return;
    _put = DateTime.now();
    final m = chosen!, from = part!;
    change((_) => moved(doc, m, from, Offset(x, y) * 4, 1, 0));
  }

  void _larger(double by) {
    if (chosen == null) return;
    final m = chosen!, from = part!;
    change((_) => moved(doc, m, from, Offset.zero, by, 0));
  }

  @override
  void takeOff() {
    final m = chosen;
    if (m == null) return;
    if (m.list != 'cells') {
      put(doc.with_(m.list, [..._listOf(doc, m.list)]..removeAt(m.at)), step: true);
    } else if (doc.free || doc.kind == PageKind.contact) {
      final next = doc.with_('cells', [...doc.cells]..removeAt(m.at));
      put(doc.free ? next : arranged(next), step: true);
    } else {
      put(doc.cell(m.at, windowOf), step: true);
    }
    choose(null);
  }

  // ---- the end

  Future<void> _keep() async {
    if (_keeping) return;
    if (doc.filled == 0) {
      showYfToast(context, 'Put a photo on it first.');
      return;
    }
    if (_into != null && !_dirty) return context.pop();
    setState(() => _keeping = true);
    try {
      final into = _into == null ? null : ref.read(shotsProvider).where((s) => s.id == _into!.id).firstOrNull;
      final shot = await ref.read(pagesProvider).keep(doc, into: into);
      if (!mounted) return;
      _dirty = false;
      if (_into != null) return context.pop();
      context.pushReplacement('/roll/${shot.id}');
    } on YfTrouble catch (e) {
      if (!mounted) return;
      setState(() => _keeping = false);
      showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    }
  }

  Future<void> _leave() async {
    if (!_dirty) return context.pop();
    final yes = await showYfSheet<bool>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          YfText('Keep this page?', style: YfType.heading.copyWith(color: context.yf.ink)),
          YfPrimaryButton(label: 'Keep it', onTap: () => Navigator.pop(context, true)),
          YfQuietButton(
            label: _into == null ? 'Throw it away' : 'Leave it as it was',
            onTap: () => Navigator.pop(context, false),
          ),
        ],
      ),
    );
    if (yes == null || !mounted) return;
    if (yes) return _keep();
    _dirty = false;
    context.pop();
  }

  // ---- what is seen

  @override
  Widget build(BuildContext context) {
    final d = _doc;
    return PopScope(
      canPop: !_dirty && !_keeping,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_keeping) unawaited(_leave());
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => chosen != null ? choose(null) : unawaited(_leave()),
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
          const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): _undo,
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () => unawaited(_keep()),
        },
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _key,
          child: Scaffold(
            backgroundColor: context.yf.bg,
            body: d == null
                ? const SizedBox()
                : SafeArea(
                    bottom: false,
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final wide = box.maxWidth > box.maxHeight && box.maxWidth > 700;
                        final tools = EditorTools(desk: this, wide: wide);
                        if (wide) {
                          return Column(
                            children: [
                              _bar(context),
                              Expanded(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(child: _page(context, d)),
                                    SizedBox(width: 380, child: tools),
                                  ],
                                ),
                              ),
                            ],
                          );
                        }
                        final low = (box.maxHeight * 0.36).clamp(176.0, 330.0);
                        return Column(
                          children: [
                            _bar(context),
                            Expanded(child: _page(context, d)),
                            SizedBox(height: low + 56 + MediaQuery.paddingOf(context).bottom, child: tools),
                          ],
                        );
                      },
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    // Not while words are typed.
    if (e is KeyUpEvent || !node.hasPrimaryFocus) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _nudge(-1, 0);
      case LogicalKeyboardKey.arrowRight:
        _nudge(1, 0);
      case LogicalKeyboardKey.arrowUp:
        _nudge(0, -1);
      case LogicalKeyboardKey.arrowDown:
        _nudge(0, 1);
      case LogicalKeyboardKey.equal || LogicalKeyboardKey.add:
        _larger(1.05);
      case LogicalKeyboardKey.minus:
        _larger(1 / 1.05);
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace:
        takeOff();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _bar(BuildContext context) {
    final p = context.yf;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Row(
        spacing: 8,
        children: [
          GlassButton(icon: Ph.x, label: 'Close', size: 44, onTap: () => unawaited(_leave())),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: YfText(doc.kind.word, style: YfType.heading.copyWith(color: p.ink)),
            ),
          ),
          GlassButton(icon: Ph.arrowUUpLeft, label: 'One step back', size: 44, onTap: _before.isEmpty ? null : _undo),
          Tap(
            label: 'Keep the page',
            round: 22,
            onTap: _keeping ? null : () => unawaited(_keep()),
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(22)),
              child: _keeping
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: p.onAccent),
                    )
                  : YfText('Keep', style: YfType.strong.copyWith(color: p.onAccent)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _page(BuildContext context, PageDoc d) {
    final shots = ref.watch(shotsProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      child: LayoutBuilder(
        builder: (context, box) {
          final size = _size = applyBoxFit(BoxFit.contain, Size(d.ratio, 1), box.biggest).destination;
          return Center(
            child: Container(
              width: size.width,
              height: size.height,
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(color: context.yf.ink.withValues(alpha: 0.18), blurRadius: 24, offset: const Offset(0, 6)),
                ],
              ),
              child: Listener(
                onPointerDown: (e) => _down = e.localPosition,
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent) {
                    final over = _hit(e.localPosition);
                    if (over != null && over != chosen && !_writes) choose(over);
                    _larger(e.scrollDelta.dy < 0 ? 1.06 : 1 / 1.06);
                  }
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (t) => _tap(t.localPosition),
                  onScaleStart: _start,
                  onScaleUpdate: _update,
                  onScaleEnd: (_) => _end(),
                  onLongPressStart: _writes || d.free || d.kind == PageKind.contact
                      ? null
                      : (l) {
                          final c = _cellAt(l.localPosition);
                          if (c == null || !hasPhoto(d.cells[c.at])) return;
                          HapticFeedback.mediumImpact();
                          setState(() => _lifted = (c.at, l.localPosition));
                        },
                  onLongPressMoveUpdate: (l) {
                    if (_lifted case (final i, _)) setState(() => _lifted = (i, l.localPosition));
                  },
                  onLongPressEnd: (l) {
                    final from = _lifted;
                    setState(() => _lifted = null);
                    final to = _cellAt(l.localPosition);
                    if (from != null && to != null) _swapWith(from.$1, to.at);
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    fit: StackFit.expand,
                    children: [
                      PageCanvas(
                        doc: d,
                        photos: _photos,
                        shots: shots,
                        chosen: chosen,
                        ink: _ink == null || _ink!.length < 2
                            ? null
                            : {'ink': pen.ink, 'wide': pen.wide, 'points': _ink},
                      ),
                      for (final (i, c) in d.cells.indexed) _named(d, i, c, size),
                      if (_lifted case (final i, final at)?) _hand(d.cells[i], at),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Screen readers find each window here.
  Widget _named(PageDoc d, int i, Part c, Size size) => Positioned.fromRect(
    rect: Window(c, size).box,
    child: Semantics(
      container: true,
      button: true,
      selected: chosen == Mark.cell(i),
      label: YfWords.of(
        hasPhoto(c) ? 'Photo ${i + 1} of ${d.cells.length}' : 'Empty place ${i + 1} of ${d.cells.length}',
      ),
      onTap: () => _tap(Window(c, size).box.center),
      child: const SizedBox.expand(),
    ),
  );

  /// The lifted photo under the finger.
  Widget _hand(Part c, Offset at) {
    final image = _photos.of(c);
    const side = 96.0;
    return Positioned(
      left: at.dx - side / 2,
      top: at.dy - side * 0.8,
      width: side,
      height: side,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: context.yf.accent, width: 2.5),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: image == null ? null : RawImage(image: image, fit: BoxFit.cover),
          ),
        ),
      ),
    );
  }
}
