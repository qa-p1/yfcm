import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/widgets/glass.dart';

/// Four digits. `onDone` says whether they were right; if not, the dots shake their head and it begins again.
class Keypad extends StatefulWidget {
  const Keypad({super.key, required this.title, this.says, required this.onDone});
  final String title;
  final String? says;
  final bool Function(String digits) onDone;

  @override
  State<Keypad> createState() => _KeypadState();
}

class _KeypadState extends State<Keypad> with SingleTickerProviderStateMixin {
  String _typed = '';
  late final _no = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));

  @override
  void dispose() {
    _no.dispose();
    super.dispose();
  }

  void _type(String d) {
    if (_typed.length >= 4) return;
    setState(() => _typed += d);
    if (_typed.length < 4) return;
    if (!widget.onDone(_typed)) {
      HapticFeedback.heavyImpact();
      if (!context.yfCalm) unawaited(_no.forward(from: 0));
    }
    // The next number, or the same one again.
    setState(() => _typed = '');
  }

  void _back() {
    if (_typed.isNotEmpty) setState(() => _typed = _typed.substring(0, _typed.length - 1));
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    final c = e.character;
    if (c == null || !RegExp(r'^\d$').hasMatch(c)) return KeyEventResult.ignored;
    _type(c);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    Widget key(String d) => Tap(
      label: d,
      tip: false,
      onTap: () => _type(d),
      child: Container(
        width: 72,
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: p.ink.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(16)),
        child: YfText(d, style: YfType.heading.copyWith(color: p.ink)),
      ),
    );
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          // The sheet is as wide as the page.
          const SizedBox(width: double.infinity),
          YfText(
            widget.title,
            textAlign: TextAlign.center,
            style: YfType.heading.copyWith(color: p.ink),
          ),
          if (widget.says case final s?)
            YfText(
              s,
              textAlign: TextAlign.center,
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
          Semantics(
            container: true,
            label: YfWords.of('${_typed.length} of 4 digits'),
            liveRegion: true,
            child: AnimatedBuilder(
              animation: _no,
              builder: (context, child) =>
                  Transform.translate(offset: Offset(sin(_no.value * pi * 5) * 12 * (1 - _no.value), 0), child: child),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 14,
                  children: [
                    for (var i = 0; i < 4; i++)
                      AnimatedContainer(
                        duration: pace(context, 120),
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _typed.length ? p.accent : p.accent.withValues(alpha: 0),
                          border: Border.all(color: i < _typed.length ? p.accent : p.inkFaint, width: 2),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          for (final row in const ['123', '456', '789'])
            Row(mainAxisSize: MainAxisSize.min, spacing: 12, children: [for (final d in row.split('')) key(d)]),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              const SizedBox(width: 72),
              key('0'),
              Tap(
                label: 'Take back a digit',
                tip: false,
                onTap: _back,
                child: SizedBox(width: 72, height: 56, child: Icon(Ph.backspace, size: 24, color: p.inkSoft)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
