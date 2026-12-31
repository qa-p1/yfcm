import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/beside.dart';
import '../core/capture/capture.dart';
import '../core/capture/native.dart';
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/film/films.dart';
import '../core/keys.dart';
import '../core/live.dart';
import '../core/look/extras.dart';
import '../core/look/paper_view.dart';
import '../core/look/pieces.dart';
import '../core/look/place.dart';
import '../core/looks.dart';
import '../core/modes.dart';
import '../core/pro/by_hand.dart';
import '../core/pro/scope.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/closet.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';
import 'film/over.dart';
import 'controls.dart';
import 'lens_bar.dart';
import 'mode_strip.dart';
import 'modes/pro_modes.dart' show DarkCover;
import 'pro/buttons.dart';
import 'pro/wheels.dart';
import 'picture.dart';
import 'shutter_row.dart';
import 'tools.dart';
import 'top_bar.dart';

/// The first page: the camera, laid out like the one people know.
class CameraPage extends ConsumerStatefulWidget {
  const CameraPage({super.key});

  @override
  ConsumerState<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends ConsumerState<CameraPage> {
  late final AppLifecycleListener _life;
  late final StreamSubscription<Press> _buttons;
  bool _controls = false;
  bool _shelf = false;

  Shooter get _shooter => ref.read(shooterProvider.notifier);

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onResume: () => unawaited(_shooter.open()),
      onPause: () {
        ref.read(modeProvider.notifier).rest();
        // A call comes in: the film ends here and is whole, and only then the camera goes.
        unawaited(ref.read(filmsProvider.notifier).leave().whenComplete(_shooter.close));
        unawaited(ref.read(settingsProvider.notifier).save());
      },
    );
    _buttons = ref.read(captureProvider).buttons.listen((b) {
      if (mounted && b == Press.down && ModalRoute.of(context)!.isCurrent) _shooter.press();
    });
    // There is a minute that comes twice a day.
    ref.listenManual(shotsProvider, (before, now) {
      final t = now.firstOrNull?.taken;
      if (before == null || now.length <= before.length || t == null) return;
      if (t.hour % 12 != 11 || t.minute != 11 || DateTime.now().difference(t).inMinutes > 1) return;
      if (!ref.read(closetProvider).find('wish')) return;
      showYfToast(
        context,
        'You found wish 11.',
        action: 'See it',
        onAction: () => unawaited(context.push('/shelf/wish')),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_shooter.open());
      unawaited(ref.read(darkroomProvider.notifier).resume());
      // A party goes on after somebody closed the app.
      if (ref.read(partyProvider)) unawaited(context.push('/booth'));
    });
  }

  @override
  void dispose() {
    _life.dispose();
    unawaited(_buttons.cancel());
    super.dispose();
  }

  void _show({required bool controls}) => setState(() => _controls = controls);

  /// The shelf as a sheet, or on a computer as a panel beside the picture.
  void _cameras() {
    final beside = ref.read(shelfPanelProvider) != null && _roomBeside(MediaQuery.sizeOf(context));
    if (!beside) return unawaited(context.push('/shelf'));
    setState(() => _shelf = !_shelf);
  }

  static bool _roomBeside(Size page) => page.width >= 860 && page.width > page.height;

  void _tool(String id) => toolOf(id)!.next(ref);

  Map<YfKey, void Function(int)> get _keys => {
    YfKey.shoot: (_) => _shooter.press(),
    YfKey.next: (_) => ref.read(chosenProvider.notifier).step(1),
    YfKey.before: (_) => ref.read(chosenProvider.notifier).step(-1),
    YfKey.favourite: (i) {
      final hearts = ref.read(heartsProvider);
      if (i < hearts.length) ref.read(chosenProvider.notifier).use(hearts[i]);
    },
    YfKey.closer: (_) => _shooter.zoom(ref.read(shooterProvider).zoom * 1.1),
    YfKey.farther: (_) => _shooter.zoom(ref.read(shooterProvider).zoom / 1.1),
    YfKey.brighter: (_) => _light(1 / 3),
    YfKey.darker: (_) => _light(-1 / 3),
    YfKey.usual: (_) => _usual(),
    YfKey.cameras: (_) => _cameras(),
    YfKey.controls: (_) => _show(controls: !_controls),
    YfKey.heartCamera: (_) {
      final c = ref.read(chosenProvider);
      if (c == null) return;
      final hearts = ref.read(settingsProvider).pick(favourites);
      ref.remember(favourites, [
        for (final h in hearts)
          if (h != c.id) h,
        if (!hearts.contains(c.id)) c.id,
      ]);
    },
    YfKey.flash: (_) {
      if (ref.read(shooterProvider).hasFlash) _tool('flash');
    },
    YfKey.timer: (_) => _tool('timer'),
    YfKey.grid: (_) => _tool('grid'),
    YfKey.shape: (_) => _tool('shape'),
    YfKey.date: (_) => _tool('stamp'),
    YfKey.frame: (_) => _tool('frame'),
    YfKey.turn: (_) => unawaited(_shooter.turnAround()),
    YfKey.luck: (_) => ref.read(chosenProvider.notifier).luck(),
    YfKey.bodyView: (_) => ref.remember(bodyViewSetting, !ref.read(settingsProvider).pick(bodyViewSetting)),
    YfKey.allLooks: (_) => unawaited(context.push('/all')),
    YfKey.beside: (_) {
      final beside = ref.read(besideProvider.notifier);
      ref.read(besideProvider).open ? beside.close() : beside.open();
    },
    YfKey.mode: (_) => ref.read(modeProvider.notifier).step(1),
    YfKey.modeBefore: (_) => ref.read(modeProvider.notifier).step(-1),
    YfKey.byHand: (_) {
      if (ref.read(shooterProvider).can.wheels) _tool('wheels');
    },
    YfKey.nextWheel: (_) {
      if (!ref.read(settingsProvider).pick(wheelsSetting)) return;
      ref.read(openWheelProvider.notifier).next();
    },
    YfKey.wheelUp: (_) => turnWheel(ref, 1),
    YfKey.wheelDown: (_) => turnWheel(ref, -1),
    YfKey.chart: (_) {
      const all = ['off', 'bright', 'colours', 'wave'];
      final now = ref.read(settingsProvider).pick(chartSetting);
      ref.remember(chartSetting, all[(all.indexOf(now) + 1) % all.length]);
    },
    YfKey.stripes: (_) {
      final on = !ref.read(settingsProvider).pick(blownSetting);
      ref
        ..remember(blownSetting, on)
        ..remember(drownedSetting, on);
    },
    YfKey.hold: (_) => _shooter.hold(on: !ref.read(shooterProvider).locked),
    YfKey.roll: (_) {
      final last = ref.read(rollProvider).where((s) => s.seen > 0).firstOrNull;
      if (last != null) unawaited(context.push('/roll/${last.id}'));
    },
    YfKey.leave: (_) {
      if (_controls || _shelf) {
        setState(() => _controls = _shelf = false);
      } else {
        _shooter.letGo();
        ref.read(besideProvider.notifier).close();
      }
    },
  };

  void _light(double by) {
    final s = ref.read(shooterProvider);
    if (s.canLight) _shooter.light(s.ev + by);
  }

  void _usual() => _shooter
    ..zoom(1)
    ..letGo();

  @override
  Widget build(BuildContext context) => Theme(
    data: yfTheme(YfBrand.yfcm.dark),
    child: ShutterButtons(
      child: Stack(fit: StackFit.expand, children: [_page(context), const DarkCover()]),
    ),
  );

  Widget _page(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    // The middle button of a mouse goes back to the usual zoom and light.
    child: Listener(
      onPointerDown: (e) {
        if (e.kind == PointerDeviceKind.mouse && e.buttons & kMiddleMouseButton != 0) _usual();
      },
      child: KeyBinds(
        binds: _keys,
        autofocus: true,
        onKeyEvent: _held,
        // Another page that opens meanwhile hears the end of the key, and this one does not.
        onFocusChange: (has) {
          if (!has && mounted) ref.read(besideProvider.notifier).bare(on: false);
        },
        child: Scaffold(
          backgroundColor: CameraColours.ground,
          body: BackdropGroup(
            child: QuietVeil(
              child: LayoutBuilder(
                builder: (context, box) {
                  final side = MediaQuery.paddingOf(context);
                  final back = ref.watch(bodyViewProvider);
                  if (back != null && ref.setting(bodyViewSetting))
                    return _fromBehind(context, back, box.biggest, side);
                  return box.maxWidth > box.maxHeight
                      ? _lying(context, box.biggest, side)
                      : _upright(context, box.biggest, side);
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// X held down shows the picture without its look.
  KeyEventResult _held(FocusNode _, KeyEvent e) {
    if (!YfKey.bare.any.contains(e.logicalKey) || e is KeyRepeatEvent) return KeyEventResult.ignored;
    ref.read(besideProvider.notifier).bare(on: e is KeyDownEvent);
    return KeyEventResult.handled;
  }

  /// There is no picture, and somebody must do something about it.
  bool get _none => !const {
    CaptureStatus.closed,
    CaptureStatus.opening,
    CaptureStatus.running,
  }.contains(ref.watch(shooterProvider.select((s) => s.capture.status)));

  Widget _pictureOrWhy({ValueChanged<int>? onSide}) => _none
      ? NoPicture(
          status: ref.read(shooterProvider).capture.status,
          settings: () => unawaited(NativeCapture.systemSettings()),
        )
      : _picture(onSide: onSide);

  /// The whole page is the back of the camera in use. The controls come over it as they always do.
  Widget _fromBehind(BuildContext context, BodyView back, Size page, EdgeInsets side) => Stack(
    children: [
      Positioned.fill(
        child: back(
          // A finger pulls the whole body along. A mouse is quicker than that, and the picture notices its swipe first.
          picture: _pictureOrWhy(onSide: ref.read(chosenProvider.notifier).step),
          onControls: () => _show(controls: !_controls),
          covered: _controls,
        ),
      ),
      ..._over(
        context,
        Offset.zero & page,
        Rect.fromLTRB(
          max(8, page.width / 2 - 230),
          0,
          min(page.width - 8, page.width / 2 + 230),
          page.height - side.bottom - 8,
        ),
        page.height * 0.62,
        none: false,
      ),
    ],
  );

  Widget _picture({ValueChanged<int>? onSide}) => LiveArea(
    onUp: () => _show(controls: true),
    onSide: _part != null || ref.watch(runProvider).busy
        ? null
        : onSide ?? (by) => ref.read(modeProvider.notifier).step(by),
    small: _part != null,
  );

  /// The few controls of the mode that is on, over the lens buttons.
  Widget _mode({required bool wheel}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: AnimatedSwitcher(
      duration: pace(context, 220),
      child: KeyedSubtree(
        key: ValueKey(ref.watch(modeProvider).id),
        // A wheel that is open needs the room, and the mode waits.
        child: wheel && !ref.watch(runProvider).on
            ? const SizedBox()
            : ref.watch(modeProvider).panel?.call(context) ?? const SizedBox(),
      ),
    ),
  );

  /// The part whose editor is open. Then the whole picture stands small above it, so that all of the work is seen.
  PartTool? get _part {
    if (!_controls) return null;
    final t = toolOf(ref.watch(openToolProvider));
    return t is PartTool ? t : null;
  }

  static Rect _fit(double ratio, Rect room) {
    final size = applyBoxFit(BoxFit.contain, Size(ratio, 1), room.size).destination;
    return Alignment.center.inscribe(size, room);
  }

  /// What lies on the small picture above an editor: its paper, and the thing that a finger moves.
  List<Widget> _onPart(PartTool part, Rect picture, Rect room) {
    final c = ref.watch(chosenProvider);
    final target = ref.watch(targetProvider);
    final live = ref.watch(shooterProvider.select((s) => s.live));
    if (c == null || live == null) return const [];
    final all = Extras.of(ref.watch(settingsProvider));
    final frame = all.on(c, Extra.frame);
    final layer = PlaceLayer(
      glass: all.on(c, Extra.glass),
      stamp: all.on(c, Extra.stamp),
      frame: frame,
      onChanged: (e, to) => ref.remember(extrasSetting, Extras.of(ref.read(settingsProvider)).put(e, to).own),
    );
    return [
      if (part.extra == Extra.frame)
        Positioned.fromRect(
          rect: room.inflate(2),
          child: ColoredBox(
            color: CameraColours.ground,
            child: PaperView(
              frame: frame ?? const {'kind': 'none'},
              ratio: ref.watch(shooterProvider.select((s) => s.ratio)),
              camera: c.name,
              seed: 5,
              picture: (_) => LiveView(live),
              over: PlaceLayer.onPaper(target) ? layer : null,
            ),
          ),
        )
      else
        Positioned.fromRect(
          rect: picture,
          child: ClipRect(child: layer),
        ),
    ];
  }

  Widget _upright(BuildContext context, Size page, EdgeInsets side) {
    final ratio = ref.watch(shooterProvider.select((s) => s.ratio));
    // The strip of the modes stands under the shutter.
    const bar = 48.0, row = 76.0, strip = 52.0;
    final low = max(side.bottom, 10.0) + strip;
    final top = side.top + bar;
    // Between the top bar and the shutter stands a picture of 3:4, as wide as the page if it fits.
    final room = page.height - top - row - 16 - 10 - low;
    var wide = page.width, high = wide / ratio;
    var from = top;
    if (high <= room) {
      // Free room is shared, a little more of it below.
      final usual = min(room, page.width * 4 / 3);
      from = top + (usual - high) / 2 + max(0, room - usual) * 0.35;
    } else {
      // A tall picture goes on under the shutter, as far as the page goes.
      final all = page.height - top - side.bottom;
      if (high > all) {
        high = all;
        wide = high * ratio;
      }
      if (ratio >= 0.74) {
        high = room;
        wide = high * ratio;
      }
    }
    final part = _part;
    final low_ = page.height - low - row - 22;
    // An editor takes the lower part, the picture the rest.
    final panel = part == null ? page.height * 0.62 : max((low_ - top) * 0.52, 214.0);
    final open = Rect.fromLTRB(8, top + 4, page.width - 8, low_ - panel - 10);
    final rect = part == null ? Rect.fromLTWH((page.width - wide) / 2, from, wide, high) : _fit(ratio, open);
    final foot = low + row + 16 + 10;
    return Stack(
      children: [
        AnimatedPositioned.fromRect(
          rect: rect,
          duration: pace(context),
          curve: YfMotion.curve,
          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: _picture()),
        ),
        Positioned(left: 0, right: 0, top: side.top, height: bar, child: const TopBar()),
        Positioned(
          left: 0,
          right: 0,
          bottom: max(foot, page.height - rect.bottom),
          child: part == null && !_none ? _low() : const SizedBox(),
        ),
        if (part == null)
          Positioned(left: 12, right: 12, bottom: low - strip + 4, height: ModeStrip.height, child: const ModeStrip()),
        Positioned(
          left: 16,
          right: 16,
          bottom: low + 10,
          height: row,
          child: ShutterRow(
            controls: _controls,
            onControls: () => _show(controls: !_controls),
          ),
        ),
        ..._over(context, rect, Rect.fromLTRB(8, 0, page.width - 8, low_), panel),
        if (part != null) ..._onPart(part, rect, open),
      ],
    );
  }

  /// In landscape and on a computer the shutter stands on the right.
  Widget _lying(BuildContext context, Size page, EdgeInsets side) {
    final ratio = ref.watch(shooterProvider.select((s) => s.ratio));
    const column = 92.0, bar = 48.0, strip = 52.0;
    final right = side.right + 8;
    // The shelf stands beside the picture, which makes room for it.
    final shelf = _roomBeside(page) && _shelf ? ref.watch(shelfPanelProvider) : null;
    final beside = shelf == null ? 0.0 : min(380.0, page.width * 0.36);
    final left = side.left + (shelf == null ? 0 : beside + 16);
    final roomW = page.width - left - right - column, roomH = page.height - side.top - side.bottom - bar - strip;
    final part = _part;
    final all = Rect.fromLTWH(left, side.top + bar, roomW, roomH);
    final panel = part == null ? 420.0 : min(420.0, roomW * 0.55);
    // An editor stands beside the picture.
    final open = part == null ? all : Rect.fromLTRB(all.left + 8, all.top, all.right - panel - 12, all.bottom);
    final rect = _fit(ratio, open);
    return Stack(
      children: [
        AnimatedPositioned.fromRect(
          rect: rect,
          duration: pace(context),
          curve: YfMotion.curve,
          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: _picture()),
        ),
        AnimatedPositioned(
          duration: pace(context),
          curve: YfMotion.curve,
          left: left,
          width: roomW,
          top: side.top,
          height: bar,
          child: const TopBar(),
        ),
        AnimatedPositioned(
          duration: pace(context),
          curve: YfMotion.curve,
          left: rect.left,
          width: rect.width,
          bottom: page.height - rect.bottom,
          child: part == null && !_none ? _low() : const SizedBox(),
        ),
        if (part == null)
          Positioned(
            left: left,
            width: roomW,
            bottom: side.bottom + 4,
            height: ModeStrip.height,
            child: const ModeStrip(),
          ),
        Positioned(
          right: right,
          width: column,
          top: side.top + 16,
          bottom: side.bottom + 16,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 460),
              child: ShutterRow(
                axis: Axis.vertical,
                onCameras: _cameras,
                controls: _controls,
                onControls: () => _show(controls: !_controls),
              ),
            ),
          ),
        ),
        AnimatedPositioned(
          duration: pace(context),
          curve: YfMotion.curve,
          left: shelf == null ? -min(380.0, page.width * 0.36) - 20 : side.left + 8,
          width: min(380.0, page.width * 0.36),
          top: side.top + 8,
          bottom: side.bottom + 8,
          child: AnimatedSwitcher(
            duration: pace(context, 200),
            child: shelf == null ? const SizedBox() : shelf(() => setState(() => _shelf = false)),
          ),
        ),
        ..._over(
          context,
          _none ? open : rect,
          part == null
              ? Rect.fromLTRB(max(rect.left, rect.right - 420), 0, rect.right, rect.bottom - 8)
              : Rect.fromLTRB(all.right - panel, 0, all.right, all.bottom),
          page.height * 0.8,
        ),
        if (part != null) ..._onPart(part, rect, open),
      ],
    );
  }

  /// A film goes on while somebody zooms. Other modes put pictures together that must fit.
  bool get _zooms => ref.watch(modeProvider).films || ref.watch(filmingProvider);

  /// The lens buttons and above them what the mode offers. While something is on its way the lenses stay as they are.
  Widget _low() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Center(child: _mode(wheel: ref.setting(wheelsSetting) && ref.watch(openWheelProvider) != null)),
      const SizedBox(height: 8),
      const Center(child: WheelStrip()),
      if (ref.setting(wheelsSetting)) const SizedBox(height: 8),
      IgnorePointer(
        ignoring: ref.watch(runProvider).on && !_zooms,
        child: AnimatedOpacity(
          opacity: ref.watch(runProvider).busy && !_zooms ? 0 : 1,
          duration: pace(context, 200),
          child: const Center(child: LensBar()),
        ),
      ),
    ],
  );

  /// What comes and goes over the picture: a reason why there is none, a word about a trouble, the controls.
  List<Widget> _over(BuildContext context, Rect picture, Rect panel, double most, {bool none = true}) {
    final status = ref.watch(shooterProvider.select((s) => s.capture.status));
    final start = ref.watch(startPageProvider);
    return [
      if (none && _none)
        Positioned.fromRect(
          rect: picture,
          child: start != null
              ? ColoredBox(color: CameraColours.ground, child: start(status))
              : NoPicture(status: status, settings: () => unawaited(NativeCapture.systemSettings())),
        ),
      Positioned(
        left: picture.left + 12,
        right: null,
        top: picture.top + 12,
        width: picture.width - 24,
        child: Column(spacing: 8, children: [...ref.watch(cameraSignsProvider), const _Word()]),
      ),
      Positioned(
        left: panel.left,
        width: panel.width,
        top: 0,
        height: panel.bottom,
        child: AnimatedSwitcher(
          duration: pace(context, 320),
          switchInCurve: YfMotion.curve,
          switchOutCurve: YfMotion.curve,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: context.yfCalm
                ? child
                : SlideTransition(
                    position: Tween(begin: const Offset(0, 0.12), end: Offset.zero).animate(a),
                    child: child,
                  ),
          ),
          child: _controls
              ? Stack(
                  children: [
                    // A tap beside the panel closes it.
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        excludeFromSemantics: true,
                        onTap: () => _show(controls: false),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: most),
                        child: Controls(onClose: () => _show(controls: false)),
                      ),
                    ),
                  ],
                )
              : const SizedBox(),
        ),
      ),
    ];
  }
}

/// One sentence when a photo could not be taken or saved. It goes by itself.
class _Word extends ConsumerStatefulWidget {
  const _Word();
  @override
  ConsumerState<_Word> createState() => _WordState();
}

class _WordState extends ConsumerState<_Word> {
  Timer? _away;

  @override
  void dispose() {
    _away?.cancel();
    super.dispose();
  }

  void _done() {
    _away?.cancel();
    ref.read(shooterProvider.notifier).understood();
    ref.read(darkroomProvider.notifier).understood();
  }

  @override
  Widget build(BuildContext context) {
    final Trouble? t =
        ref.watch(shooterProvider.select((s) => s.trouble)) ?? ref.watch(darkroomProvider.select((s) => s.trouble));
    _away?.cancel();
    if (t != null) _away = Timer(const Duration(seconds: 6), _done);
    return AnimatedSwitcher(
      duration: pace(context, 240),
      child: t == null
          ? const SizedBox()
          : Semantics(
              liveRegion: true,
              child: GestureDetector(
                onTap: _done,
                child: Glass(
                  radius: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      YfText(t.what, style: YfType.strong.copyWith(color: CameraColours.ink)),
                      YfText(t.out, style: YfType.caption.copyWith(color: CameraColours.inkSoft)),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
