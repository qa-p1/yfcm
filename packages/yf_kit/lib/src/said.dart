import 'package:material_ui/material_ui.dart';

/// Turns the English of the code into the language of the screen. An app that speaks others puts its own way in here.
abstract final class YfWords {
  static String Function(String english) say = _asItIs;
  static String _asItIs(String s) => s;

  /// The same for a text that may be missing.
  static String? of(String? s) => s == null ? null : say(s);
}

/// Words of the app on the screen, in the language of the person. A name that somebody gave to a thing is a plain [Text].
class YfText extends StatelessWidget {
  const YfText(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.softWrap,
    this.overflow,
    this.maxLines,
    this.textScaler,
    this.semanticsLabel,
    this.textDirection,
    this.textHeightBehavior,
    this.strutStyle,
  });
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final bool? softWrap;
  final TextOverflow? overflow;
  final int? maxLines;
  final TextScaler? textScaler;
  final String? semanticsLabel;
  final TextDirection? textDirection;
  final TextHeightBehavior? textHeightBehavior;
  final StrutStyle? strutStyle;

  @override
  Widget build(BuildContext context) => Text(
    YfWords.say(data),
    style: style,
    textAlign: textAlign,
    softWrap: softWrap,
    overflow: overflow,
    maxLines: maxLines,
    textScaler: textScaler,
    semanticsLabel: YfWords.of(semanticsLabel),
    textDirection: textDirection,
    textHeightBehavior: textHeightBehavior,
    strutStyle: strutStyle,
  );
}
