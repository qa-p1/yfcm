import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p_;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/photo.dart' as rust;
import '../core/cameras.dart';
import '../core/closet.dart';
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/files/places.dart';
import '../core/log.dart';
import '../core/look/extras.dart';
import '../core/looks.dart';
import '../core/recipe.dart';
import '../core/rust.dart';
import '../core/samples.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'search.dart';

/// One picture with every look on one page: what the camera sees now, or an older shot. A tap chooses.
class TryAllPage extends ConsumerStatefulWidget {
  const TryAllPage({super.key, this.shot});

  /// Id of a shot, or null for the live picture.
  final String? shot;

  @override
  ConsumerState<TryAllPage> createState() => _TryAllPageState();
}

class _TryAllPageState extends ConsumerState<TryAllPage> {
  /// The picture without a look, small, so that each look on it takes no time.
  File? _plain;
  double _ratio = 0.75;
  Recipe? _was;
  Trouble? _trouble;
  bool _busy = false;

  Shot? get _shot => widget.shot == null ? null : ref.read(shotsProvider).where((s) => s.id == widget.shot).firstOrNull;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    setState(() => _trouble = null);
    try {
      await Rust.ready();
      final folder = Directory(p_.join(ref.read(placesProvider).cache.path, 'samples', 'from'));
      await folder.create(recursive: true);
      // A new name for each, because the looks on it are kept by its name.
      final to = '${folder.path}/try-${DateTime.now().millisecondsSinceEpoch}.jpg';
      final shot = _shot;
      if (shot == null) {
        final now = ref.read(shooterProvider);
        if (now.live == null) throw YfTrouble(Trouble.cameraFailed);
        await now.live!.still(to, longest: 700);
        _ratio = now.ratio;
      } else {
        final r = await shot.recipe();
        _was = r;
        final plain = Recipe(
          camera: 'none',
          p: const {},
          seed: 1,
          strength: 0,
          rest: {
            for (final k in const ['shape', 'mirror', 'cut'])
              if (r.rest[k] != null) k: r.rest[k],
          },
        );
        final made = await rust.develop(d: developOf(shot, plain, longest: 700), to: to, quality: 92);
        _ratio = made.wide / made.high;
      }
      // Older ones are not needed any more.
      for (final f in folder.listSync().whereType<File>()) {
        if (p_.basename(f.path).startsWith('try-') && f.path != to) f.deleteSync();
      }
      if (mounted) setState(() => _plain = File(to));
    } on Object catch (e) {
      Log.say('try all', e);
      if (mounted) setState(() => _trouble = e is YfTrouble ? e.trouble : Trouble.openFailed);
    }
  }

  Future<void> _choose(Camera c) async {
    if (_busy) return;
    unawaited(HapticFeedback.mediumImpact());
    final shot = _shot, was = _was;
    if (shot == null) {
      ref.read(chosenProvider.notifier).use(c);
      return context.pop();
    }
    if (was == null) return;
    setState(() => _busy = true);
    try {
      final fresh = recipeFor(c, _only(ref.read(settingsProvider)), seed: was.seed, now: shot.taken);
      await ref
          .read(shotsProvider.notifier)
          .cook(
            shot,
            // The shape and the cut of the photo stay. The look with its date, frame and glass is the one of the new camera.
            Recipe(
              camera: fresh.camera,
              p: fresh.p,
              seed: was.seed,
              strength: fresh.strength,
              rest: {
                for (final e in was.rest.entries)
                  if (!_ofLook.contains(e.key)) e.key: e.value,
                ...fresh.rest,
              },
            ),
          );
      ref.read(darkroomProvider.notifier).develop(shot.id);
      if (mounted) context.pop();
    } on Object catch (e) {
      Log.say('choose', e);
      if (mounted) {
        setState(() => _busy = false);
        showYfToast(context, '${Trouble.saveFailed.what} ${Trouble.saveFailed.out}');
      }
    }
  }

  /// Parts of a recipe that belong to the look and not to the photo.
  static final _ofLook = {'look', 'second', 'flash', for (final e in Extra.values) e.name};

  static Map<String, Object?> _only(Map<String, Object?> settings) => {
    for (final k in [tweaks.name, versionsSetting.name])
      if (settings[k] != null) k: settings[k],
  };

  @override
  Widget build(BuildContext context) => Theme(
    data: yfTheme(YfBrand.yfcm.dark),
    child: CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): context.pop},
      child: Focus(
        autofocus: true,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          child: Builder(builder: _page),
        ),
      ),
    ),
  );

  Widget _page(BuildContext context) {
    final p = context.yf;
    final all = ref.watch(shownCamerasProvider);
    final now = widget.shot == null ? ref.watch(chosenProvider)?.id : _was?.camera;
    final body = ref.watch(bodyPictureProvider);
    final pad = MediaQuery.paddingOf(context);
    final groups = <String, List<Camera>>{};
    for (final c in all) {
      (groups[c.group] ??= []).add(c);
    }
    return Scaffold(
      backgroundColor: p.bg,
      body: BackdropGroup(
        child: LayoutBuilder(
          builder: (context, box) {
            final columns = (box.maxWidth / (_ratio > 1 ? 200 : 128)).floor().clamp(2, 10);
            final wide = (box.maxWidth - 32 - 8 * (columns - 1)) / columns;
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, pad.top + 10, 12, 6),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              YfText('All looks', style: YfType.headline.copyWith(color: p.ink)),
                              YfText(
                                widget.shot == null ? 'Tap one to use it.' : 'Tap one to develop the photo with it.',
                                style: YfType.caption.copyWith(color: p.inkSoft),
                              ),
                            ],
                          ),
                        ),
                        if (widget.shot == null)
                          GlassButton(
                            icon: Ph.arrowsClockwise,
                            label: 'Take the picture anew',
                            size: 44,
                            onTap: () => unawaited(_open()),
                          ),
                        const SizedBox(width: 8),
                        GlassButton(icon: Ph.x, label: 'Close', size: 44, onTap: context.pop),
                      ],
                    ),
                  ),
                ),
                if (_trouble case final t?)
                  SliverPadding(
                    padding: const EdgeInsets.all(28),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        children: [
                          const SizedBox(height: 40),
                          YfText(
                            t.what,
                            textAlign: TextAlign.center,
                            style: YfType.title.copyWith(color: p.ink),
                          ),
                          const SizedBox(height: 16),
                          YfPrimaryButton(label: 'Try again', onTap: () => unawaited(_open())),
                        ],
                      ),
                    ),
                  )
                else
                  for (final g in groups.entries) ...[
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      sliver: SliverToBoxAdapter(
                        child: Semantics(
                          header: true,
                          child: YfText(kinds[g.key] ?? g.key, style: YfType.strong.copyWith(color: p.inkSoft)),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 8,
                          mainAxisExtent: wide / _ratio.clamp(0.6, 2) + MediaQuery.textScalerOf(context).scale(20) + 4,
                        ),
                        itemCount: g.value.length,
                        itemBuilder: (context, i) {
                          final c = g.value[i];
                          return Tap(
                            label: '${c.name}, ${c.year}',
                            selected: c.id == now,
                            round: 14,
                            tip: false,
                            onTap: _plain == null ? null : () => unawaited(_choose(c)),
                            child: Column(
                              children: [
                                Expanded(
                                  child: Container(
                                    width: double.infinity,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      color: p.surface,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    foregroundDecoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: c.id == now ? p.accent : p.line.withValues(alpha: 0.5),
                                        width: c.id == now ? 2 : 0.5,
                                      ),
                                    ),
                                    child: _Look(
                                      camera: c,
                                      from: _plain,
                                      ratio: _ratio,
                                      pixels: (wide * MediaQuery.devicePixelRatioOf(context)).round(),
                                      waiting: Center(child: Opacity(opacity: 0.5, child: body(c, wide * 0.7))),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  c.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: YfType.small.copyWith(color: c.id == now ? p.accentText : p.ink),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                SliverToBoxAdapter(child: SizedBox(height: 28 + pad.bottom)),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One look on the picture, without paper, so that all of them can be compared.
class _Look extends ConsumerStatefulWidget {
  const _Look({
    required this.camera,
    required this.from,
    required this.ratio,
    required this.pixels,
    required this.waiting,
  });
  final Camera camera;
  final File? from;
  final double ratio;
  final int pixels;
  final Widget waiting;

  @override
  ConsumerState<_Look> createState() => _LookState();
}

class _LookState extends ConsumerState<_Look> {
  File? _file;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(_Look old) {
    super.didUpdateWidget(old);
    if (old.from?.path != widget.from?.path) _ask();
  }

  void _ask() {
    final from = widget.from;
    if (from == null) return;
    final r = sampleOf(widget.camera, from.path, ref.read(settingsProvider), paper: false).recipe;
    final longest = (widget.pixels / (widget.ratio > 1 ? 1 : widget.ratio)).round().clamp(120, 700);
    final o = SampleOrder(subject: from.path, recipe: r, shape: widget.ratio, longest: longest);
    unawaited(
      ref.read(samplesProvider).make(o, wants: () => mounted && widget.from?.path == from.path).then((f) {
        if (mounted && f != null) setState(() => _file = f);
      }),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: pace(context, 200),
    layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, ?now]),
    child: _file == null
        ? widget.waiting
        : Image.file(_file!, key: ValueKey(_file!.path), fit: BoxFit.cover, gaplessPlayback: true),
  );
}
