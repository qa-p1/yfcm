import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../paper.dart';
import '../widgets/glass.dart';
import '../widgets/rail.dart';
import 'extras.dart';

/// What a finger on the picture moves right now: `prism`, `mirrors`, `tilt`, `graded`, `stamp`, `sticker 2`, `words 0`,
/// or `ink` while it writes. Null when the picture is only a picture.
class Target extends Notifier<String?> {
  @override
  String? build() => null;
  void aim(String? at) => state = at;

  /// The editor is gone.
  void done() {
    if (ref.mounted) state = null;
  }
}

final targetProvider = NotifierProvider<Target, String?>(Target.new);

/// Words to choose from, in a row that goes on to the side.
class Chips<T> extends StatelessWidget {
  const Chips({
    super.key,
    required this.label,
    required this.values,
    required this.selected,
    required this.onTap,
    this.lit,
  });

  /// What is chosen here, for screen readers.
  final String label;
  final Map<T, String> values;
  final T? selected;
  final ValueChanged<T> onTap;

  /// Those that are at work, when it can be more than the selected one.
  final Set<T>? lit;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 6,
        children: [
          for (final e in values.entries)
            Tap(
              label: '$label, ${e.value}',
              value: lit == null ? null : (lit!.contains(e.key) ? 'On' : 'Off'),
              selected: e.key == selected,
              round: 14,
              tip: false,
              onTap: () => onTap(e.key),
              child: AnimatedContainer(
                duration: pace(context, 160),
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: e.key == selected && (lit?.contains(e.key) ?? true)
                      ? p.accent
                      : (lit?.contains(e.key) ?? false)
                      ? p.accentSoft
                      : p.ink.withValues(alpha: 0.08),
                ),
                child: YfText(
                  e.value,
                  style: YfType.strong.copyWith(
                    color: e.key == selected && (lit?.contains(e.key) ?? true)
                        ? p.onAccent
                        : (lit?.contains(e.key) ?? false)
                        ? p.accentText
                        : p.ink,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A word that is on or off.
class SwitchChip extends StatelessWidget {
  const SwitchChip(this.label, {super.key, required this.on, required this.onTap});
  final String label;
  final bool on;
  final ValueChanged<bool> onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Tap(
      label: label,
      value: on ? 'On' : 'Off',
      selected: on,
      round: 14,
      tip: false,
      onTap: () => onTap(!on),
      child: AnimatedContainer(
        duration: pace(context, 160),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: on ? p.accentSoft : p.ink.withValues(alpha: 0.08),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Icon(on ? Ph.check : Ph.plus, size: 16, color: on ? p.accentText : p.inkSoft),
            Flexible(
              child: YfText(label, style: YfType.strong.copyWith(color: on ? p.accentText : p.ink)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Round colours to choose from. A name says each of them.
class Dots extends StatelessWidget {
  const Dots({
    super.key,
    required this.label,
    required this.colours,
    required this.selected,
    required this.onTap,
    this.first,
  });
  final String label;
  final Map<String, (String, Color)> colours;
  final String? selected;
  final ValueChanged<String?> onTap;

  /// The word for no colour of one's own, or null when there is always one.
  final String? first;

  static Map<String, (String, Color)> of(Map<String, String> named) => {
    for (final e in named.entries) e.key: (e.value, Paper.read(e.key)),
  };

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    Widget dot(String name, bool on, Widget inside, VoidCallback tap) => Tap(
      label: '$label, $name',
      selected: on,
      onTap: tap,
      child: AnimatedContainer(
        duration: pace(context, 160),
        width: 40,
        height: 40,
        padding: EdgeInsets.all(on ? 4 : 5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: on ? p.accent : p.ink.withValues(alpha: 0), width: 2),
        ),
        child: inside,
      ),
    );
    return Named(
      label: label,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (first case final word?)
              dot(
                word,
                selected == null,
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: p.ink.withValues(alpha: 0.35)),
                  ),
                  child: Icon(Ph.prohibit, size: 18, color: p.inkSoft),
                ),
                () => onTap(null),
              ),
            for (final e in colours.entries)
              dot(
                e.value.$1,
                e.key == selected,
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: e.value.$2,
                    border: Border.all(color: p.ink.withValues(alpha: 0.25), width: 0.5),
                  ),
                ),
                () => onTap(e.key),
              ),
          ],
        ),
      ),
    );
  }
}

/// A small heading over a row.
class Named extends StatelessWidget {
  const Named({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox(height: 8),
      ExcludeSemantics(
        child: YfText(label, style: YfType.caption.copyWith(color: context.yf.inkSoft)),
      ),
      const SizedBox(height: 4),
      child,
    ],
  );
}

// ---- an effect as a few words, so that all of them look and feel the same

/// One control for a value of a part. `key` is its name, or `star.long` for a value inside of another part.
sealed class Spec {
  const Spec(this.key, this.label);
  final String key;
  final String label;

  Object? read(Part p) {
    final way = key.split('.');
    final first = p[way.first];
    return way.length == 1 ? first : (first is Part ? first[way.last] : null);
  }

  Part write(Part p, Object? v) {
    final way = key.split('.');
    if (way.length == 1) return p.with_(key, v);
    return p.with_(way.first, (p.inner(way.first) ?? const {}).with_(way.last, v));
  }
}

class Slide extends Spec {
  const Slide(super.key, super.label, {this.usual = 0.5, this.min = 0, this.max = 1, this.says, this.step});
  final double usual;
  final double min;
  final double max;
  final String Function(double)? says;

  /// Whole steps, for numbers of rays and mirrors.
  final double? step;
}

class Pick extends Spec {
  const Pick(super.key, super.label, this.values);
  final Map<Object, String> values;
}

class Tone extends Spec {
  const Tone(super.key, super.label, this.colours, {this.first});
  final Map<String, String> colours;
  final String? first;
}

/// The controls of [specs], one under the other.
class Specs extends StatelessWidget {
  const Specs({super.key, required this.specs, required this.value, required this.onChanged});
  final List<Spec> specs;
  final Part value;
  final ValueChanged<Part> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final s in specs)
        switch (s) {
          Slide() => Rail(
            key: ValueKey(s.key),
            label: s.label,
            value: ((s.read(value) as num?) ?? s.usual).toDouble().clamp(s.min, s.max).toDouble(),
            usual: s.usual,
            min: s.min,
            max: s.max,
            says: s.says ?? (s.max > 2 ? (v) => '${v.round()}' : null),
            onChanged: (v) {
              final k = s.step;
              final to = k == null ? (v * 1000).round() / 1000 : (v / k).round() * k;
              if (to != s.read(value)) onChanged(s.write(value, k == 1 ? to.round() : to));
            },
          ),
          Pick() => Named(
            label: s.label,
            child: Chips<Object>(
              label: s.label,
              values: s.values,
              selected: s.values.keys.firstWhere(
                (k) => k is List ? '$k' == '${s.read(value)}' : k == s.read(value),
                orElse: () => s.values.keys.first,
              ),
              onTap: (v) => onChanged(s.write(value, v)),
            ),
          ),
          Tone() => Dots(
            label: s.label,
            colours: Dots.of(s.colours),
            selected: s.read(value) as String?,
            first: s.first,
            onTap: (v) => onChanged(s.write(value, v)),
          ),
        },
    ],
  );
}

/// One thing that can be on or off, with its controls.
class Effect {
  const Effect(this.name, {required this.on, required this.specs, this.target});
  final String name;

  /// What stands in the recipe right after it was turned on.
  final Part on;
  final List<Spec> specs;

  /// What a finger on the picture moves while this one is open.
  final String? target;

  bool isOn(Part p) => on.keys.any((k) {
    final v = p[k];
    return v != null && v != 0 && v != false;
  });
  Part without(Part p) => {
    for (final e in p.entries)
      if (!on.containsKey(e.key)) e.key: e.value,
  };
}

/// A row of effects, and the controls of the open one. One tap turns an effect on and opens it, the next one turns it off.
class EffectsEditor extends ConsumerStatefulWidget {
  const EffectsEditor({
    super.key,
    required this.label,
    required this.effects,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final List<Effect> effects;
  final Part? value;

  /// Null when nothing is on any more.
  final ValueChanged<Part?> onChanged;

  @override
  ConsumerState<EffectsEditor> createState() => _EffectsEditorState();
}

class _EffectsEditorState extends ConsumerState<EffectsEditor> {
  Effect? _open;

  Part get _value => widget.value ?? const {};

  @override
  void initState() {
    super.initState();
    _open = widget.effects.where((e) => e.isOn(_value)).firstOrNull;
    if (_open?.target != null) WidgetsBinding.instance.addPostFrameCallback((_) => _aim());
  }

  void _aim() {
    if (mounted) ref.read(targetProvider.notifier).aim(_open?.target);
  }

  void _tap(Effect e) {
    final on = e.isOn(_value);
    if (on && _open == e) {
      final left = e.without(_value);
      widget.onChanged(left.isEmpty ? null : left);
      setState(() => _open = null);
    } else {
      if (!on) widget.onChanged({..._value, ...e.on});
      setState(() => _open = e);
    }
    _aim();
  }

  @override
  Widget build(BuildContext context) {
    final open = _open;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Chips<Effect>(
          label: widget.label,
          values: {for (final e in widget.effects) e: e.name},
          selected: open,
          lit: {
            for (final e in widget.effects)
              if (e.isOn(_value)) e,
          },
          onTap: _tap,
        ),
        AnimatedSize(
          duration: pace(context, 220),
          curve: YfMotion.curve,
          alignment: Alignment.topCenter,
          child: open == null
              ? const SizedBox(width: double.infinity)
              : Specs(key: ValueKey(open.name), specs: open.specs, value: _value, onChanged: widget.onChanged),
        ),
      ],
    );
  }
}
