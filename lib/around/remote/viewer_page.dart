import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/closet.dart';
import '../../core/keys.dart';
import '../../core/paper.dart';
import '../../core/slots.dart';
import '../../core/widgets/glass.dart';
import '../../core/words.dart';
import 'viewer.dart';

/// The picture of the other device, and what can be done to it from here. It is always dark, like the page of the camera.
class ViewerPage extends ConsumerStatefulWidget {
  const ViewerPage({super.key});

  @override
  ConsumerState<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends ConsumerState<ViewerPage> {
  bool _shot = false;

  RemoteViewer get _viewer => ref.read(remoteViewerProvider.notifier);
  ViewerState get _now => ref.read(remoteViewerProvider);

  static const _timers = [0, 3, 10];
  static const _flashes = ['off', 'auto', 'on'];

  void _timer() => _viewer.timer(_timers[(_timers.indexOf(_now.said.timer) + 1) % _timers.length]);
  void _flash() {
    final f = _now.said.flash;
    if (f != null) _viewer.flash(_flashes[(_flashes.indexOf(f) + 1) % _flashes.length]);
  }

  Future<void> _cameras() => showYfSheet<void>(
    context,
    scrolls: false,
    builder: (context) => _CameraList(
      onChosen: (id) {
        _viewer.camera(id);
        Navigator.pop(context);
      },
    ),
  );

  @override
  Widget build(BuildContext context) => Theme(
    data: yfTheme(YfBrand.yfcm.dark),
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: KeyBinds(
        autofocus: true,
        binds: {
          YfKey.shoot: (_) => _viewer.press(),
          YfKey.next: (_) => _viewer.step(1),
          YfKey.before: (_) => _viewer.step(-1),
          YfKey.closer: (_) => _viewer.zoom(_now.said.zoom * 1.15),
          YfKey.farther: (_) => _viewer.zoom(_now.said.zoom / 1.15),
          YfKey.timer: (_) => _timer(),
          YfKey.flash: (_) => _flash(),
          YfKey.turn: (_) => _viewer.turn(),
          YfKey.cameras: (_) => unawaited(_cameras()),
          YfKey.usual: (_) => _viewer
            ..zoom(1)
            ..free(),
          YfKey.leave: (_) => _shot ? setState(() => _shot = false) : context.pop(),
        },
        child: Scaffold(
          backgroundColor: Paper.black,
          body: BackdropGroup(
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, box) => box.maxWidth > box.maxHeight ? _lying(context) : _upright(context),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _upright(BuildContext context) => Column(
    children: [
      _top(context),
      Expanded(child: _middle(context)),
      const SizedBox(height: 10),
      const _Zoom(),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: _row(context)),
      ),
    ],
  );

  Widget _lying(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          children: [
            _top(context),
            Expanded(child: _middle(context)),
            const SizedBox(height: 6),
            const _Zoom(),
            const SizedBox(height: 10),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 460),
          child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: _row(context)),
        ),
      ),
    ],
  );

  Widget _top(BuildContext context) {
    final p = context.yf;
    final s = ref.watch(remoteViewerProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          Tap(
            label: 'End the remote'.t,
            onTap: () => context.pop(),
            child: Icon(Ph.x, size: 22, color: p.ink),
          ),
          Expanded(
            child: Column(
              children: [
                YfText(
                  s.said.cameraName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.strong.copyWith(color: p.ink),
                ),
                YfText(
                  s.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.small.copyWith(color: p.inkSoft),
                ),
              ],
            ),
          ),
          if (s.said.flash case final f?)
            Tap(
              label: 'Flash'.t,
              value: {'off': 'Off', 'auto': 'Auto', 'on': 'On', 'always': 'Lamp'}[f]?.t,
              onTap: _flash,
              child: Icon(
                switch (f) {
                  'on' => Ph.lightning,
                  'auto' => Ph.lightningA,
                  'always' => Ph.flashlight,
                  _ => Ph.lightningSlash,
                },
                size: 22,
                color: f == 'off' ? p.ink : p.accentText,
              ),
            )
          else
            const SizedBox(width: 44),
        ],
      ),
    );
  }

  Widget _middle(BuildContext context) {
    final p = context.yf;
    final s = ref.watch(remoteViewerProvider);
    final again = s.status == ViewerStatus.again;
    final why = again
        ? 'The other device is away for a moment. Looking for it.'.t
        : s.said.trouble ?? (s.said.runs ? null : 'There is no picture there now.'.t);
    final picture = s.picture;
    return Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: AspectRatio(
            aspectRatio: s.said.ratio,
            child: LayoutBuilder(
              builder: (context, box) => Listener(
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent) _viewer.zoom(s.said.zoom * (1 - e.scrollDelta.dy / 800));
                },
                child: Semantics(
                  image: true,
                  label: YfWords.of('Live picture of the other device'.t),
                  hint: YfWords.of('Tap for focus and light.'.t),
                  child: GestureDetector(
                    onTapUp: (d) =>
                        _viewer.focus(d.localPosition.dx / box.maxWidth, d.localPosition.dy / box.maxHeight),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: AnimatedOpacity(
                        opacity: again || !s.said.runs ? 0.4 : 1,
                        duration: pace(context, 200),
                        child: picture == null
                            ? ColoredBox(color: p.surface)
                            : Image.memory(
                                picture,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.medium,
                                excludeFromSemantics: true,
                                errorBuilder: (_, _, _) => ColoredBox(color: p.surface),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // The picture blinks with each photo, as on the camera itself.
        IgnorePointer(child: _Blink(presses: s.said.presses)),
        if (s.said.countdown > 0)
          Center(
            child: Semantics(
              liveRegion: true,
              child: YfText(
                '${s.said.countdown}',
                style: YfType.display.copyWith(
                  fontSize: 120,
                  color: Paper.white,
                  shadows: [Shadow(color: Paper.black.withValues(alpha: 0.6), blurRadius: 24)],
                ),
              ),
            ),
          ),
        if (why != null)
          Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Semantics(
                liveRegion: true,
                child: Glass(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: YfText(
                    why,
                    textAlign: TextAlign.center,
                    style: YfType.strong.copyWith(color: p.ink),
                  ),
                ),
              ),
            ),
          ),
        if (_shot && s.shot != null)
          Positioned.fill(
            child: GestureDetector(
              onTap: () => setState(() => _shot = false),
              child: ColoredBox(
                color: Paper.black.withValues(alpha: 0.86),
                child: Center(
                  child: Semantics(
                    label: YfWords.of('The last photo'.t),
                    child: Image.memory(s.shot!, fit: BoxFit.contain, gaplessPlayback: true),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  List<Widget> _row(BuildContext context) {
    final p = context.yf;
    final s = ref.watch(remoteViewerProvider);
    final said = s.said;
    final body = ref.watch(cameraByIdProvider)[said.camera];
    return [
      SizedBox.square(
        dimension: 48,
        child: s.shot == null
            ? const SizedBox()
            : Tap(
                label: 'The last photo'.t,
                round: 14,
                onTap: () => setState(() => _shot = !_shot),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.memory(
                    s.shot!,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                    cacheWidth: 144,
                    gaplessPlayback: true,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
      ),
      Tap(
        label: 'Cameras'.t,
        value: said.cameraName,
        onTap: () => unawaited(_cameras()),
        child: SizedBox.square(
          dimension: 48,
          child: Glass(
            radius: 24,
            child: Center(
              child: body == null ? Icon(Ph.camera, size: 22, color: p.ink) : ref.watch(bodyPictureProvider)(body, 38),
            ),
          ),
        ),
      ),
      _Shutter(on: said.runs && s.status == ViewerStatus.there, counts: said.countdown > 0, onTap: _viewer.press),
      GlassButton(
        icon: Ph.timer,
        label: 'Timer'.t,
        value: said.timer == 0 ? 'Off'.t : '{n} s'.fill({'n': said.timer}),
        on: said.timer > 0,
        onTap: _timer,
      ),
      if (said.canTurn)
        GlassButton(icon: Ph.cameraRotate, label: 'Turn around'.t, onTap: _viewer.turn)
      else
        const SizedBox.square(dimension: 48),
    ];
  }
}

class _Shutter extends StatelessWidget {
  const _Shutter({required this.on, required this.counts, required this.onTap});
  final bool on;
  final bool counts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    label: (counts ? 'Stop the timer' : 'Take a photo').t,
    onTap: on ? onTap : null,
    child: AnimatedOpacity(
      opacity: on ? 1 : 0.4,
      duration: pace(context, 200),
      child: Container(
        width: 76,
        height: 76,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Paper.white, width: 4),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, color: counts ? context.yf.accent : Paper.white),
        ),
      ),
    ),
  );
}

/// Goes dark for a moment with each press.
class _Blink extends StatefulWidget {
  const _Blink({required this.presses});
  final int presses;

  @override
  State<_Blink> createState() => _BlinkState();
}

class _BlinkState extends State<_Blink> with SingleTickerProviderStateMixin {
  late final _go = AnimationController(vsync: this, duration: const Duration(milliseconds: 240), value: 1);

  @override
  void didUpdateWidget(_Blink old) {
    super.didUpdateWidget(old);
    if (widget.presses > old.presses) unawaited(_go.forward(from: 0));
  }

  @override
  void dispose() {
    _go.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: ReverseAnimation(_go).drive(Tween(begin: 0, end: 0.8)),
    child: const ColoredBox(color: Paper.black, child: SizedBox.expand()),
  );
}

/// A line to zoom along, from the widest lens to the farthest, with even steps for the eye.
class _Zoom extends ConsumerWidget {
  const _Zoom();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final said = ref.watch(remoteViewerProvider.select((s) => s.said));
    if (said.most <= said.least) return const SizedBox(height: 44);
    final p = context.yf;
    double to(double zoom) => log(zoom / said.least) / log(said.most / said.least);
    double from(double at) => said.least * pow(said.most / said.least, at);
    String words(double z) => '${z.toStringAsFixed(z < 10 && z != z.roundToDouble() ? 1 : 0)}×';
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            Icon(Ph.magnifyingGlassMinus, size: 18, color: p.inkSoft),
            Expanded(
              child: Semantics(
                label: YfWords.of('Zoom'.t),
                child: Slider(
                  value: to(said.zoom).clamp(0, 1),
                  onChanged: (v) => ref.read(remoteViewerProvider.notifier).zoom(from(v)),
                  semanticFormatterCallback: (v) => words(from(v)),
                ),
              ),
            ),
            SizedBox(
              width: 44,
              child: YfText(
                words(said.zoom),
                textAlign: TextAlign.end,
                style: YfType.numberSmall.copyWith(color: p.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The cameras of the other device, its favourites first.
class _CameraList extends ConsumerStatefulWidget {
  const _CameraList({required this.onChosen});
  final ValueChanged<String> onChosen;

  @override
  ConsumerState<_CameraList> createState() => _CameraListState();
}

class _CameraListState extends ConsumerState<_CameraList> {
  String _said = '';

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final all = ref.watch(remoteViewerProvider.select((s) => s.said.cameras));
    final now = ref.watch(remoteViewerProvider.select((s) => s.said.camera));
    final here = ref.watch(cameraByIdProvider);
    final some = [
      for (final c in all)
        if (c.name.toLowerCase().contains(_said)) c,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText('Cameras there'.t, style: YfType.heading.copyWith(color: p.ink)),
        const SizedBox(height: 12),
        YfField(
          hint: 'Search'.t,
          icon: Ph.magnifyingGlass,
          onChanged: (s) => setState(() => _said = s.toLowerCase().trim()),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 116,
              mainAxisExtent: 104,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: some.length,
            itemBuilder: (context, i) {
              final c = some[i], body = here[c.id];
              return YfPress(
                selected: c.id == now,
                color: c.id == now ? p.accentSoft : p.raised,
                radius: YfRadii.quiet,
                onTap: () => widget.onChosen(c.id),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      Expanded(
                        child: Center(
                          child: body == null
                              ? Icon(Ph.camera, size: 34, color: p.inkSoft)
                              : ref.watch(bodyPictureProvider)(body, 60),
                        ),
                      ),
                      Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.small.copyWith(color: p.ink),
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
