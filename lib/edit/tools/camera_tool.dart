import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/cameras.dart';
import '../../core/easel.dart';
import '../../core/edits.dart';
import '../../core/log.dart';
import '../../core/looks.dart';
import '../../core/look/extras.dart';
import '../../core/recipe.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/rail.dart';
import 'knobs.dart';

/// All cameras on this very photo: hearts first, then the rest. Each shows what it would make of it.
class CameraTool extends ConsumerStatefulWidget {
  const CameraTool({super.key, required this.easel, required this.recipe, required this.taken, required this.touch});
  final Easel easel;
  final Recipe recipe;
  final DateTime taken;
  final Touch touch;

  @override
  ConsumerState<CameraTool> createState() => _CameraToolState();
}

class _CameraToolState extends ConsumerState<CameraTool> {
  late final _small = _Previews(widget.easel);
  late Recipe _base = widget.recipe;

  @override
  void didUpdateWidget(CameraTool old) {
    super.didUpdateWidget(old);
    // Another camera changes none of the small pictures, everything else does.
    if (widget.recipe.camera == old.recipe.camera && widget.recipe.edit != old.recipe.edit) _base = widget.recipe;
  }

  @override
  void dispose() {
    _small.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(camerasProvider).value ?? const <Camera>[];
    final hearts = ref.watch(heartsProvider);
    final r = widget.recipe;
    final now = all.where((c) => c.id == r.camera).firstOrNull;
    final shown = [
      ...hearts,
      for (final c in all)
        if (!hearts.contains(c)) c,
    ];
    final p = context.yf;
    final wide = MediaQuery.textScalerOf(context).scale(12) * 1.2;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 80 + wide * 1.4,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: shown.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) {
              final c = i == 0 ? null : shown[i - 1];
              final on = c == null ? now == null : c.id == r.camera;
              return Tap(
                key: ValueKey(c?.id),
                label: c == null ? 'No camera' : '${c.name}, ${c.note}',
                selected: on,
                round: 12,
                tip: false,
                onTap: () => c == null
                    ? widget.touch('No camera', _none(r, now))
                    : widget.touch(c.name, r.withCamera(c, from: now, taken: widget.taken)),
                child: SizedBox(
                  width: 72,
                  child: Column(
                    children: [
                      AnimatedContainer(
                        duration: pace(context, 160),
                        width: 72,
                        height: 72,
                        padding: EdgeInsets.all(on ? 3 : 0),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: on ? p.accent : p.accent.withValues(alpha: 0), width: 2),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(on ? 9 : 12),
                          child: _Preview(
                            _small,
                            c == null ? _none(_base, now) : _base.withCamera(c, from: now, taken: widget.taken),
                            c?.id ?? '',
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      YfText(
                        c?.name ?? 'None',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.small.copyWith(color: on ? p.accentText : p.inkSoft),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (r.camera != 'none')
          Rail(
            label: 'Strength',
            value: r.strength,
            usual: 1,
            onChanged: (v) => widget.touch('Strength', r.copyWith(strength: tidy(v))),
          ),
      ],
    );
  }

  static Recipe _none(Recipe r, Camera? from) {
    final usual = from == null
        ? const <String>{}
        : {
            for (final e in Extra.values)
              if (Usual.of(from, e) != null) e.name,
          };
    return Recipe(
      camera: 'none',
      p: const {},
      seed: r.seed,
      strength: 0,
      rest: {
        for (final e in r.rest.entries)
          if (!const {'look', 'table', 'flash'}.contains(e.key) && !usual.contains(e.key)) e.key: e.value,
      },
    );
  }
}

/// Draws the small pictures one after the other, those on the screen first.
class _Previews extends ChangeNotifier {
  _Previews(this.easel);
  final Easel easel;
  final _done = <String, (String, ui.Image)>{};
  final _wanted = <String, Recipe>{};
  bool _busy = false;
  bool _over = false;

  ui.Image? ask(String id, Recipe r) {
    final key = r.write();
    final had = _done[id];
    if (had == null || had.$1 != key) {
      // What came last is on the screen now.
      _wanted
        ..remove(id)
        ..[id] = r;
      unawaited(_work());
    }
    return had?.$2;
  }

  void leave(String id) => _wanted.remove(id);

  Future<void> _work() async {
    if (_busy || _over) return;
    _busy = true;
    await Future<void>.delayed(Duration.zero);
    while (_wanted.isNotEmpty && !_over) {
      final id = _wanted.keys.first;
      final r = _wanted.remove(id)!;
      try {
        // Paper would leave nothing of the picture at this size.
        final image = await easel.picture(r.withRest('frame', null), 168);
        if (_over) {
          image.dispose();
          break;
        }
        _done[id]?.$2.dispose();
        _done[id] = (r.write(), image);
        notifyListeners();
      } on Object catch (e) {
        if (!_over) Log.say('preview', e);
      }
    }
    _busy = false;
  }

  @override
  void dispose() {
    _over = true;
    for (final (_, i) in _done.values) {
      i.dispose();
    }
    super.dispose();
  }
}

class _Preview extends StatefulWidget {
  const _Preview(this.from, this.recipe, this.id);
  final _Previews from;
  final Recipe recipe;
  final String id;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  @override
  void dispose() {
    widget.from.leave(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.from,
    builder: (context, _) {
      final image = widget.from.ask(widget.id, widget.recipe);
      return AnimatedSwitcher(
        duration: pace(context, 200),
        child: image == null
            ? ColoredBox(color: context.yf.raised, child: const SizedBox.expand())
            : RawImage(key: const ValueKey(1), image: image, fit: BoxFit.cover, width: 72, height: 72),
      );
    },
  );
}
