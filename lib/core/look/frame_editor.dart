import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../bridge/api/frame.dart' as rust;
import '../files/pick.dart';
import '../files/places.dart';
import '../log.dart';
import '../paper.dart';
import '../rust.dart';
import '../widgets/glass.dart';
import '../widgets/rail.dart';
import 'extras.dart';
import 'paper_view.dart';
import 'pieces.dart';
import 'place.dart';

/// A frame to begin with: its name and what stands in the recipe.
typedef FrameChoice = ({String name, String group, Part part});

/// Everything the shelf and the editor offer, in their order.
const frameChoices = <FrameChoice>[
  (name: 'Square', group: 'Instant', part: {'kind': 'square'}),
  (name: 'Mini', group: 'Instant', part: {'kind': 'mini'}),
  (name: 'Wide', group: 'Instant', part: {'kind': 'wide'}),
  (name: 'Classic', group: 'Instant', part: {'kind': 'classic'}),
  (name: 'Black', group: 'Instant', part: {'kind': 'square', 'paper': '#17161a'}),
  (
    name: 'Hearts',
    group: 'Instant',
    part: {'kind': 'mini', 'paper': '#ffd9e2', 'pattern': 'hearts', 'second': '#f2607d'},
  ),
  (name: 'Confetti', group: 'Instant', part: {'kind': 'square', 'pattern': 'confetti'}),
  (name: 'Peeled', group: 'Instant', part: {'kind': 'peel'}),
  (name: 'Film', group: 'Film', part: {'kind': 'film'}),
  (name: 'Holes', group: 'Film', part: {'kind': 'holes'}),
  (name: 'Half', group: 'Film', part: {'kind': 'half'}),
  (name: 'Contact sheet', group: 'Film', part: {'kind': 'contact'}),
  (name: 'Medium', group: 'Film', part: {'kind': 'medium'}),
  (name: 'Round gate', group: 'Film', part: {'kind': 'gate'}),
  (name: 'Card mount', group: 'Slides', part: {'kind': 'slide', 'date': true}),
  (name: 'Plastic mount', group: 'Slides', part: {'kind': 'slide', 'plastic': true, 'date': true}),
  (name: 'White border', group: 'Borders', part: {'kind': 'border', 'wide': 0.06}),
  (name: 'Soft border', group: 'Borders', part: {'kind': 'border', 'wide': 0.14, 'fill': 'blur', 'round': 0.05}),
  (name: 'Own colours', group: 'Borders', part: {'kind': 'border', 'wide': 0.1, 'fill': 'own'}),
  (
    name: 'Picnic',
    group: 'Borders',
    part: {'kind': 'border', 'wide': 0.13, 'paper': '#f3ead6', 'second': '#d2603f', 'pattern': 'checks'},
  ),
  (name: 'Data line', group: 'Borders', part: {'kind': 'border', 'wide': 0.045, 'data': <String, Object?>{}}),
  (name: 'Deckle', group: 'Prints', part: {'kind': 'print', 'edge': 'deckle', 'table': '#6f5b49'}),
  (name: 'Album', group: 'Prints', part: {'kind': 'print', 'hold': 'corners', 'table': '#2b2a2e'}),
  (name: 'Taped', group: 'Prints', part: {'kind': 'print', 'hold': 'tape', 'table': '#d8d4cc'}),
  (name: 'Clipped', group: 'Prints', part: {'kind': 'print', 'hold': 'clip', 'table': '#8fa6b8'}),
  (name: 'Circle', group: 'More', part: {'kind': 'circle'}),
  (name: 'Plate', group: 'More', part: {'kind': 'plate'}),
  (name: 'Four', group: 'More', part: {'kind': 'grid'}),
];

/// What the person wrote and stuck on stays when the paper changes.
Part framed(Part? now, Part? to) {
  final keep = {
    for (final k in const ['strokes', 'words', 'stickers'])
      if ((now?[k] as List?)?.isNotEmpty ?? false) k: now![k],
  };
  return {...?to, ...keep, if (to == null && keep.isNotEmpty) 'kind': 'none'};
}

/// Asks for a PNG with a hole and makes a frame of it. Null when there was none.
Future<Part?> ownFrame(WidgetRef ref) async {
  final places = ref.read(placesProvider);
  final file = await ref.read(pickPngProvider)();
  if (file == null) return null;
  final part = {'kind': 'own', 'file': await keepFile(places, file, 'frames')};
  await Rust.ready();
  final shape = await rust.frameShape(
    recipe: jsonEncode({'version': 2, 'camera': '-', 'seed': 1, 'frame': part}),
    ratio: 1,
  );
  final h = shape?.holes.first;
  return {...part, if (shape != null && h != null) 'hole': shape.ratio * h.wide / h.high};
}

/// The paper around a picture and everything that lies on both.
class FrameEditor extends ConsumerStatefulWidget {
  const FrameEditor({
    super.key,
    required this.value,
    required this.onChanged,
    required this.ratio,
    required this.picture,
  });
  final Part? value;
  final ValueChanged<Part?> onChanged;

  /// Shape of the picture, and the picture itself for the small samples.
  final double ratio;
  final WidgetBuilder picture;

  @override
  ConsumerState<FrameEditor> createState() => _FrameEditorState();
}

enum _Page { frame, paper, write, stickers }

class _FrameEditorState extends ConsumerState<FrameEditor> {
  _Page _page = _Page.frame;
  final _words = TextEditingController();
  late final _note = TextEditingController(text: _value?['note'] as String? ?? '');
  int _sticker = -1;

  Part? get _value => widget.value;
  List<Object?> _all(String k) => (_value?[k] as List?) ?? const [];

  @override
  void dispose() {
    _words.dispose();
    _note.dispose();
    super.dispose();
  }

  void _aim(String? at) => ref.read(targetProvider.notifier).aim(at);

  void _turn(_Page p) {
    setState(() => _page = p);
    _aim(switch (p) {
      _Page.write => 'ink',
      _Page.stickers => _sticker >= 0 && _sticker < _all('stickers').length ? 'sticker $_sticker' : null,
      _ => null,
    });
  }

  void _put(String key, Object? v) {
    final now = {
      ...(_value ?? const <String, Object?>{'kind': 'none'}),
    }..remove(key);
    if (v != null && !(v is List && v.isEmpty)) now[key] = v;
    final nothing = now['kind'] == 'none' && now.keys.every((k) => k == 'kind');
    widget.onChanged(nothing ? null : now);
  }

  Future<void> _own() async {
    try {
      final f = await ownFrame(ref);
      if (f != null && mounted) widget.onChanged(framed(_value, f));
    } on Object catch (e) {
      Log.say('own frame', e);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Chips<_Page>(
        label: 'Frame',
        values: {
          _Page.frame: 'Frame',
          if ((_value?['kind'] ?? 'none') != 'none') _Page.paper: 'Paper',
          _Page.write: 'Write',
          _Page.stickers: 'Stickers',
        },
        selected: _page,
        onTap: _turn,
      ),
      const SizedBox(height: 4),
      switch (_page) {
        _Page.frame => _frames(context),
        _Page.paper => _paper(),
        _Page.write => _write(context),
        _Page.stickers => _stickers(context),
      },
    ],
  );

  Widget _frames(BuildContext context) => SizedBox(
    height: 104 + MediaQuery.textScalerOf(context).scale(20),
    child: ListView(
      scrollDirection: Axis.horizontal,
      children: [
        FrameSample(
          name: 'No frame',
          part: null,
          selected: (_value?['kind'] ?? 'none') == 'none',
          ratio: widget.ratio,
          picture: widget.picture,
          onTap: () {
            final left = framed(_value, null);
            widget.onChanged(left.isEmpty ? null : left);
          },
        ),
        for (final f in frameChoices)
          FrameSample(
            name: f.name,
            part: f.part,
            selected: sameFrame(_value, f.part),
            ratio: frameShapes[f.part['kind']] ?? widget.ratio,
            picture: widget.picture,
            own: widget.ratio,
            onTap: () => widget.onChanged(framed(_value, f.part)),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Tap(
            label: 'A PNG of your own as a frame',
            round: 14,
            selected: _value?['kind'] == 'own',
            onTap: () => unawaited(_own()),
            child: SizedBox(
              width: 84,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Ph.filePng, size: 30, color: context.yf.ink),
                  const SizedBox(height: 6),
                  YfText('Your own', style: YfType.small.copyWith(color: context.yf.ink)),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _paper() {
    final v = _value ?? const <String, Object?>{};
    final kind = v['kind'];
    final paper = const {'square', 'mini', 'wide', 'classic', 'peel', 'print', 'slide', 'plate'}.contains(kind);
    final border = kind == 'border';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Specs(
          specs: [
            if (border) const Slide('wide', 'Width', usual: 0.06, max: 0.4),
            if (border)
              const Pick('fill', 'Filled with', {
                'colour': 'A colour',
                'blur': 'The picture, soft',
                'own': 'Its own colours',
              }),
            if (kind != 'own') const Tone('paper', 'Paper', Paper.papers, first: 'As it comes'),
            if (const {'square', 'mini', 'wide', 'classic', 'print', 'border', 'circle', 'grid'}.contains(kind)) ...[
              const Pick('pattern', 'Pattern', {
                'none': 'None',
                'dots': 'Dots',
                'stripes': 'Stripes',
                'checks': 'Checks',
                'hearts': 'Hearts',
                'stars': 'Stars',
                'waves': 'Waves',
                'confetti': 'Confetti',
              }),
              if ((v['pattern'] ?? 'none') != 'none')
                const Tone('second', 'Colour of the pattern', Paper.papers, first: 'As it comes'),
            ],
            if (border || kind == 'grid') const Slide('round', 'Round corners', usual: 0),
            if (kind == 'slide') const Pick('plastic', 'Mount', {false: 'Card', true: 'Plastic'}),
            if (kind == 'print') const Pick('edge', 'Edge', {'plain': 'Straight', 'deckle': 'Deckle'}),
            if (paper) ...[
              const Tone('table', 'Table', Paper.tables, first: 'None'),
              const Pick('hold', 'Held by', {
                'none': 'Nothing',
                'corners': 'Album corners',
                'tape': 'Tape',
                'clip': 'A clip',
              }),
            ],
          ],
          value: v,
          onChanged: widget.onChanged,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (const {'border', 'print', 'circle'}.contains(kind))
              SwitchChip(
                'Data line',
                on: v['data'] != null,
                onTap: (o) => _put('data', o ? const <String, Object?>{} : null),
              ),
            if (const {'slide', 'film', 'half', 'medium', 'holes'}.contains(kind))
              SwitchChip('Date', on: v['date'] != null, onTap: (o) => _put('date', o ? true : null)),
          ],
        ),
        if (const {'slide', 'film', 'half', 'medium', 'holes'}.contains(kind))
          Named(
            label: kind == 'slide' ? 'Note in pencil' : 'Words on the film',
            child: YfField(
              controller: _note,
              hint: kind == 'slide' ? 'Goa, first evening' : 'Safety film',
              onChanged: (t) => _put('note', t.trim().isEmpty ? null : t),
            ),
          ),
      ],
    );
  }

  Widget _write(BuildContext context) {
    final p = context.yf;
    final pen = ref.watch(penProvider);
    final strokes = _all('strokes'), words = _all('words');
    void take(Pen to) {
      ref.read(penProvider.notifier).take(to);
      final target = ref.read(targetProvider);
      // The open words take the new colour. Otherwise it is for the next line.
      if (target != null && target.startsWith('words')) {
        final i = int.parse(target.split(' ').last);
        if (i < words.length) {
          _put('words', [...words]..[i] = {...(words[i]! as Part), 'ink': to.ink});
        }
      }
    }

    void add() {
      final t = _words.text.trim();
      if (t.isEmpty) return;
      _put('words', [
        ...words,
        {
          'text': t,
          'ink': pen.ink,
          'at': [0.5, 0.9],
          'size': 0.1,
          'angle': 0.0,
        },
      ]);
      _words.clear();
      _aim('words ${words.length}');
      FocusScope.of(context).unfocus();
    }

    final target = ref.watch(targetProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText('Write on the picture or its paper with a finger.', style: YfType.caption.copyWith(color: p.inkSoft)),
        Dots(
          label: 'Pen',
          colours: Dots.of(Paper.inks),
          selected: pen.ink,
          onTap: (c) => take(Pen(ink: c!, wide: pen.wide)),
        ),
        Rail(
          label: 'Width of the pen',
          value: pen.wide,
          usual: 0.008,
          min: 0.002,
          max: 0.04,
          says: (v) => (v * 1000).toStringAsFixed(0),
          onChanged: (v) => take(Pen(ink: pen.ink, wide: v)),
        ),
        YfField(
          controller: _words,
          hint: 'Or type, for handwriting',
          onSubmitted: (_) => add(),
          trailing: Tap(
            label: 'Put these words on it',
            onTap: add,
            child: Icon(Ph.plus, size: 20, color: p.accentText),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (i, w) in words.indexed)
              _Taken(
                '${(w! as Part)['text']}',
                open: target == 'words $i',
                onTap: () => _aim(target == 'words $i' ? 'ink' : 'words $i'),
                onAway: () {
                  _put('words', [...words]..removeAt(i));
                  _aim('ink');
                },
              ),
            if (strokes.isNotEmpty) ...[
              _Do(Ph.arrowUUpLeft, 'Take back the last line', () => _put('strokes', [...strokes]..removeLast())),
              _Do(Ph.trash, 'Wipe all lines away', () => _put('strokes', null)),
            ],
          ],
        ),
      ],
    );
  }

  Widget _stickers(BuildContext context) {
    final all = _all('stickers');
    final open = _sticker >= 0 && _sticker < all.length ? all[_sticker]! as Part : null;
    void change(Part to) => _put('stickers', [...all]..[_sticker] = to);
    void add(Part s) {
      _put('stickers', [
        ...all,
        {
          'size': 0.2,
          'angle': 0.0,
          // Not all on one place.
          'at': [0.5 + 0.12 * ((all.length * 2) % 5 - 2) / 2, 0.45 + 0.1 * ((all.length * 3) % 5 - 2) / 2],
          ...s,
        },
      ]);
      setState(() => _sticker = all.length);
      _aim('sticker ${all.length}');
    }

    Future<void> own() async {
      try {
        final file = await ref.read(pickPngProvider)();
        if (file == null) return;
        final name = await keepFile(ref.read(placesProvider), file, 'cutouts');
        if (mounted) add({'name': 'own', 'file': name});
      } on Object catch (e) {
        Log.say('cutout', e);
      }
    }

    return FutureBuilder(
      future: Rust.ready(),
      builder: (context, ready) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 124,
            child: GridView.count(
              crossAxisCount: 2,
              scrollDirection: Axis.horizontal,
              mainAxisSpacing: 4,
              crossAxisSpacing: 4,
              children: [
                Tap(
                  label: 'A cut out picture of your own',
                  onTap: () => unawaited(own()),
                  child: Icon(Ph.filePng, size: 28, color: context.yf.ink),
                ),
                if (ready.connectionState == ConnectionState.done && !ready.hasError)
                  for (final n in rust.stickerNames())
                    Tap(label: 'Sticker, $n', onTap: () => add({'name': n}), child: StickerView(n)),
              ],
            ),
          ),
          if (all.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (i, s) in all.indexed)
                    _Taken(
                      '${(s! as Part)['name']}',
                      open: i == _sticker,
                      onTap: () {
                        setState(() => _sticker = i == _sticker ? -1 : i);
                        _aim(_sticker < 0 ? null : 'sticker $_sticker');
                      },
                      onAway: () {
                        _put('stickers', [...all]..removeAt(i));
                        setState(() => _sticker = -1);
                        _aim(null);
                      },
                    ),
                ],
              ),
            ),
          if (open != null)
            Specs(
              specs: [
                const Slide('size', 'Size', usual: 0.2, min: 0.04, max: 0.9),
                Slide('angle', 'Turn', usual: 0, min: -180, max: 180, says: (v) => '${v.round()}°'),
              ],
              value: open,
              onChanged: change,
            ),
        ],
      ),
    );
  }
}

/// Whether a frame is the one that a choice begins with.
bool sameFrame(Part? now, Part choice) {
  if (now == null) return false;
  const own = {'strokes', 'words', 'stickers', 'note'};
  final mine = {
    for (final e in now.entries)
      if (!own.contains(e.key)) e.key: e.value is Map ? '' : '${e.value}',
  };
  final its = {for (final e in choice.entries) e.key: e.value is Map ? '' : '${e.value}'};
  return mine.length == its.length && its.entries.every((e) => mine[e.key] == e.value);
}

/// A small sample of a frame around the picture that is there right now.
class FrameSample extends StatelessWidget {
  const FrameSample({
    super.key,
    required this.name,
    required this.part,
    required this.selected,
    required this.ratio,
    required this.picture,
    required this.onTap,
    this.own,
    this.width = 92,
  });
  final String name;
  final Part? part;
  final bool selected;
  final double ratio;
  final WidgetBuilder picture;

  /// Shape of what [picture] builds.
  final double? own;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Tap(
      label: name,
      selected: selected,
      round: 16,
      tip: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: pace(context, 160),
        width: width,
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: selected ? p.accentSoft : p.ink.withValues(alpha: 0),
        ),
        child: Column(
          children: [
            Expanded(
              child: IgnorePointer(
                child: PaperView(frame: part, ratio: ratio, picture: picture, own: own, seed: 5),
              ),
            ),
            const SizedBox(height: 6),
            YfText(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: YfType.small.copyWith(color: selected ? p.accentText : p.ink),
            ),
          ],
        ),
      ),
    );
  }
}

/// Something that lies on the picture: tap it to move it, or take it away.
class _Taken extends StatelessWidget {
  const _Taken(this.name, {required this.open, required this.onTap, required this.onAway});
  final String name;
  final bool open;
  final VoidCallback onTap;
  final VoidCallback onAway;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: open ? p.accentSoft : p.ink.withValues(alpha: 0.08),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Tap(
              label: 'Move $name',
              selected: open,
              round: 14,
              tip: false,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.only(left: 14),
                child: YfText(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.strong.copyWith(color: open ? p.accentText : p.ink),
                ),
              ),
            ),
          ),
          Tap(
            label: 'Take $name away',
            onTap: onAway,
            child: Icon(Ph.x, size: 16, color: p.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _Do extends StatelessWidget {
  const _Do(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GlassButton(icon: icon, label: label, size: 44, onTap: onTap);
}
