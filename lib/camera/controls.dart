import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/looks.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';
import 'colours.dart';
import 'tools.dart';

/// The glass panel over the lower part of the page. The picture stays visible above it.
class Controls extends ConsumerStatefulWidget {
  const Controls({super.key, required this.onClose});
  final VoidCallback onClose;

  @override
  ConsumerState<Controls> createState() => _ControlsState();
}

class _ControlsState extends ConsumerState<Controls> {
  /// The tool whose choices are open.
  String _open = 'flash';

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    ref.watch(shooterProvider.select((s) => (s.side, s.lenses, s.capture.runs)));
    final now = ref.read(shooterProvider);
    final here = [
      for (final t in tools)
        if (t.here(now)) t,
    ];
    final open = here.where((t) => t.id == _open).firstOrNull ?? here.first;
    final turned = ref.watch(shooterProvider.select((s) => s.capture.turned));
    final p = context.yf;
    return GestureDetector(
      onVerticalDragEnd: (d) {
        if (d.velocity.pixelsPerSecond.dy > 200) widget.onClose();
      },
      child: Glass(
        radius: 28,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Tap(
                label: 'Close the controls',
                onTap: widget.onClose,
                child: Icon(Ph.caretDown, size: 20, color: p.inkSoft),
              ),
              const _Light(),
              const _Strength(),
              const SizedBox(height: 8),
              Text(open.name, style: YfType.caption.copyWith(color: p.inkSoft)),
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 6,
                  children: [
                    for (final c in open.choices.entries)
                      Tap(
                        label: '${open.name}, ${c.value}',
                        selected: open.at(settings) == c.key,
                        round: 14,
                        tip: false,
                        onTap: () => open.put(ref, c.key),
                        child: AnimatedContainer(
                          duration: pace(context, 160),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            color: open.at(settings) == c.key ? p.accent : p.ink.withValues(alpha: 0.08),
                          ),
                          child: Text(
                            c.value,
                            style: YfType.strong.copyWith(color: open.at(settings) == c.key ? p.onAccent : p.ink),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, box) {
                  final columns = (box.maxWidth / 84).floor().clamp(3, 8);
                  return Wrap(
                    runSpacing: 8,
                    children: [
                      for (final t in here)
                        SizedBox(
                          width: box.maxWidth / columns,
                          child: Column(
                            children: [
                              GlassButton(
                                icon: t.icon(t.at(settings)),
                                label: t.name,
                                value: t.says(settings),
                                quarters: turned,
                                on: t.id == open.id || t.differs(settings),
                                onTap: () {
                                  setState(() => _open = t.id);
                                  // Two choices need no second tap.
                                  if (t.choices.length == 2) t.next(ref);
                                },
                              ),
                              const SizedBox(height: 4),
                              ExcludeSemantics(
                                child: Text(
                                  t.differs(settings) ? t.says(settings) : t.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: YfType.small.copyWith(color: t.differs(settings) ? CameraColours.lamp : p.ink),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Light extends ConsumerWidget {
  const _Light();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ev = ref.watch(shooterProvider.select((s) => s.ev));
    return Rail(
      label: 'Light',
      value: ev,
      min: -3,
      max: 3,
      says: (v) => v.abs() < 0.05 ? '0' : '${v > 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)}',
      onChanged: ref.read(shooterProvider.notifier).light,
    );
  }
}

/// How much of the camera's look is on the picture.
class _Strength extends ConsumerWidget {
  const _Strength();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(chosenProvider);
    if (c == null) return const SizedBox();
    final all = ref.setting(tweaks);
    final v = Tweak.of(ref.watch(settingsProvider), c.id).at('strength').clamp(0.0, 1.0);
    return Rail(
      label: 'Strength of ${c.name}',
      value: v,
      usual: 1,
      says: (v) => '${(v * 100).round()}%',
      onChanged: (to) => ref.remember(tweaks, {
        ...all,
        c.id: {...?(all[c.id] as Map<String, Object?>?), 'strength': (to * 100).round() / 100},
      }),
    );
  }
}
