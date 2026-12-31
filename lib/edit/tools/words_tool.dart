import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/look/extras.dart';
import '../../core/look/pieces.dart';
import '../../core/paper.dart';
import '../../core/widgets/rail.dart';
import 'colour_tools.dart' show Hint;
import 'knobs.dart';

/// The ten typefaces, by their names in the recipe.
const typefaces = {
  'sans': 'Plain', 'serif': 'Serif', 'round': 'Round', 'tall': 'Tall', 'script': 'Script', 'hand': 'Hand', //
  'typewriter': 'Typewriter', 'mono': 'Recorder', 'groove': 'Groove', 'pixel': 'Pixel',
};

const _inks = {
  '#ffffff': 'White', '#17161a': 'Black', '#f3ead6': 'Cream', '#ff4a3a': 'Red', '#ff9a3c': 'Orange', //
  '#ffd84a': 'Yellow', '#4fc07a': 'Green', '#4a9dff': 'Blue', '#c98aff': 'Violet', '#ff8fc0': 'Pink',
};

/// Own words on the picture or its paper. They stand in the frame part of a recipe, and a finger moves them.
class WordsTool extends ConsumerStatefulWidget {
  const WordsTool({super.key, required this.frame, required this.onChanged});
  final Part? frame;
  final void Function(String what, Part? to) onChanged;

  @override
  ConsumerState<WordsTool> createState() => _WordsToolState();
}

class _WordsToolState extends ConsumerState<WordsTool> {
  late int _open = _all.length - 1;
  late final _text = TextEditingController(text: _now?['text'] as String? ?? '');

  List<Part> get _all => [for (final w in (widget.frame?['words'] as List?) ?? const []) w as Part];
  Part? get _now => _open >= 0 && _open < _all.length ? _all[_open] : null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _aim());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _aim() {
    if (mounted) ref.read(targetProvider.notifier).aim(_now == null ? null : 'words $_open');
  }

  void _put(String what, List<Part> to) {
    final f = {...?widget.frame}..remove('words');
    if (to.isNotEmpty) f['words'] = to;
    f['kind'] ??= 'none';
    // Without paper and words there is no frame at all.
    widget.onChanged(what, f.length == 1 && f['kind'] == 'none' ? null : f);
  }

  void _change(String what, String key, Object? v) {
    if (_now case final n?) _put(what, [..._all]..[_open] = n.with_(key, v));
  }

  void _type(String t) {
    if (t.trim().isEmpty) return;
    if (_now != null) return _change('Words', 'text', t);
    // New words look like the last ones.
    final last = _all.lastOrNull;
    setState(() => _open = _all.length);
    _put('Words', [
      ..._all,
      {
        'text': t,
        'ink': last?['ink'] ?? '#ffffff',
        'at': [0.5, 0.82],
        'size': last?['size'] ?? 0.1,
        'font': last?['font'] ?? 'sans',
      },
    ]);
    WidgetsBinding.instance.addPostFrameCallback((_) => _aim());
  }

  void _openAt(int i) {
    setState(() => _open = i);
    _text.text = _now?['text'] as String? ?? '';
    _aim();
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final now = _now;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (all.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 6,
              children: [
                for (final (i, w) in all.indexed)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: ToolButton(
                      Ph.textT,
                      '${w['text']}'.replaceAll('\n', ' '),
                      on: i == _open,
                      onTap: () => _openAt(i),
                    ),
                  ),
                ToolButton(Ph.plus, 'More words', onTap: now == null ? null : () => _openAt(-1)),
              ],
            ),
          ),
        const SizedBox(height: 8),
        YfField(
          controller: _text,
          hint: now == null ? 'Write something' : 'Your words',
          onChanged: _type,
          trailing: now == null
              ? null
              : YfIconButton(
                  label: 'Take these words away',
                  icon: Ph.trash,
                  onTap: () {
                    _put('Words taken away', [...all]..removeAt(_open));
                    _openAt(-1);
                  },
                ),
        ),
        if (now == null)
          const Hint('They appear on the photo. Move them with a finger, make them larger with two.')
        else ...[
          const SizedBox(height: 8),
          Chips<String>(
            label: 'Typeface',
            values: typefaces,
            selected: (now['font'] as String?) ?? 'hand',
            onTap: (f) => _change('Typeface', 'font', f),
          ),
          Dots(
            label: 'Ink',
            colours: Dots.of(_inks),
            selected: now['ink'] as String?,
            onTap: (c) => _change('Ink', 'ink', c),
          ),
          Rail(
            label: 'Size',
            value: now.number('size', 0.1).clamp(0.02, 0.5),
            usual: 0.1,
            min: 0.02,
            max: 0.5,
            onChanged: (v) => _change('Size of words', 'size', tidy(v)),
          ),
          Rail(
            label: 'Turn',
            value: now.number('angle').clamp(-180, 180),
            min: -180,
            max: 180,
            says: (v) => '${v.round()}°',
            onChanged: (v) => _change('Words turned', 'angle', tidy(v)),
          ),
          for (final (i, name) in const [(0, 'Across'), (1, 'Down')])
            Rail(
              label: name,
              value: ((now['at'] as List?)?[i] as num? ?? 0.5).toDouble().clamp(0, 1),
              usual: 0.5,
              onChanged: (v) => _change('Words moved', 'at', [...(now['at']! as List)]..[i] = tidy(v)),
            ),
        ],
      ],
    );
  }
}
