import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/edits.dart';
import '../../core/look/extras.dart';
import '../../core/paper.dart';
import '../../core/recipe.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/rail.dart';

/// How a tool changes the photo: what it is called in the history, and the new recipe.
typedef Touch = void Function(String what, Recipe to);

String signed(double v) => v == 0 ? '0' : '${v > 0 ? '+' : '−'}${(v.abs() * 100).round()}';
String steps(double v) => v == 0 ? '0' : '${v > 0 ? '+' : '−'}${v.abs().toStringAsFixed(2)}';

double tidy(double v) => (v * 1000).round() / 1000;

/// One slider for one word of an edit.
@immutable
class Knob {
  const Knob(this.word, this.label, {this.min = -1, this.max = 1, this.colours, this.says});
  final String word;
  final String label;
  final double min;
  final double max;
  final List<Color>? colours;
  final String Function(double)? says;
}

const lightKnobs = [
  Knob('ev', 'Exposure', min: -4, max: 4, says: steps),
  Knob('brilliance', 'Brilliance'),
  Knob('highlights', 'Highlights'),
  Knob('shadows', 'Shadows'),
  Knob('contrast', 'Contrast'),
  Knob('white', 'White'),
  Knob('black', 'Black'),
];
const colourKnobs = [
  Knob('warmth', 'Warmth', colours: Paper.warmth),
  Knob('tint', 'Tint', colours: Paper.tint),
  Knob('saturation', 'Saturation'),
  Knob('vibrance', 'Vibrance'),
];
const detailKnobs = [
  Knob('sharp', 'Sharpness', min: 0),
  Knob('texture', 'Texture'),
  Knob('clarity', 'Clarity'),
  Knob('haze', 'Take haze away'),
  Knob('noise', 'Less noise', min: 0),
  Knob('colour_noise', 'Less colour noise', min: 0),
  Knob('skin', 'Smooth skin', min: 0),
];
const lensKnobs = [
  Knob('bend', 'Straighten bent lines'),
  Knob('corners', 'Light in the corners'),
  Knob('red', 'Red edges'),
  Knob('blue', 'Blue edges'),
];

/// Sliders for a part of an edit.
class Knobs extends StatelessWidget {
  const Knobs({super.key, required this.knobs, required this.value, required this.onChanged});
  final List<Knob> knobs;
  final Part value;

  /// The name of the slider, and the part with its new number. A number of nothing leaves no trace.
  final void Function(String label, Part to) onChanged;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final k in knobs)
        Rail(
          key: ValueKey(k.word),
          label: k.label,
          value: value.number(k.word).clamp(k.min, k.max).toDouble(),
          min: k.min,
          max: k.max,
          colours: k.colours,
          says: k.says ?? signed,
          onChanged: (v) => onChanged(k.label, value.with_(k.word, tidy(v) == 0 ? null : tidy(v))),
        ),
    ],
  );
}

/// The sliders of one word of `edit`.
class EditKnobs extends StatelessWidget {
  const EditKnobs({super.key, required this.word, required this.knobs, required this.recipe, required this.touch});
  final String word;
  final List<Knob> knobs;
  final Recipe recipe;
  final Touch touch;

  @override
  Widget build(BuildContext context) => Knobs(
    knobs: knobs,
    value: recipe.edit.inner(word) ?? const {},
    onChanged: (label, to) => touch(label, recipe.withEdit(word, to)),
  );
}

/// A small button with an icon and a word, for what a tool can do.
class ToolButton extends StatelessWidget {
  const ToolButton(this.icon, this.label, {super.key, required this.onTap, this.on = false, this.wide = true});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool on;

  /// With its word beside the icon.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final ink = onTap == null ? p.inkFaint : (on ? p.onAccent : p.ink);
    return Tap(
      label: label,
      selected: on ? true : null,
      round: 14,
      tip: !wide,
      onTap: onTap,
      child: AnimatedContainer(
        duration: pace(context, 160),
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        padding: EdgeInsets.symmetric(horizontal: wide ? 14 : 8, vertical: 8),
        decoration: BoxDecoration(
          color: on ? p.accent : p.ink.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Icon(icon, size: 20, color: ink),
            if (wide)
              Flexible(
                child: YfText(label, style: YfType.strong.copyWith(color: ink)),
              ),
          ],
        ),
      ),
    );
  }
}
