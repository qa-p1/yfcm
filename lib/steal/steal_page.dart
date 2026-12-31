import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/errors.dart';
import '../core/files/import.dart';
import '../core/looks.dart';
import '../core/look/extras.dart';
import '../core/look/pieces.dart';
import '../core/own_cameras.dart';
import '../core/paper.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';
import '../core/widgets/shot_picker.dart';
import 'body_choice.dart';
import 'theft.dart';
import 'try_on.dart';

/// Takes the look of one to six photos and makes a camera of it.
class StealPage extends ConsumerStatefulWidget {
  const StealPage({super.key, this.photos = const []});

  /// Files that are there already: dropped on the window, or handed over by another app.
  final List<String> photos;

  @override
  ConsumerState<StealPage> createState() => _StealPageState();
}

class _StealPageState extends ConsumerState<StealPage> {
  @override
  void initState() {
    super.initState();
    if (widget.photos.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_thief.add([for (final p in widget.photos) File(p)]));
      });
    }
  }

  Thief get _thief => ref.read(thiefProvider.notifier);
  int get _room => Thief.most - ref.read(thiefProvider).photos.length;

  Future<void> _roll() async {
    final shots = await pickShots(context, title: 'Photos with one look', most: _room);
    // The finished picture is what has a look. The original of a shot has none yet.
    if (shots.isNotEmpty && mounted) await _thief.add([for (final s in shots) File(s.viewPath)]);
  }

  Future<void> _from(PhotoSource s) async {
    try {
      final files = await pickFor(ref, s, most: _room);
      if (!mounted) return;
      if (files.isEmpty) {
        if (s == PhotoSource.clipboard) showYfToast(context, 'There is no photo in the clipboard.');
        return;
      }
      await _thief.add(files);
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    }
  }

  Future<void> _more() async {
    final what = await showYfSheet<Object>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _sources((s) => Navigator.pop(context, s)),
      ),
    );
    if (what == null || !mounted) return;
    await (what is PhotoSource ? _from(what) : _roll());
  }

  List<Widget> _sources(ValueChanged<Object> go) => [
    if (ref.read(rollProvider).any((s) => s.seen > 0))
      YfRow(icon: Ph.filmStrip, title: 'Your roll', detail: 'Photos taken with yfcm', onTap: () => go('roll')),
    for (final s in PhotoSource.here) YfRow(icon: s.icon, title: s.label, detail: s.says, onTap: () => go(s)),
  ];

  Future<void> _keep() async {
    final t = ref.read(thiefProvider);
    final shapes = ref.read(bodyPartsProvider).shapes;
    try {
      final json = t.camera(name: 'Stolen ${_day()}', body: bodyFor(t.colours, shapes));
      final said = await askCamera(context, json: json, colours: t.colours.reversed.take(4).toList());
      if (said == null) return;
      final o = await ref.read(ownCamerasProvider.notifier).add({...json, ...said});
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact());
      // The next picture is taken with it.
      ref.read(chosenProvider.notifier).useId(o.id);
      showYfToast(context, '${o.name} is in your hand.');
      context.go('/');
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    }
  }

  static String _day() {
    final t = DateTime.now();
    return '${t.day} ${Extras.months[t.month - 1].substring(0, 3)}';
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(thiefProvider);
    ref.listen(thiefProvider.select((t) => t.trouble), (_, now) {
      if (now != null) showYfToast(context, '${now.what} ${now.out}');
    });
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): context.pop,
        const SingleActivator(LogicalKeyboardKey.keyV, control: true): () => unawaited(_from(PhotoSource.clipboard)),
        const SingleActivator(LogicalKeyboardKey.keyV, meta: true): () => unawaited(_from(PhotoSource.clipboard)),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(body: SafeArea(child: t.photos.isEmpty ? _empty(context) : _taken(context, t))),
      ),
    );
  }

  Widget _bar(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
    child: Row(
      children: [
        GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: context.pop),
        const SizedBox(width: 12),
        Expanded(
          child: YfText(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: YfType.heading.copyWith(color: context.yf.ink),
          ),
        ),
      ],
    ),
  );

  Widget _empty(BuildContext context) => Column(
    children: [
      _bar(context, 'Steal a look'),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Swatch(),
                  const SizedBox(height: 18),
                  YfText(
                    'Choose one to six photos that look alike. yfcm takes their colours, light, grain and glow, and '
                    'makes a live camera of them.',
                    style: YfType.body.copyWith(color: context.yf.ink),
                  ),
                  const SizedBox(height: 8),
                  YfText(
                    'It takes nothing else, and the photos are not kept.',
                    style: YfType.body.copyWith(color: context.yf.inkSoft),
                  ),
                  const SizedBox(height: 18),
                  ..._sources((s) => unawaited(s is PhotoSource ? _from(s) : _roll())),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _taken(BuildContext context, Theft t) => LayoutBuilder(
    builder: (context, box) {
      final picture = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: TryOn(recipe: t.recipe, moving: t.moving),
      );
      final facts = SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
        child: _Facts(
          t,
          onStrength: _thief.strength,
          onRest: _thief.rest,
          onTurn: _thief.turn,
          onRemove: (f) => unawaited(_thief.remove(f)),
          onMore: _room > 0 ? () => unawaited(_more()) : null,
        ),
      );
      final keep = Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
        child: YfPrimaryButton(
          label: 'Make it a camera',
          icon: Ph.cameraPlus,
          busy: t.busy,
          onTap: t.look == null ? null : () => unawaited(_keep()),
        ),
      );
      if (box.maxWidth > 720 && box.maxWidth > box.maxHeight) {
        return Column(
          children: [
            _bar(context, 'Steal a look'),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: picture),
                  SizedBox(
                    width: 380,
                    child: Column(
                      children: [
                        Expanded(child: facts),
                        keep,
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
          _bar(context, 'Steal a look'),
          SizedBox(height: (box.maxHeight * 0.42).clamp(170, 460), child: picture),
          Expanded(child: facts),
          keep,
        ],
      );
    },
  );
}

/// What was taken, in words and colours.
class _Facts extends StatelessWidget {
  const _Facts(
    this.t, {
    required this.onStrength,
    required this.onRest,
    required this.onTurn,
    required this.onRemove,
    required this.onMore,
  });
  final Theft t;
  final ValueChanged<double> onStrength;
  final VoidCallback onRest;
  final void Function(Trait t, bool on) onTurn;
  final ValueChanged<File> onRemove;
  final VoidCallback? onMore;

  static String _three(double v, String low, String middle, String high) =>
      v < -0.28 ? low : (v > 0.28 ? high : middle);

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 60,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final (i, f) in t.photos.indexed)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Tap(
                    label: 'Leave out photo ${i + 1}',
                    round: 12,
                    onTap: () => onRemove(f),
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(
                            f,
                            width: 60,
                            height: 60,
                            cacheWidth: 180,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Container(
                              width: 60,
                              height: 60,
                              color: p.raised,
                              child: Icon(Ph.image, color: p.inkFaint),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 3,
                          top: 3,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Paper.black.withValues(alpha: 0.55),
                            ),
                            child: const Padding(
                              padding: EdgeInsets.all(3),
                              child: Icon(Ph.x, size: 11, color: Paper.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (onMore case final more?)
                Tap(
                  label: 'Add a photo with the same look',
                  round: 12,
                  onTap: more,
                  child: Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: p.ink.withValues(alpha: 0.08),
                    ),
                    child: Icon(Ph.plus, color: p.ink),
                  ),
                ),
            ],
          ),
        ),
        if (t.photos.length == 1) ...[
          const SizedBox(height: 6),
          YfText('More photos of the same look bring it closer.', style: YfType.caption.copyWith(color: p.inkSoft)),
        ],
        const SizedBox(height: 12),
        if (t.look != null) ...[
          Semantics(
            label: YfWords.of('Its main colours'),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 34,
                child: Row(
                  children: [
                    for (final c in t.colours)
                      Expanded(
                        child: ColoredBox(color: Paper.read(c), child: const SizedBox.expand()),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          YfText(
            [
              _three(t.contrast, 'Soft contrast', 'Even contrast', 'Strong contrast'),
              _three(t.warmth, 'cool', 'neutral light', 'warm'),
              _three(t.colour, 'quiet colours', 'natural colours', 'strong colours'),
            ].join(', '),
            style: YfType.strong.copyWith(color: p.ink),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in Trait.values)
                if (t.much(k) > 0)
                  SwitchChip('${k.label} ${t.much(k).round()}', on: !t.off.contains(k), onTap: (on) => onTurn(k, on)),
            ],
          ),
          if (Trait.values.every((k) => t.much(k) == 0))
            YfText('No grain, glow or dark corners were found.', style: YfType.caption.copyWith(color: p.inkSoft)),
          const SizedBox(height: 4),
          Rail(label: 'Strength', value: t.strength, usual: 1, onChanged: onStrength, onEnd: (_) => onRest()),
        ],
      ],
    );
  }
}

/// Six colours that say what this page is about, before there is a photo.
class _Swatch extends StatelessWidget {
  const _Swatch();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 72,
        child: Row(
          children: [
            for (final c in Paper.evening)
              Expanded(
                child: ColoredBox(color: Paper.read(c), child: const SizedBox.expand()),
              ),
          ],
        ),
      ),
    ),
  );
}
