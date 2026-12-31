import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/frame.dart' as rust show stickerNames;
import '../core/look/paper_view.dart' show StickerView;
import '../core/look/pieces.dart';
import '../core/paper.dart';
import '../core/rust.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';
import 'arrange.dart';
import 'layouts.dart';
import 'marks.dart';
import 'page_canvas.dart';
import 'page_doc.dart';
import 'pages.dart' show dayOf;
import 'pieces.dart';
import 'templates.dart';

enum PageTool {
  photo('Photo'),
  layout('Layout'),
  template('Template'),
  size('Size'),
  sheet('Sheet'),
  shape('Shape'),
  space('Space'),
  ground('Ground'),
  words('Words'),
  stickers('Stickers'),
  pen('Pen');

  const PageTool(this.word);
  final String word;

  static List<PageTool> of(PageKind k) => switch (k) {
    PageKind.collage => const [layout, shape, space, ground, words, stickers, pen],
    PageKind.strip => const [size, ground, words, stickers, pen],
    PageKind.story => const [template, ground, words, stickers, pen],
    PageKind.contact => const [sheet, pen, ground, words],
  };
  static PageTool first(PageKind k) => of(k).first;
}

/// The pen in the hand. With a `mark` a tap on a photo draws it, without one a finger writes.
@immutable
class PagePen {
  const PagePen({this.ink = pencilRed, this.wide = 0.008, this.soft = true, this.mark});
  final String ink;
  final double wide;

  /// A pencil of wax, not a pen.
  final bool soft;
  final PencilMark? mark;

  PagePen copyWith({String? ink, double? wide, bool? soft, PencilMark? Function()? mark}) => PagePen(
    ink: ink ?? this.ink,
    wide: wide ?? this.wide,
    soft: soft ?? this.soft,
    mark: mark == null ? this.mark : mark(),
  );
}

/// What the tools ask of the page they stand under.
abstract interface class PageDesk {
  PageDoc get doc;
  void put(PageDoc d, {bool step});
  Mark? get chosen;
  Part? get part;
  void change(Part Function(Part) how);
  void choose(Mark? m);
  PageTool get tool;
  void take(PageTool t);
  PagePen get pen;
  void write(PagePen p);
  bool get swapping;
  void swap();
  void takeOff();
  Future<void> addPhotos({int? into});
}

/// The shapes that a page can have, width to height.
final pageShapes = <double, String>{
  0.8: '4 : 5',
  1.0: '1 : 1',
  0.75: '3 : 4',
  0.66667: '2 : 3',
  0.5625: '9 : 16',
  1.25: '5 : 4',
  1.33333: '4 : 3',
  1.5: '3 : 2',
  1.77778: '16 : 9',
};

const patterns = <String, String>{
  'none': 'Plain',
  'dots': 'Dots',
  'stripes': 'Stripes',
  'checks': 'Checks',
  'hearts': 'Hearts',
  'stars': 'Stars',
  'waves': 'Waves',
  'confetti': 'Confetti',
};

/// The tools of a page: a row of words, and under it the controls of the one that is open.
class EditorTools extends StatelessWidget {
  const EditorTools({super.key, required this.desk, this.wide = false});
  final PageDesk desk;

  /// Beside the page and not under it.
  final bool wide;

  PageDoc get _d => desk.doc;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final tools = [if (desk.chosen?.list == 'cells') PageTool.photo, ...PageTool.of(_d.kind)];
    final row = SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            Chips<PageTool>(
              label: 'Tool',
              values: {for (final t in tools) t: t == PageTool.pen && _d.kind == PageKind.contact ? 'Pencil' : t.word},
              selected: desk.tool,
              onTap: desk.take,
            ),
          ],
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: wide
            ? const BorderRadius.only(topLeft: Radius.circular(28))
            : const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 4),
          row,
          Expanded(
            child: SingleChildScrollView(
              key: PageStorageKey('${desk.tool}'),
              padding: EdgeInsets.fromLTRB(
                16,
                2,
                16,
                16 + MediaQuery.viewInsetsOf(context).bottom + MediaQuery.paddingOf(context).bottom,
              ),
              child: switch (desk.tool) {
                PageTool.photo => _photo(context),
                PageTool.layout => _LayoutTool(desk),
                PageTool.template => _templates(context),
                PageTool.size => _size(context),
                PageTool.sheet => _sheet(context),
                PageTool.shape => _shape(context),
                PageTool.space => _space(),
                PageTool.ground => _ground(context),
                PageTool.words => _WordsTool(desk),
                PageTool.stickers => _stickers(context),
                PageTool.pen => _pen(context),
              },
            ),
          ),
        ],
      ),
    );
  }

  static Widget _column(List<Widget> children) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);

  static Widget _wrap(List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Wrap(spacing: 6, runSpacing: 6, children: children),
  );

  Widget _photo(BuildContext context) {
    final c = desk.part;
    if (c == null) return const SizedBox();
    final contact = _d.kind == PageKind.contact;
    final (x, y) = pairOf(c, 'shift');
    final r = placeOf(c);
    Part placed(Part c, Rect to) => {...c, 'at': shortRect(to)};
    return _column([
      _wrap([
        DoChip(Ph.image, 'Another photo', () => unawaited(desk.addPhotos(into: desk.chosen!.at))),
        if (!_d.free && _d.cells.length > 1)
          DoChip(
            Ph.swap,
            desk.swapping ? 'Tap its new place' : 'Swap',
            desk.swap,
            label: 'Swap with another',
            on: desk.swapping,
          ),
        if (_d.free)
          DoChip(Ph.stack, 'To the front', () {
            final i = desk.chosen!.at, all = _d.cells;
            desk.put(
              _d.with_('cells', [
                for (final (n, c) in all.indexed)
                  if (n != i) c,
                all[i],
              ]),
              step: true,
            );
            desk.choose(Mark.cell(all.length - 1));
          }),
        DoChip(Ph.trash, 'Take it off', desk.takeOff),
      ]),
      if (!contact)
        Rail(
          label: 'Closer',
          value: c.number('zoom', 1),
          usual: 1,
          min: 1,
          max: 5,
          says: (v) => '${v.toStringAsFixed(1)} ×',
          onChanged: (v) => desk.change((c) => {...c, 'zoom': short(v)}),
        ),
      if (_d.free) ...[
        Rail(
          label: 'Size',
          value: r.width.clamp(0.1, 1.4),
          usual: 0.4,
          min: 0.1,
          max: 1.4,
          onChanged: (v) => desk.change((c) {
            final k = v / r.width;
            return {
              ...placed(c, Rect.fromCenter(center: r.center, width: r.width * k, height: r.height * k)),
              for (final n in const ['rim', 'foot', 'round'])
                if (c[n] != null) n: short(c.number(n) * k),
            };
          }),
        ),
        _turn('turn'),
        _along(
          'Across the page',
          r.center.dx,
          (v) => desk.change((c) => placed(c, r.shift(Offset(v - r.center.dx, 0)))),
        ),
        _along('Down the page', r.center.dy, (v) => desk.change((c) => placed(c, r.shift(Offset(0, v - r.center.dy))))),
        _wrap([
          SwitchChip('Tape', on: c['tape'] == true, onTap: (o) => desk.change((c) => c.with_('tape', o ? true : null))),
        ]),
      ] else if (!contact) ...[
        Rail(
          label: 'Across',
          value: x,
          min: -1,
          onChanged: (v) => desk.change(
            (c) => {
              ...c,
              'shift': [short(v), y],
            },
          ),
        ),
        Rail(
          label: 'Down',
          value: y,
          min: -1,
          onChanged: (v) => desk.change(
            (c) => {
              ...c,
              'shift': [x, short(v)],
            },
          ),
        ),
      ],
    ]);
  }

  Widget _turn(String key) => Rail(
    label: 'Turned',
    value: desk.part!.number(key).clamp(-180, 180),
    min: -180,
    max: 180,
    says: (v) => '${v.round()}°',
    onChanged: (v) => desk.change((c) => {...c, key: short(v)}),
  );

  Widget _along(String label, double value, ValueChanged<double> to) =>
      Rail(label: label, value: value.clamp(0, 1), usual: 0.5, onChanged: to);

  Widget _templates(BuildContext context) => _column([
    _wrap([
      for (final t in templates)
        LayoutThumb(
          Layout('${t.cells.length}-0', [
            for (final c in t.cells) Pane(placeOf(c), shape: '${c['shape'] ?? 'box'}', turn: 0),
          ]),
          ratio: 0.5625,
          name: '${t.name}, for ${t.cells.length}',
          on: _d.made['template'] == t.name,
          onTap: () => desk.put(templated(_d, t, date: dayOf(DateTime.now())), step: true),
        ),
    ]),
    if (_d.made['template'] case final String now)
      YfText(now, style: YfType.caption.copyWith(color: context.yf.inkSoft)),
    _wrap([
      if (_d.filled < _d.cells.length) DoChip(Ph.plus, 'Photos', () => unawaited(desk.addPhotos())),
      ..._freeChip(),
    ]),
    ..._pace(),
  ]);

  List<Widget> _freeChip() => [
    SwitchChip(
      'Free',
      on: _d.free,
      onTap: (o) => desk.put(o ? freed(_d) : arranged(_d.make('free', null)), step: true),
    ),
  ];

  List<Widget> _pace() => [
    if (_d.moves)
      Rail(
        label: 'Speed of the pictures',
        value: _d.made.number('pace', 8),
        usual: 8,
        min: 2,
        max: 20,
        says: (v) => '${v.round()} a second',
        onChanged: (v) => desk.put(_d.make('pace', v.roundToDouble())),
      ),
  ];

  Widget _size(BuildContext context) => _column([
    Named(
      label: 'Paper',
      child: Chips<StripSize>(
        label: 'Paper',
        values: {for (final s in StripSize.values) s: '${s.word}, ${s.says}'},
        selected: StripSize.of(_d.made['size']),
        onTap: (s) => desk.put(arranged(_d.make('size', s.name)), step: true),
      ),
    ),
    Rail(
      label: 'Round corners',
      value: _d.made.number('round'),
      max: 0.12,
      says: (v) => '${(v * 1000).round()}',
      onChanged: (v) => desk.put(arranged(_d.make('round', short(v)))),
    ),
    if (_d.filled < 4) _wrap([DoChip(Ph.plus, 'Photos', () => unawaited(desk.addPhotos()))]),
    ..._pace(),
  ]);

  Widget _sheet(BuildContext context) {
    final upright = _d.cells.where((c) => c.number('own', 0.75) < 0.95).length * 2 > _d.cells.length;
    return _column([
      Named(
        label: 'Photos on a strip',
        child: Chips<int>(
          label: 'Photos on a strip',
          values: {
            0: 'As they fit',
            for (final n in upright ? const [6, 8, 10, 12] : const [4, 5, 6, 8]) n: '$n',
          },
          selected: _d.made.number('across').toInt(),
          onTap: (n) => desk.put(arranged(_d.make('across', n == 0 ? null : n)), step: true),
        ),
      ),
      _wrap([DoChip(Ph.plus, 'Photos', () => unawaited(desk.addPhotos()))]),
      YfText(
        'Pencil draws on the sheet. A tap puts a ring around the good ones.',
        style: YfType.caption.copyWith(color: context.yf.inkSoft),
      ),
    ]);
  }

  Widget _shape(BuildContext context) => _wrap([
    for (final e in pageShapes.entries)
      _Under(
        e.value,
        LayoutThumb(
          _whole,
          ratio: e.key,
          name: 'Shape ${e.value.replaceAll(' : ', ' to ')}',
          on: (_d.ratio - e.key).abs() < 0.001,
          onTap: () => desk.put(
            arranged(_d.with_('ratio', e.key).make('wide', e.key >= 1 ? 3600 : (3600 * e.key).round())),
            step: true,
          ),
        ),
      ),
  ]);

  static final _whole = layoutOf('1-1')!;

  Widget _space() {
    final m = _d.made;
    Rail rail(String key, String label, double usual, double max) => Rail(
      label: label,
      value: m.number(key, usual),
      usual: usual,
      max: max,
      says: (v) => '${(v / max * 100).round()}',
      onChanged: (v) => desk.put(arranged(_d.make(key, short(v)))),
    );
    if (_d.free) {
      return _column([
        Rail(
          label: 'Shadows',
          value: _d.cells.firstOrNull?.number('shadow') ?? 0,
          usual: 0.7,
          onChanged: (v) => desk.put(
            _d.with_('cells', [
              for (final c in _d.cells) {...c, 'shadow': short(v)},
            ]),
          ),
        ),
        ColourRow(
          label: 'Paper of the photos',
          value: _d.cells.firstOrNull?['edge'] as String?,
          first: 'None',
          onChanged: (v) => desk.put(_d.with_('cells', [for (final c in _d.cells) c.with_('edge', v)])),
        ),
      ]);
    }
    return _column([
      rail('gap', 'Between photos', 0.02, 0.1),
      rail('rim', 'Margin', 0.03, 0.15),
      rail('round', 'Round corners', 0, 0.15),
      rail('shadow', 'Shadows', 0, 1),
      ColourRow(
        label: 'Paper around each photo',
        value: m['edge'] as String?,
        first: 'None',
        onChanged: (v) => desk.put(arranged(_d.make('edge', v)), step: true),
      ),
      if (m['edge'] != null) rail('border', 'Width of the paper', 0.012, 0.05),
    ]);
  }

  Widget _ground(BuildContext context) {
    final g = _d.ground;
    final blur = g['blur'] != null;
    final pattern = g['pattern'] as String? ?? 'none';
    // Words of the foot and of the head go with the paper, unless a person gave them a colour.
    PageDoc inked(PageDoc d) => d.with_('words', [
      for (final w in d.words)
        w['foot'] == true && w['own'] != true ? {...w, 'ink': inkOn(d.ground['colour'] as String?)} : w,
    ]);
    return _column([
      if (_d.filled > 0 && _d.kind != PageKind.contact)
        _wrap([
          SwitchChip(
            'A photo, soft',
            on: blur,
            onTap: (o) {
              final first = _d.cells.indexWhere(hasPhoto);
              final of = desk.chosen?.list == 'cells' ? desk.chosen!.at : first;
              desk.put(_d.grounded('blur', o ? of : null), step: true);
            },
          ),
          if (blur)
            DoChip(Ph.arrowsClockwise, 'The next photo', () {
              final with_ = [
                for (final (i, c) in _d.cells.indexed)
                  if (hasPhoto(c)) i,
              ];
              final at = with_.indexOf((g['blur']! as num).toInt());
              desk.put(_d.grounded('blur', with_[(at + 1) % with_.length]), step: true);
            }),
        ]),
      if (!blur) ...[
        ColourRow(
          label: 'Paper',
          value: g['colour'] as String? ?? '#f6f5f1',
          onChanged: (v) => desk.put(inked(_d.grounded('colour', v))),
        ),
        ColourRow(
          label: 'Runs into',
          value: g['to'] as String?,
          first: 'Nothing',
          onChanged: (v) => desk.put(_d.grounded('to', v)),
        ),
      ],
      Named(
        label: 'Pattern',
        child: Chips<String>(
          label: 'Pattern',
          values: patterns,
          selected: pattern,
          onTap: (v) => desk.put(_d.grounded('pattern', v == 'none' ? null : v), step: true),
        ),
      ),
      if (pattern != 'none')
        ColourRow(
          label: 'Colour of the pattern',
          value: g['second'] as String?,
          first: 'As it comes',
          onChanged: (v) => desk.put(_d.grounded('second', v)),
        ),
    ]);
  }

  Widget _stickers(BuildContext context) {
    final s = desk.chosen?.list == 'stickers' ? desk.part : null;
    return _column([
      if (s != null) ...[
        Rail(
          label: 'Size',
          value: s.number('size', 0.16),
          usual: 0.2,
          min: 0.02,
          max: 1.2,
          onChanged: (v) => desk.change((c) => {...c, 'size': short(v)}),
        ),
        _turn('angle'),
        ColourRow(
          label: 'Colour',
          value: s['colour'] as String?,
          first: 'As it comes',
          onChanged: (v) => desk.change((c) => c.with_('colour', v)),
        ),
        _wrap([DoChip(Ph.trash, 'Take it off', desk.takeOff)]),
      ],
      FutureBuilder(
        future: Rust.ready(),
        builder: (context, ready) => ready.connectionState != ConnectionState.done || ready.hasError
            ? const SizedBox(height: 120)
            : _wrap([
                for (final n in rust.stickerNames())
                  Tap(
                    label: 'Sticker, $n',
                    tip: false,
                    onTap: () {
                      final i = _d.stickers.length;
                      desk.put(
                        _d.with_('stickers', [
                          ..._d.stickers,
                          {
                            'name': n,
                            'size': 0.2,
                            // Not all on one place.
                            'at': [short(0.5 + 0.12 * ((i * 2) % 5 - 2)), short(0.5 + 0.1 * ((i * 3) % 5 - 2))],
                            'angle': 0.0,
                          },
                        ]),
                        step: true,
                      );
                      desk.choose(Mark('stickers', i));
                    },
                    child: StickerView(n),
                  ),
              ]),
      ),
    ]);
  }

  Widget _pen(BuildContext context) {
    final pen = desk.pen;
    final contact = _d.kind == PageKind.contact;
    return _column([
      if (contact)
        Chips<PencilMark?>(
          label: 'Pencil',
          values: {null: 'Write', for (final m in PencilMark.values) m: m.word},
          selected: pen.mark,
          onTap: (m) => desk.write(pen.copyWith(mark: () => m)),
        )
      else
        Chips<bool>(
          label: 'Pen',
          values: const {true: 'Wax pencil', false: 'Pen'},
          selected: pen.soft,
          onTap: (v) => desk.write(pen.copyWith(soft: v)),
        ),
      if (pen.mark == null) ...[
        ColourRow(
          label: 'Colour',
          value: pen.ink,
          colours: Paper.inks,
          onChanged: (v) => desk.write(pen.copyWith(ink: v)),
        ),
        Rail(
          label: 'Width',
          value: pen.wide,
          usual: 0.008,
          min: 0.002,
          max: 0.04,
          says: (v) => '${(v * 1000).round()}',
          onChanged: (v) => desk.write(pen.copyWith(wide: short(v))),
        ),
      ] else
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: YfText(
            'Tap a photo. A second tap takes it away.',
            style: YfType.caption.copyWith(color: context.yf.inkSoft),
          ),
        ),
      if (_d.strokes.isNotEmpty)
        _wrap([
          DoChip(
            Ph.arrowUUpLeft,
            'Last line',
            () => desk.put(withoutLast(_d), step: true),
            label: 'Take back the last line',
          ),
          DoChip(
            Ph.trash,
            'All lines',
            () => desk.put(_d.with_('strokes', null), step: true),
            label: 'Wipe all lines away',
          ),
        ]),
    ]);
  }
}

/// A word under a small drawing.
class _Under extends StatelessWidget {
  const _Under(this.word, this.child);
  final String word;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [
      child,
      ExcludeSemantics(
        child: YfText(word, style: YfType.small.copyWith(color: context.yf.inkSoft)),
      ),
    ],
  );
}

class _LayoutTool extends StatefulWidget {
  const _LayoutTool(this.desk);
  final PageDesk desk;

  @override
  State<_LayoutTool> createState() => _LayoutToolState();
}

class _LayoutToolState extends State<_LayoutTool> {
  /// Another number than that of the page, while a person looks around.
  int? _look;

  /// Begins where the number of the page is in view.
  late final _counts = ScrollController(
    initialScrollOffset:
        max(0, layoutCounts.indexOf(layoutOf(widget.desk.doc.made['layout'] as String?)?.count ?? 1) - 3) * 48,
  );

  @override
  void dispose() {
    _counts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.desk.doc;
    final tools = EditorTools(desk: widget.desk);
    final now = layoutOf(d.made['layout'] as String?);
    final n = _look ?? now?.count ?? 1;
    return EditorTools._column([
      SizedBox(
        height: 44,
        child: ListView(
          controller: _counts,
          scrollDirection: Axis.horizontal,
          children: [
            Chips<int>(
              label: 'Photos',
              values: {for (final c in layoutCounts) c: '$c'},
              selected: n,
              onTap: (v) => setState(() => _look = v),
            ),
          ],
        ),
      ),
      EditorTools._wrap([
        ...tools._freeChip(),
        if (d.filled < 16) DoChip(Ph.plus, 'Photos', () => unawaited(widget.desk.addPhotos())),
      ]),
      EditorTools._wrap([
        for (final l in layouts)
          if (l.count == n)
            LayoutThumb(
              l,
              ratio: d.ratio,
              on: l.id == now?.id && (!d.free || l.panes.first.shape == 'print'),
              onTap: () {
                setState(() => _look = null);
                final next = arranged(d.make('free', null).make('layout', l.id));
                // Prints that lie about are there to be pushed around.
                widget.desk.put(l.panes.first.shape == 'print' ? freed(next) : next, step: true);
              },
            ),
      ]),
      if (d.aside.isNotEmpty)
        YfText(
          d.aside.length == 1
              ? 'One photo waits for a layout with more places.'
              : '${d.aside.length} photos wait for a layout with more places.',
          style: YfType.caption.copyWith(color: context.yf.inkSoft),
        ),
      ...tools._pace(),
    ]);
  }
}

class _WordsTool extends StatefulWidget {
  const _WordsTool(this.desk);
  final PageDesk desk;

  @override
  State<_WordsTool> createState() => _WordsToolState();
}

class _WordsToolState extends State<_WordsTool> {
  final _text = TextEditingController();
  Mark? _of;

  PageDesk get _desk => widget.desk;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(_WordsTool old) {
    super.didUpdateWidget(old);
    _follow();
  }

  /// The field shows the words that are chosen.
  void _follow() {
    final m = _desk.chosen?.list == 'words' ? _desk.chosen : null;
    final now = m == null ? '' : '${_desk.part?['text'] ?? ''}';
    if (m != _of || (m != null && now != _text.text)) _text.text = now;
    _of = m;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _add() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    final d = _desk.doc, i = d.words.length;
    _desk.put(
      d.with_('words', [
        ...d.words,
        {
          'text': t,
          'font': 'hand',
          'ink': d.kind == PageKind.collage ? '#1c2236' : inkOn(d.ground['colour'] as String?),
          // On photos only a label is sure to be read.
          if (d.kind == PageKind.collage) 'back': '#f7f4ec',
          'at': [0.5, short(0.5 + 0.08 * (i % 4))],
          'size': 0.12,
        },
      ]),
      step: true,
    );
    _desk.choose(Mark('words', i));
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final w = _of == null ? null : _desk.part;
    void set(String key, Object? v) => _desk.change((c) => c.with_(key, v));
    return EditorTools._column([
      YfField(
        controller: _text,
        hint: w == null ? 'New words' : 'Words',
        lines: w == null ? 1 : 2,
        onChanged: w == null ? null : (t) => set('text', t),
        onSubmitted: w == null ? (_) => _add() : null,
        trailing: w == null
            ? Tap(
                label: 'Put these words on the page',
                onTap: _add,
                child: Icon(Ph.plus, size: 20, color: context.yf.accentText),
              )
            : null,
      ),
      if (w == null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: YfText(
            _desk.doc.words.isEmpty
                ? 'Type something, then put it where you like.'
                : 'Tap words on the page to change them.',
            style: YfType.caption.copyWith(color: context.yf.inkSoft),
          ),
        )
      else ...[
        const SizedBox(height: 6),
        Chips<String>(
          label: 'Letters',
          values: const {'hand': 'By hand', 'bold': 'Large', 'plain': 'Typed'},
          selected: w['font'] as String? ?? 'hand',
          onTap: (v) => set('font', v),
        ),
        ColourRow(
          label: 'Colour',
          value: w['ink'] as String? ?? '#1c2236',
          colours: Paper.inks,
          onChanged: (v) => _desk.change((c) => {...c, 'ink': v, 'own': true}),
        ),
        Rail(
          label: 'Size',
          value: w.number('size', 0.08),
          usual: 0.12,
          min: 0.02,
          max: 0.5,
          onChanged: (v) => set('size', short(v)),
        ),
        Rail(
          label: 'Turned',
          value: w.number('turn').clamp(-180, 180),
          min: -180,
          max: 180,
          says: (v) => '${v.round()}°',
          onChanged: (v) => set('turn', short(v)),
        ),
        Named(
          label: 'Lines',
          child: Chips<String>(
            label: 'Lines',
            values: const {'left': 'Left', 'middle': 'Middle', 'right': 'Right'},
            selected: w['align'] as String? ?? 'middle',
            onTap: (v) => set('align', v),
          ),
        ),
        ColourRow(
          label: 'Label behind them',
          value: w['back'] as String?,
          first: 'None',
          onChanged: (v) => set('back', v),
        ),
        EditorTools._wrap([
          DoChip(Ph.check, 'Ready', () => _desk.choose(null)),
          DoChip(Ph.trash, 'Take them off', _desk.takeOff),
        ]),
      ],
    ]);
  }
}
