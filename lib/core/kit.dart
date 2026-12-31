import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart' as kit;

export 'package:yf_kit/yf_kit.dart'
    hide
        YfPrimaryButton,
        YfQuietButton,
        YfIconButton,
        YfRow,
        YfSwitchRow,
        YfSliderRow,
        YfSection,
        YfEmpty,
        YfSegmented,
        YfChoice,
        YfTile,
        YfField,
        YfPress,
        YfPage,
        YfTopBar,
        YfPill,
        YfLive,
        showYfToast;

// The kit is the same in all yf apps and knows only English. Its parts that show words are wrapped here, so that the words
// pass one door for languages. yfcm takes the kit from this file and not from the package.

/// Turns the English of the code into the language of the screen. `words.dart` puts its way in here.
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
  });
  final String data;
  final TextStyle? style;
  final TextAlign? textAlign;
  final bool? softWrap;
  final TextOverflow? overflow;
  final int? maxLines;
  final TextScaler? textScaler;
  final String? semanticsLabel;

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
  );
}

class YfPrimaryButton extends kit.YfPrimaryButton {
  const YfPrimaryButton({
    super.key,
    required super.label,
    required super.onTap,
    super.trailing,
    super.icon,
    super.busy,
  });
  @override
  String get label => YfWords.say(super.label);
  @override
  String? get trailing => YfWords.of(super.trailing);
}

class YfQuietButton extends kit.YfQuietButton {
  const YfQuietButton({
    super.key,
    required super.label,
    required super.onTap,
    super.icon,
    super.expand,
    super.onPage,
    super.danger,
  });
  @override
  String get label => YfWords.say(super.label);
}

class YfIconButton extends kit.YfIconButton {
  const YfIconButton({
    super.key,
    required super.icon,
    required super.label,
    required super.onTap,
    super.filled,
    super.size,
    super.color,
    super.iconColor,
  });
  @override
  String get label => YfWords.say(super.label);
}

class YfRow extends kit.YfRow {
  const YfRow({super.key, required super.icon, required super.title, super.detail, super.trailing, super.onTap});
  @override
  String get title => YfWords.say(super.title);
  @override
  String? get detail => YfWords.of(super.detail);
}

class YfSwitchRow extends kit.YfSwitchRow {
  const YfSwitchRow({
    super.key,
    required super.icon,
    required super.title,
    required super.value,
    required super.onChanged,
    super.detail,
  });
  @override
  String get title => YfWords.say(super.title);
  @override
  String? get detail => YfWords.of(super.detail);
}

class YfSliderRow extends kit.YfSliderRow {
  const YfSliderRow({
    super.key,
    required super.label,
    required super.value,
    required super.onChanged,
    super.onChangeEnd,
    super.icon,
    super.min,
    super.max,
    super.unit,
    super.labelWidth,
  });
  @override
  String get label => YfWords.say(super.label);
}

class YfSection extends kit.YfSection {
  const YfSection(super.title, {super.key, super.note, super.trailing});
  @override
  String get title => YfWords.say(super.title);
  @override
  String? get note => YfWords.of(super.note);
}

class YfEmpty extends kit.YfEmpty {
  const YfEmpty({super.key, required super.icon, required super.title, required super.detail, super.action});
  @override
  String get title => YfWords.say(super.title);
  @override
  String get detail => YfWords.say(super.detail);

  /// It scrolls where there is no height for it, as over a keyboard or in a low window.
  @override
  Widget build(BuildContext context) => Center(child: SingleChildScrollView(child: super.build(context)));
}

class YfSegmented<T> extends kit.YfSegmented<T> {
  const YfSegmented({
    super.key,
    required super.values,
    required super.labels,
    required super.value,
    required super.onChanged,
  });
  @override
  List<String> get labels => [for (final s in super.labels) YfWords.say(s)];
}

class YfChoice<T> extends kit.YfChoice<T> {
  const YfChoice(super.value, super.label, {super.icon});
  @override
  String get label => YfWords.say(super.label);
}

class YfTile extends kit.YfTile {
  const YfTile({
    super.key,
    required super.label,
    required super.color,
    required super.onColor,
    required super.onTap,
    super.onLongPress,
    super.icon,
    super.detail,
    super.corner,
    super.progress,
    super.height,
    super.selected,
  });
  @override
  String get label => YfWords.say(super.label);
  @override
  String? get detail => YfWords.of(super.detail);
  @override
  String? get corner => YfWords.of(super.corner);
}

class YfField extends kit.YfField {
  const YfField({
    super.key,
    super.controller,
    super.focusNode,
    required super.hint,
    super.icon,
    super.trailing,
    super.onChanged,
    super.onSubmitted,
    super.onPage,
    super.lines,
    super.keyboard,
    super.autofocus,
    super.obscure,
  });
  @override
  String get hint => YfWords.say(super.hint);
}

class YfPress extends kit.YfPress {
  const YfPress({
    super.key,
    required super.child,
    super.onTap,
    super.onLongPress,
    super.radius,
    super.label,
    super.selected,
    super.color,
    super.haptic,
  });
  @override
  String? get label => YfWords.of(super.label);
}

class YfPage extends kit.YfPage {
  const YfPage({
    super.key,
    super.title,
    super.actions,
    super.back,
    super.maxWidth,
    super.bottom,
    super.children,
    super.itemCount,
    super.itemBuilder,
    super.itemGap,
  });
  @override
  String? get title => YfWords.of(super.title);
}

class YfTopBar extends kit.YfTopBar {
  const YfTopBar({super.key, required super.title, super.back, super.actions});
  @override
  String get title => YfWords.say(super.title);
}

class YfPill extends kit.YfPill {
  const YfPill(super.label, {super.key, super.icon, super.accent, super.onPicture});
  @override
  String get label => YfWords.say(super.label);
}

class YfLive extends kit.YfLive {
  const YfLive(super.label, {super.key});
  @override
  String get label => YfWords.say(super.label);
}

void showYfToast(BuildContext context, String text, {String? action, VoidCallback? onAction}) =>
    kit.showYfToast(context, YfWords.say(text), action: YfWords.of(action), onAction: onAction);
