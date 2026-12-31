import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../paper.dart';
import 'extras.dart';
import 'pieces.dart';

/// The date in the corner and the words at the edge.
class StampEditor extends ConsumerStatefulWidget {
  const StampEditor({super.key, required this.value, required this.onChanged});
  final Part? value;
  final ValueChanged<Part?> onChanged;

  @override
  ConsumerState<StampEditor> createState() => _StampEditorState();
}

class _StampEditorState extends ConsumerState<StampEditor> {
  late final _words = TextEditingController(text: _line['words'] as String? ?? '');

  Part? get _value => widget.value;
  Part get _line => _value?.inner('line') ?? const {};
  bool get _on => _value != null && _value!['off'] != true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _aim());
  }

  @override
  void didUpdateWidget(StampEditor old) {
    super.didUpdateWidget(old);
    final now = _line['words'] as String? ?? '';
    if (now != _words.text && old.value != widget.value && now.trim() != _words.text.trim()) _words.text = now;
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _aim() {
    if (mounted) ref.read(targetProvider.notifier).aim('stamp');
  }

  void _style(String s) {
    final v = _value;
    if (s == 'none') {
      // The words stay when only the date goes.
      widget.onChanged(_hasLine(_line) ? {...v!, 'off': true} : null);
    } else {
      widget.onChanged({
        for (final e in (v ?? const <String, Object?>{}).entries)
          if (e.key != 'off' && e.key != 'colour') e.key: e.value,
        'style': s,
      });
    }
  }

  static bool _hasLine(Part l) =>
      (l['words'] as String? ?? '').trim().isNotEmpty || l['camera'] == true || l['facts'] == true;

  void _put(String key, Object? to) {
    final line = _line.with_(key, to);
    final v = _value ?? const {'style': 'orange', 'off': true};
    if (_hasLine(line)) {
      widget.onChanged({...v, 'line': line});
    } else {
      widget.onChanged(v['off'] == true ? null : v.with_('line', null));
    }
  }

  Future<void> _date() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_value?['date'] as String? ?? '') ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(2199, 12, 31),
    );
    if (d == null || !mounted || _value == null) return;
    widget.onChanged({..._value!, 'date': Extras.when(DateTime(d.year, d.month, d.day, now.hour, now.minute))});
  }

  @override
  Widget build(BuildContext context) {
    final v = _value;
    final own = v?['date'] as String?;
    final tape = v?['style'] == 'tape';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Chips<String>(
          label: 'Date',
          values: const {
            'none': 'No date',
            'orange': 'Orange',
            'white': 'White',
            'green': 'Green',
            'pink': 'Pink',
            'tape': 'Recorder',
          },
          selected: _on ? (v!['style'] as String? ?? 'orange') : 'none',
          onTap: _style,
        ),
        if (_on) ...[
          if (!tape)
            Specs(
              specs: const [
                Tone('colour', 'Another colour', Paper.lamps, first: 'Its own'),
                Pick('written', 'Written', {
                  'year': "'26 12 30",
                  'day': "30 12 '26",
                  'month': "12 30 '26",
                  'long': '30.12.2026',
                  'word': 'Dec 30 2026',
                  'time': '30 20:14',
                }),
              ],
              value: v!,
              onChanged: widget.onChanged,
            ),
          if (!tape)
            Named(
              label: 'Place',
              child: Chips<String>(
                label: 'Place',
                values: const {
                  'right': 'Right',
                  'left': 'Left',
                  'middle': 'Middle',
                  'top right': 'Top right',
                  'top left': 'Top left',
                },
                selected: v!['at'] == null ? (v['place'] as String? ?? 'right') : null,
                onTap: (p) => widget.onChanged(v.with_('at', null).with_('place', p)),
              ),
            ),
          Specs(
            specs: [
              Slide('size', 'Size', usual: 1, min: 0.5, says: (s) => '${(s * 100).round()}%', max: 3),
              if (!tape) const Slide('glow', 'Glow'),
            ],
            value: v!,
            onChanged: widget.onChanged,
          ),
          Named(
            label: 'Which day',
            child: Chips<bool>(
              label: 'Which day',
              values: {false: 'Of the photo', true: own == null ? 'Another day' : own.split('T').first},
              selected: own != null,
              onTap: (any) => any ? unawaited(_date()) : widget.onChanged(v.with_('date', null)),
            ),
          ),
        ],
        Named(
          label: 'Words at the edge',
          child: YfField(controller: _words, hint: 'A place, a name, anything', onChanged: (t) => _put('words', t)),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            SwitchChip(
              'Name of the camera',
              on: _line['camera'] == true,
              onTap: (o) => _put('camera', o ? true : null),
            ),
            SwitchChip(
              'Lens, light and time',
              on: _line['facts'] == true,
              onTap: (o) => _put('facts', o ? true : null),
            ),
          ],
        ),
        if (_line['facts'] == true)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: YfText(
              'These come onto the photo when it is taken.',
              style: YfType.caption.copyWith(color: context.yf.inkSoft),
            ),
          ),
        if (_hasLine(_line))
          Named(
            label: 'Edge',
            child: Chips<String>(
              label: 'Edge',
              values: const {'bottom': 'Bottom', 'top': 'Top', 'left': 'Left', 'right': 'Right'},
              selected: _line['side'] as String? ?? 'bottom',
              onTap: (s) => _put('side', s),
            ),
          ),
      ],
    );
  }
}
