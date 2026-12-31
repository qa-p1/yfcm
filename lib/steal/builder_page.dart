import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/errors.dart';
import '../core/look/editors.dart';
import '../core/look/extras.dart';
import '../core/look/frame_editor.dart';
import '../core/look/pieces.dart';
import '../core/look/stamp_editor.dart';
import '../core/looks.dart';
import '../core/own_cameras.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';
import 'bench.dart';
import 'body_choice.dart';
import 'numbers.dart';
import 'try_on.dart';

const _shapes = {
  '': 'Any shape',
  '1:1': '1:1',
  '4:5': '4:5',
  '4:3': '4:3',
  '3:2': '3:2',
  '16:9': '16:9',
  '2.39': '2.39', //
  '65:24': '65:24',
};
const _flashes = {
  'none': 'No flash',
  'hard': 'Hard',
  'soft': 'Soft',
  'screen': 'Screen',
  'lamp': 'Lamp',
  'colour': 'Coloured', //
};

/// Builds a camera with every number of the engine, from nothing or from another one, and changes those that are there.
class BuilderPage extends ConsumerStatefulWidget {
  const BuilderPage({super.key, this.own = ''});

  /// The id of an own camera to change. Empty builds a new one.
  final String own;

  @override
  ConsumerState<BuilderPage> createState() => _BuilderPageState();
}

class _BuilderPageState extends ConsumerState<BuilderPage> {
  late String _open = widget.own.isEmpty ? 'Start' : 'Light';
  late final TextEditingController _name;
  final _chips = <String, GlobalKey>{};
  bool _left = false;
  Timer? _still;

  Bench get _bench => ref.read(benchProvider(widget.own).notifier);

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: ref.read(benchProvider(widget.own)).camera.name);
  }

  @override
  void dispose() {
    _name.dispose();
    _still?.cancel();
    super.dispose();
  }

  /// For parts whose editors do not say when a finger leaves.
  void _soon() {
    _still?.cancel();
    _still = Timer(const Duration(milliseconds: 600), () => mounted ? _bench.settle() : null);
  }

  void _part(String key, Object? v) {
    _bench.put(key, v is Map && v.isEmpty ? null : v);
    _soon();
  }

  List<(String, IconData)> _groups(BenchState s) => [
    if (s.own == null) ('Start', Ph.flag),
    for (final (name, icon, _) in knobGroups) (name, icon),
    ('Glass', Ph.sunglasses),
    ('Texture', Ph.grains),
    ('Date', Ph.calendarBlank),
    ('Frame', Ph.frameCorners),
    ('Flash', Ph.lightning),
    ('Body', Ph.camera),
  ];

  /// Which groups do something, for the small dots.
  bool _on(BenchState s, String group) => switch (group) {
    'Start' => false,
    'Glass' || 'Texture' || 'Frame' => s.json[group.toLowerCase()] != null,
    'Date' => s.json['stamp'] != null,
    'Flash' => (s.json['flash'] ?? 'none') != 'none' || s.json['aspect'] != null,
    'Body' => false,
    _ => knobGroups.firstWhere((g) => g.$1 == group).$3.any((k) => s.p[k.key] != null),
  };

  void _choose(String g) {
    _bench.settle();
    setState(() => _open = g);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chips[g]?.currentContext case final c? when c.mounted) {
        unawaited(Scrollable.ensureVisible(c, alignment: 0.5, duration: pace(c, 220), curve: YfMotion.curve));
      }
    });
  }

  Future<void> _keep() async {
    final s = ref.read(benchProvider(widget.own));
    try {
      if (s.own != null) {
        final n = _name.text.trim();
        final o = await _bench.keep({if (n.isNotEmpty) 'name': n});
        if (!mounted) return;
        showYfToast(context, '${o.camera.name} is changed. Old photos keep their look.');
        return _leave();
      }
      final said = await askCamera(context, json: {...s.json, 'name': _name.text});
      if (said == null) return;
      final o = await _bench.keep(said);
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      ref.read(chosenProvider.notifier).useId(o.id);
      showYfToast(context, '${o.camera.name} is in your hand.');
      _leave();
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    }
  }

  void _leave() {
    setState(() => _left = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted && context.canPop() ? context.pop() : null);
  }

  /// Nothing that was built is thrown away without a word.
  Future<void> _ask() async {
    final keep = await showYfSheet<bool>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          YfText('Keep what you built?', style: YfType.heading.copyWith(color: context.yf.ink)),
          const SizedBox(height: 14),
          YfPrimaryButton(label: 'Keep it', icon: Ph.check, onTap: () => Navigator.pop(context, true)),
          const SizedBox(height: 8),
          YfQuietButton(label: 'Throw it away', danger: true, onTap: () => Navigator.pop(context, false)),
        ],
      ),
    );
    if (keep == null || !mounted) return;
    keep ? await _keep() : _leave();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(benchProvider(widget.own));
    final changed = s.changed || (s.own != null && _name.text.trim() != s.camera.name);
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: Builder(
        builder: (context) => PopScope(
          canPop: _left || !changed,
          onPopInvokedWithResult: (gone, _) {
            if (!gone) unawaited(_ask());
          },
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () => unawaited(Navigator.of(context).maybePop()),
              const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () => _bench.go(-1),
              const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): () => _bench.go(-1),
              const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): () => _bench.go(1),
              const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true): () => _bench.go(1),
              const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => unawaited(_keep()),
              const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () => unawaited(_keep()),
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(body: SafeArea(child: _page(context, s, changed))),
            ),
          ),
        ),
      ),
    );
  }

  Widget _page(BuildContext context, BenchState s, bool changed) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth > 720 && box.maxWidth > box.maxHeight;
      final picture = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: TryOn(recipe: s.recipe, moving: s.moving),
      );
      final panel = AnimatedSwitcher(
        duration: pace(context, 180),
        layoutBuilder: (now, old) => Stack(alignment: Alignment.topCenter, children: [...old, ?now]),
        child: SingleChildScrollView(
          key: ValueKey(_open),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: _panel(context, s),
        ),
      );
      if (wide) {
        return Column(
          children: [
            _bar(context, s, changed),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: picture),
                  SizedBox(
                    width: 360,
                    child: Column(
                      children: [
                        _strip(context, s),
                        Expanded(child: panel),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      }
      return Column(
        children: [
          _bar(context, s, changed),
          Expanded(child: picture),
          SizedBox(height: (box.maxHeight * 0.38).clamp(120, 330), child: panel),
          _strip(context, s),
        ],
      );
    },
  );

  Widget _bar(BuildContext context, BenchState s, bool changed) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
    child: Row(
      children: [
        GlassButton(
          icon: Ph.caretLeft,
          label: 'Back',
          size: 44,
          onTap: () => unawaited(Navigator.of(context).maybePop()),
        ),
        const Spacer(),
        GlassButton(icon: Ph.arrowUUpLeft, label: 'Undo', size: 44, onTap: s.canUndo ? () => _bench.go(-1) : null),
        const SizedBox(width: 6),
        GlassButton(icon: Ph.arrowUUpRight, label: 'Redo', size: 44, onTap: s.canRedo ? () => _bench.go(1) : null),
        const Spacer(),
        Tap(
          label: 'Keep this camera',
          round: 22,
          tip: false,
          onTap: changed ? () => unawaited(_keep()) : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              color: changed ? context.yf.accent : context.yf.ink.withValues(alpha: 0.08),
            ),
            child: YfText(
              'Keep',
              style: YfType.strong.copyWith(color: changed ? context.yf.onAccent : context.yf.inkFaint),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _strip(BuildContext context, BenchState s) {
    final p = context.yf;
    return SizedBox(
      height: 46 + MediaQuery.textScalerOf(context).scale(14),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            for (final (name, icon) in _groups(s))
              Tap(
                key: _chips[name] ??= GlobalKey(),
                label: name,
                value: _on(s, name) ? 'In use' : null,
                selected: name == _open,
                round: 14,
                tip: false,
                onTap: () => _choose(name),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 64),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(icon, size: 22, color: name == _open ? p.accentText : p.inkSoft),
                          if (_on(s, name))
                            Positioned(
                              right: -5,
                              top: -2,
                              child: DecoratedBox(
                                decoration: BoxDecoration(shape: BoxShape.circle, color: p.accent),
                                child: const SizedBox.square(dimension: 6),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        name,
                        maxLines: 1,
                        style: YfType.small.copyWith(color: name == _open ? p.accentText : p.inkSoft),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _panel(BuildContext context, BenchState s) {
    final json = s.json;
    Part? part(String k) => json[k] is Map ? json[k]! as Part : null;
    final taken = json['look'] != null || json['table'] != null;
    return switch (_open) {
      'Start' => _Start(chosen: s, onStart: _bench.startFrom),
      'Glass' => GlassEditor(value: part('glass'), onChanged: (v) => _part('glass', v)),
      'Texture' => TextureEditor(value: part('texture'), onChanged: (v) => _part('texture', v)),
      'Date' => StampEditor(value: part('stamp'), onChanged: (v) => _part('stamp', v)),
      'Frame' => FrameEditor(
        value: part('frame'),
        onChanged: (v) => _part('frame', v),
        ratio: s.camera.shape ?? 4 / 3,
        picture: (_) => ColoredBox(color: context.yf.accentSoft),
      ),
      'Flash' => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Named(
            label: 'Its flash',
            child: Chips<String>(
              label: 'Flash',
              values: _flashes,
              selected: s.camera.flash,
              onTap: (v) => _bench.put('flash', v == 'none' ? null : v, whole: true),
            ),
          ),
          Named(
            label: 'Shape of its pictures',
            child: Chips<String>(
              label: 'Shape',
              values: _shapes,
              selected: '${json['aspect'] ?? ''}',
              onTap: (v) => _bench.put('aspect', v.isEmpty ? null : v, whole: true),
            ),
          ),
        ],
      ),
      'Body' => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: ref.watch(bodyPictureProvider)(s.camera, 120)),
          const SizedBox(height: 8),
          YfField(controller: _name, hint: 'Its name', onChanged: (_) => setState(() {})),
          BodyChoice(
            body: json['body'] is List ? json['body']! as List<Object?> : Own.usualBody,
            onChanged: (b) => _part('body', b),
          ),
        ],
      ),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (taken && _open == 'Light') ...[
            Rail(
              label: json['table'] == null ? 'Colours from the photo' : 'Colours from the table',
              value: ((json['strength'] as num?) ?? 1).toDouble(),
              usual: 1,
              onChanged: (v) => _bench.put('strength', v == 1 ? null : (v * 1000).round() / 1000),
              onEnd: (_) => _bench.settle(),
            ),
            YfText(
              'Its colours are taken as a whole. Contrast, colour and tones below do nothing to them.',
              style: YfType.caption.copyWith(color: context.yf.inkSoft),
            ),
          ],
          KnobGroup(
            knobs: knobGroups.firstWhere((g) => g.$1 == _open).$3,
            p: s.p,
            onChanged: _bench.number,
            onEnd: _bench.settle,
          ),
        ],
      ),
    };
  }
}

/// Where to begin: nothing, or any camera with all of its numbers.
class _Start extends ConsumerWidget {
  const _Start({required this.chosen, required this.onStart});
  final BenchState chosen;
  final ValueChanged<Camera?> onStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final now = ref.watch(chosenProvider);
    final all = ref.watch(camerasProvider).value ?? const <Camera>[];
    final shown = [
      ?now,
      for (final c in all)
        if (c.id != now?.id) c,
    ];
    final note = '${chosen.json['note'] ?? ''}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText(
          'Begin with nothing, or with a camera that is near to what you want. Then go through the tools.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 92 + MediaQuery.textScalerOf(context).scale(16),
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: shown.length + 1,
            itemExtent: 100,
            itemBuilder: (_, i) {
              final c = i == 0 ? null : shown[i - 1];
              final on = c == null ? note == Bench.nothing['note'] : note == 'Made from ${c.name}.';
              return Tap(
                label: c == null ? 'Begin with nothing' : 'Begin with ${c.name}',
                selected: on,
                round: 14,
                tip: false,
                onTap: () => onStart(c),
                child: AnimatedContainer(
                  duration: pace(context, 160),
                  width: 94,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: on ? p.accentSoft : p.ink.withValues(alpha: 0.05),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        height: 62,
                        child: Center(
                          child: c == null
                              ? Icon(Ph.circleDashed, size: 34, color: p.inkSoft)
                              : ref.watch(bodyPictureProvider)(c, 78),
                        ),
                      ),
                      YfText(
                        c?.name ?? 'Nothing',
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
      ],
    );
  }
}
