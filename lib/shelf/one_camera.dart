import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/beside.dart';
import '../core/cameras.dart';
import '../core/closet.dart';
import '../core/looks.dart';
import '../core/samples.dart';
import '../core/settings.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/rail.dart';
import 'card.dart';
import 'names.dart';
import 'sample_view.dart';
import 'traits.dart';

/// The page of one camera: its body to turn around, what it makes, what it can do, and its own settings.
class OneCamera extends ConsumerStatefulWidget {
  const OneCamera({super.key, required this.id});
  final String id;

  @override
  ConsumerState<OneCamera> createState() => _OneCameraState();
}

class _OneCameraState extends ConsumerState<OneCamera> {
  final _scroll = ScrollController();
  bool _left = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _back() {
    if (_left || !context.canPop()) return;
    _left = true;
    context.pop();
  }

  /// Back to the live picture, past the shelf.
  void _toPicture() {
    if (_left) return;
    _left = true;
    while (context.canPop()) {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: yfTheme(YfBrand.yfcm.dark),
    child: CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _back},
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
    final all = ref.watch(cameraByIdProvider);
    final c = all[widget.id];
    if (c == null) return Material(color: p.bg);
    final now = ref.watch(chosenProvider);
    final on = now?.id == c.id;
    final heart = ref.watch(settingsProvider.select((s) => s.pick(favourites).contains(c.id)));
    final pad = MediaQuery.paddingOf(context);
    const side = EdgeInsets.symmetric(horizontal: 20);
    return Material(
      color: p.bg,
      child: BackdropGroup(
        child: Stack(
          children: [
            Positioned.fill(
              child: ListView(
                controller: _scroll,
                padding: EdgeInsets.only(bottom: pad.bottom + 28),
                children: [
                  BodyStage(camera: c, top: pad.top),
                  const SizedBox(height: 10),
                  Padding(
                    padding: side,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Semantics(
                            header: true,
                            child: Text(c.name, style: YfType.display.copyWith(color: p.ink)),
                          ),
                        ),
                        const SizedBox(height: 4),
                        YfText(kindOf(c, all), style: YfType.strong.copyWith(color: p.inkSoft)),
                        const SizedBox(height: 10),
                        YfText(c.note, style: YfType.title.copyWith(color: p.ink)),
                        const SizedBox(height: 18),
                        YfPrimaryButton(
                          label: on ? 'Back to the picture' : 'Use',
                          icon: on ? Ph.caretLeft : null,
                          onTap: () {
                            ref.read(chosenProvider.notifier).use(c);
                            _toPicture();
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  SampleStrip(camera: c),
                  const SizedBox(height: 22),
                  Padding(
                    padding: side,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (icon, words) in traits(c))
                          DecoratedBox(
                            decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(12)),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(icon, size: 17, color: p.inkSoft),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: YfText(words, style: YfType.caption.copyWith(color: p.ink)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  Padding(
                    padding: side,
                    child: _Own(camera: c),
                  ),
                  const SizedBox(height: 12),
                  if (!on && now != null) ...[
                    Padding(
                      padding: side,
                      child: _With(camera: c, now: now, onPicture: _toPicture),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Padding(
                    padding: side,
                    child: _Groups(camera: c),
                  ),
                  const SizedBox(height: 20),
                  Padding(
                    padding: side,
                    child: YfQuietButton(
                      label: 'Put away',
                      icon: Ph.eyeSlash,
                      onPage: true,
                      onTap: on
                          ? null
                          : () {
                              final closet = ref.read(closetProvider)..hide(c.id);
                              showYfToast(
                                context,
                                '${c.name} is put away.',
                                action: 'Undo',
                                onAction: () {
                                  closet.show(c.id);
                                  if (heart) closet.heart(c.id, on: true);
                                },
                              );
                              _back();
                            },
                    ),
                  ),
                ],
              ),
            ),
            // When the body has gone, its name stands at the top, so that no text runs under the buttons.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: pad.top + 64,
              child: AnimatedBuilder(
                animation: _scroll,
                builder: (context, child) => IgnorePointer(
                  child: ExcludeSemantics(
                    child: AnimatedOpacity(
                      opacity: _scroll.hasClients && _scroll.offset > 330 ? 1 : 0,
                      duration: pace(context, 180),
                      child: child,
                    ),
                  ),
                ),
                child: ColoredBox(
                  color: p.bg,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(68, pad.top, 68, 0),
                    child: Center(
                      child: Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.title.copyWith(color: p.ink),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              top: pad.top + 10,
              child: Row(
                children: [
                  GlassButton(icon: Ph.caretLeft, label: 'Back to the shelf', size: 44, onTap: _back),
                  const Spacer(),
                  HeartButton(camera: c, on: heart),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The body, large, on a ground of its own colour. A tap or a pull turns it around.
class BodyStage extends ConsumerStatefulWidget {
  const BodyStage({super.key, required this.camera, this.top = 0});
  final Camera camera;
  final double top;

  @override
  ConsumerState<BodyStage> createState() => _BodyStageState();
}

class _BodyStageState extends ConsumerState<BodyStage> with SingleTickerProviderStateMixin {
  // Half turns. Whole numbers show a side, odd ones the back.
  late final _turn = AnimationController.unbounded(vsync: this);

  bool get _behind => _turn.value.round().isOdd;

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  void _to(double to, [double speed = 0]) {
    HapticFeedback.selectionClick();
    if (context.yfCalm) {
      _turn.value = to;
    } else {
      unawaited(_turn.animateWith(SpringSimulation(spring, _turn.value, to, speed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final front = ref.watch(bodyPictureProvider), back = ref.watch(bodyBackProvider);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = min(box.maxWidth - 48, 400.0), high = wide * 0.8 + 28;
        final body = SizedBox(
          height: high,
          child: Center(
            child: back == null
                ? front(widget.camera, wide)
                : AnimatedBuilder(
                    animation: _turn,
                    builder: (context, _) {
                      final t = _turn.value, near = t - t.roundToDouble();
                      return Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.identity()
                          ..setEntry(3, 2, 0.0012)
                          ..rotateY(near * pi),
                        child: t.round().isOdd ? back(widget.camera, high) : front(widget.camera, wide),
                      );
                    },
                  ),
          ),
        );
        return Stage(
          camera: widget.camera,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, widget.top + 44, 16, 4),
            child: Column(
              children: [
                if (back == null)
                  body
                else ...[
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: () => _to(_turn.value.roundToDouble() + 1),
                    onHorizontalDragUpdate: (d) => _turn.value += d.delta.dx / wide,
                    onHorizontalDragEnd: (d) {
                      final v = d.velocity.pixelsPerSecond.dx / wide;
                      _to((_turn.value + v * 0.15).roundToDouble(), v);
                    },
                    child: body,
                  ),
                  AnimatedBuilder(
                    animation: _turn,
                    builder: (context, _) => Tap(
                      label: _behind ? 'See the front' : 'See the back',
                      round: 14,
                      tip: false,
                      onTap: () => _to(_turn.value.roundToDouble() + 1),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Ph.arrowsClockwise, size: 16, color: p.inkSoft),
                            const SizedBox(width: 7),
                            YfText(_behind ? 'Front' : 'Back', style: YfType.strong.copyWith(color: p.inkSoft)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Five samples to swipe, and before them the last photo of the person.
class SampleStrip extends ConsumerStatefulWidget {
  const SampleStrip({super.key, required this.camera});
  final Camera camera;

  @override
  ConsumerState<SampleStrip> createState() => _SampleStripState();
}

class _SampleStripState extends ConsumerState<SampleStrip> {
  PageController? _pages;
  double _part = 0;
  int _at = 0;

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  void _go(int to) => unawaited(_pages!.animateToPage(to, duration: pace(context, 260), curve: YfMotion.curve));

  @override
  Widget build(BuildContext context) {
    final p = context.yf, c = widget.camera;
    final own = ref.watch(lastShotProvider) != null;
    final all = [...c.seen.isEmpty ? subjects.keys.take(5) : c.seen, if (own) lastPhoto];
    return LayoutBuilder(
      builder: (context, box) {
        final part = min(0.9, 460 / box.maxWidth);
        if (_pages == null || part != _part) {
          _pages?.dispose();
          _part = part;
          _pages = PageController(viewportFraction: part, initialPage: _at);
        }
        final high = box.maxWidth * part * 0.74;
        return Column(
          children: [
            SizedBox(
              height: high,
              child: PageView.builder(
                controller: _pages,
                itemCount: all.length,
                onPageChanged: (i) => setState(() => _at = i),
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Semantics(
                    image: true,
                    label: YfWords.of(
                      '${subjects[all[i]] ?? 'Your last photo'}, with ${c.name}. ${i + 1} of ${all.length}',
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(
                            color: p.surface,
                            child: SampleView(
                              camera: c,
                              subject: all[i],
                              longest: 1080,
                              waiting: Stage(
                                camera: c,
                                child: Center(child: Icon(Ph.hourglassMedium, size: 22, color: p.inkFaint)),
                              ),
                            ),
                          ),
                          if (all[i] == lastPhoto)
                            Positioned(
                              left: 10,
                              bottom: 10,
                              child: Glass(
                                radius: 12,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                child: YfText('Your last photo', style: YfType.small.copyWith(color: p.ink)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Tap(
                  label: 'The sample before',
                  onTap: _at > 0 ? () => _go(_at - 1) : null,
                  child: Icon(Ph.caretLeft, size: 16, color: _at > 0 ? p.inkSoft : p.line),
                ),
                for (var i = 0; i < all.length; i++)
                  AnimatedContainer(
                    duration: pace(context, 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _at ? 16 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: i == _at ? p.accent : p.line,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                Tap(
                  label: 'The next sample',
                  onTap: _at < all.length - 1 ? () => _go(_at + 1) : null,
                  child: Icon(Ph.caretRight, size: 16, color: _at < all.length - 1 ? p.inkSoft : p.line),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Sheet extends StatelessWidget {
  const _Sheet({required this.title, required this.children, this.trailing});
  final String title;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return DecoratedBox(
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: YfText(title, style: YfType.title.copyWith(color: p.ink)),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// The own settings of a camera, remembered for this one alone, and versions of it with names.
class _Own extends ConsumerWidget {
  const _Own({required this.camera});
  final Camera camera;

  static const _words = {
    'strength': 'Strength',
    'light': 'Light',
    'colour': 'Colour',
    'softness': 'Softness',
    'grain': 'Grain', //
    'glow': 'Glow',
    'edges': 'Dark edges',
    'dust': 'Dust',
    'leaks': 'Light leaks',
  };

  static String _light(double v) {
    final ev = (v - 1) * 2;
    return ev.abs() < 0.05 ? '0' : '${ev > 0 ? '+' : '−'}${ev.abs().toStringAsFixed(1)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf, c = camera;
    final settings = ref.watch(settingsProvider);
    final closet = ref.read(closetProvider);
    final t = Tweak.of(settings, c.id);
    final differs = changed(settings, c);
    final base = c.of ?? c.id;
    final all = ref.watch(cameraByIdProvider);
    final versions = [
      for (final v in Version.all(settings))
        if (v.of == base) v,
    ];

    void put(String name, double to) {
      final every = settings.pick(tweaks);
      ref.remember(tweaks, {
        ...every,
        c.id: {...t.values, name: (to * 100).round() / 100},
      });
    }

    void back() {
      HapticFeedback.mediumImpact();
      ref.remember(tweaks, {
        for (final e in settings.pick(tweaks).entries)
          if (e.key != c.id) e.key: e.value,
      });
    }

    return _Sheet(
      title: 'Your settings',
      trailing: differs
          ? Tap(
              label: 'Back to how it came',
              round: 14,
              tip: false,
              onTap: back,
              child: Padding(
                padding: const EdgeInsets.only(left: 10),
                child: YfText('How it came', style: YfType.strong.copyWith(color: p.accentText)),
              ),
            )
          : null,
      children: [
        for (final MapEntry(key: name, value: words) in _words.entries)
          Rail(
            label: words,
            value: t.at(name),
            usual: 1,
            // What a camera does not have cannot be less.
            min: Tweak.has(c, name) ? 0 : 1,
            max: name == 'strength' ? 1 : 2,
            says: name == 'light'
                ? _light
                : Tweak.has(c, name)
                ? (v) => '${(v * 100).round()}%'
                : (v) => '${((v - 1) * 100).round()}%',
            onChanged: (to) => put(name, to),
          ),
        const SizedBox(height: 8),
        if (versions.isNotEmpty || c.of != null) ...[
          YfText('Versions', style: YfType.caption.copyWith(color: p.inkSoft)),
          for (final id in [base, for (final v in versions) v.id])
            if (all[id] case final v?)
              Row(
                children: [
                  Expanded(
                    child: Tap(
                      label: id == base ? '${v.name}, how it came' : v.name,
                      selected: id == c.id,
                      round: 14,
                      tip: false,
                      onTap: id == c.id ? () {} : () => context.pushReplacement('/shelf/${Uri.encodeComponent(id)}'),
                      child: Row(
                        children: [
                          Icon(
                            id == c.id ? PhFill.checkCircle : Ph.circle,
                            size: 20,
                            color: id == c.id ? p.accent : p.inkFaint,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              v.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: YfType.strong.copyWith(color: p.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (id != base && id == c.id) ...[
                    Tap(
                      label: 'Rename ${v.name}',
                      onTap: () async {
                        final name = await askName(context, title: 'Name of this version', now: v.name);
                        if (name != null) closet.renameVersion(id, name);
                      },
                      child: Icon(Ph.pencilSimple, size: 18, color: p.inkSoft),
                    ),
                    Tap(
                      label: 'Remove ${v.name}',
                      onTap: () {
                        final inUse = ref.read(chosenProvider)?.id == id;
                        if (inUse) ref.read(chosenProvider.notifier).use(all[base]!);
                        context.pushReplacement('/shelf/${Uri.encodeComponent(base)}');
                        closet.removeVersion(id);
                      },
                      child: Icon(Ph.trash, size: 18, color: p.inkSoft),
                    ),
                  ],
                ],
              ),
          const SizedBox(height: 8),
        ],
        YfQuietButton(
          label: 'Keep as a version',
          icon: Ph.plus,
          onTap: () async {
            final name = await askName(context, title: 'Name of this version', hint: 'Soft evening');
            if (name == null || !context.mounted) return;
            final v = closet.keep(c, name, t.values);
            // The camera itself is again how it came, the version has what was set.
            if (c.of == null) back();
            context.pushReplacement('/shelf/${Uri.encodeComponent(v.id)}');
          },
        ),
      ],
    );
  }
}

/// This camera together with the one in use: both on one shot, or side by side.
class _With extends ConsumerWidget {
  const _With({required this.camera, required this.now, required this.onPicture});
  final Camera camera;
  final Camera now;
  final VoidCallback onPicture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final second = ref.watch(secondProvider);
    final on = second?.camera.id == camera.id;
    return _Sheet(
      title: 'With ${now.name}',
      children: [
        if (on)
          Rail(
            label: 'How much of ${camera.name}',
            value: second!.mix,
            usual: 0.5,
            onChanged: (v) => ref.remember(secondSetting, {'camera': camera.id, 'mix': v}),
          ),
        YfQuietButton(
          label: on ? 'Take it off again' : 'Both on one shot',
          icon: on ? Ph.x : Ph.intersect,
          onTap: () => ref.remember(secondSetting, on ? const {} : {'camera': camera.id, 'mix': 0.5}),
        ),
        const SizedBox(height: 8),
        YfQuietButton(
          label: 'Side by side',
          icon: Ph.squareSplitHorizontal,
          onTap: () {
            ref.read(besideProvider.notifier).open(camera);
            onPicture();
          },
        ),
      ],
    );
  }
}

/// The own groups that this camera is in.
class _Groups extends ConsumerWidget {
  const _Groups({required this.camera});
  final Camera camera;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    ref.watch(settingsProvider.select((s) => s[groupsSetting.name]));
    final groups = CameraGroup.all(ref.read(settingsProvider));
    final closet = ref.read(closetProvider);
    return _Sheet(
      title: 'Your groups',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final g in groups)
              if (g.ids.contains(camera.id) case final on)
                Tap(
                  label: g.name,
                  value: on ? 'In this group' : 'Not in this group',
                  selected: on,
                  round: 14,
                  tip: false,
                  onTap: () => closet.inGroup(g.name, camera.id, on: !on),
                  child: _Pill(g.name, icon: on ? Ph.check : Ph.plus, on: on),
                ),
            Tap(
              label: 'New group with ${camera.name}',
              round: 14,
              tip: false,
              onTap: () async {
                final name = await askName(context, title: 'Name of the group', hint: 'Night out');
                if (name != null) closet.inGroup(name, camera.id, on: true);
              },
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.line),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Ph.folderSimplePlus, size: 18, color: p.inkSoft),
                    const SizedBox(width: 8),
                    Flexible(
                      child: YfText(
                        'New group',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.strong.copyWith(color: p.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, {required this.icon, required this.on});
  final String label;
  final IconData icon;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, ink = on ? p.onAccent : p.ink;
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: on ? p.accent : p.raised, borderRadius: BorderRadius.circular(14)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: ink),
          const SizedBox(width: 7),
          Flexible(
            child: YfText(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: YfType.strong.copyWith(color: ink),
            ),
          ),
        ],
      ),
    );
  }
}
