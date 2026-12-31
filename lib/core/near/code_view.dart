import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../bridge/api/near.dart';
import '../paper.dart';
import '../words.dart';
import 'code.dart';

/// The code of this device: a picture to scan, and nine digits to type.
class NearCodeView extends StatelessWidget {
  const NearCodeView(this.code, {super.key, this.size = 220});
  final NearCode code;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final squares = nearCode(text: code.link);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 14,
      children: [
        if (squares != null)
          Semantics(
            image: true,
            label: YfWords.of('Code to scan with the other device'.t),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: CustomPaint(size: Size.square(size), painter: _Squares(squares.side, squares.dark)),
            ),
          ),
        Semantics(
          // One digit after the other, or a reader makes a number out of them.
          label: code.typed.split('').where((c) => c != ' ').join(' '),
          child: ExcludeSemantics(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: YfText(code.typed, style: YfType.number.copyWith(color: p.ink, fontSize: 34, letterSpacing: 2)),
            ),
          ),
        ),
      ],
    );
  }
}

class _Squares extends CustomPainter {
  const _Squares(this.side, this.dark);
  final int side;
  final List<int> dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Paper.white);
    // Readers need a white rim of four squares.
    final k = size.width / (side + 8);
    final ink = Paint()
      ..color = Paper.black
      ..isAntiAlias = false;
    for (var i = 0; i < dark.length; i++) {
      if (dark[i] == 0) continue;
      canvas.drawRect(Rect.fromLTWH((i % side + 4) * k, (i ~/ side + 4) * k, k + 0.3, k + 0.3), ink);
    }
  }

  @override
  bool shouldRepaint(_Squares old) => old.side != side || old.dark != dark;
}

/// Nine places for the digits of the other device. Calls [onCode] with the last one, or when a code is pasted.
class NearCodeField extends StatefulWidget {
  const NearCodeField({super.key, required this.onCode, this.busy = false});
  final ValueChanged<NearCode> onCode;
  final bool busy;

  @override
  State<NearCodeField> createState() => _NearCodeFieldState();
}

class _NearCodeFieldState extends State<NearCodeField> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String now) {
    setState(() {});
    final code = NearCode.read(now);
    if (code == null || widget.busy) return;
    unawaited(HapticFeedback.selectionClick());
    widget.onCode(code);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final digits = _text.text;
    return Semantics(
      textField: true,
      label: YfWords.of('The nine digits of the other device'.t),
      value: YfWords.of(digits),
      onTap: _focus.requestFocus,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _focus.requestFocus,
          child: Stack(
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final wide = ((box.maxWidth - 6 * 4 - 2 * 16) / 9).clamp(18.0, 40.0);
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < 9; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          width: wide,
                          height: 54,
                          margin: EdgeInsetsDirectional.only(end: i == 8 ? 0 : (i % 3 == 2 ? 16 : 4)),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              width: 2,
                              color: i == digits.length && _focus.hasFocus ? p.accent : p.line,
                            ),
                          ),
                          child: FittedBox(
                            child: YfText(
                              i < digits.length ? digits[i] : '',
                              style: YfType.number.copyWith(color: p.ink, fontSize: 24),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              // The real field lies over it and is not seen, so that the keyboard, paste and corrections are those of the system.
              Positioned.fill(
                child: Opacity(
                  opacity: 0,
                  child: TextField(
                    controller: _text,
                    focusNode: _focus,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    showCursor: false,
                    enableInteractiveSelection: false,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
                    onChanged: _changed,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
