import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/capture/capture.dart';
import '../core/capture/native.dart';
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/looks.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/widgets/glass.dart';
import 'colours.dart';
import 'controls.dart';
import 'lens_bar.dart';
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

  Shooter get _shooter => ref.read(shooterProvider.notifier);

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onResume: () => unawaited(_shooter.open()),
      onPause: () {
        unawaited(_shooter.close());
        unawaited(ref.read(settingsProvider.notifier).save());
      },
    );
    _buttons = ref.read(captureProvider).buttons.listen((b) {
      if (mounted && b == Press.down && ModalRoute.of(context)!.isCurrent) _shooter.press();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_shooter.open());
      unawaited(ref.read(darkroomProvider.notifier).resume());
    });
  }

  @override
  void dispose() {
    _life.dispose();
    unawaited(_buttons.cancel());
    super.dispose();
  }

  void _show({required bool controls}) => setState(() => _controls = controls);

  Map<ShortcutActivator, VoidCallback> get _keys => {
    const SingleActivator(LogicalKeyboardKey.space): _shooter.press,
    const SingleActivator(LogicalKeyboardKey.arrowRight): () => ref.read(chosenProvider.notifier).step(1),
    const SingleActivator(LogicalKeyboardKey.arrowLeft): () => ref.read(chosenProvider.notifier).step(-1),
    const SingleActivator(LogicalKeyboardKey.arrowUp): () => _shooter.zoom(ref.read(shooterProvider).zoom * 1.1),
    const SingleActivator(LogicalKeyboardKey.arrowDown): () => _shooter.zoom(ref.read(shooterProvider).zoom / 1.1),
    const SingleActivator(LogicalKeyboardKey.keyF): () => toolOf('flash')!.next(ref),
    const SingleActivator(LogicalKeyboardKey.keyT): () => toolOf('timer')!.next(ref),
    const SingleActivator(LogicalKeyboardKey.keyG): () => toolOf('grid')!.next(ref),
    const SingleActivator(LogicalKeyboardKey.keyR): () => unawaited(_shooter.turnAround()),
    const SingleActivator(LogicalKeyboardKey.keyC): () => unawaited(context.push('/shelf')),
    const SingleActivator(LogicalKeyboardKey.tab, control: true): () => _show(controls: !_controls),
    const SingleActivator(LogicalKeyboardKey.escape): () {
      _show(controls: false);
      _shooter.letGo();
    },
    for (final (i, k) in const [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ].indexed)
      SingleActivator(k): () {
        final hearts = ref.read(heartsProvider);
        if (i < hearts.length) ref.read(chosenProvider.notifier).use(hearts[i]);
      },
  };

  @override
  Widget build(BuildContext context) => Theme(
    data: yfTheme(YfBrand.yfcm.dark),
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: CallbackShortcuts(
        bindings: _keys,
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: CameraColours.ground,
            body: BackdropGroup(
              child: LayoutBuilder(
                builder: (context, box) {
                  final side = MediaQuery.paddingOf(context);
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

  Widget _picture() => LiveArea(onUp: () => _show(controls: true));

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
    final rect = Rect.fromLTWH((page.width - wide) / 2, from, wide, high);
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
          child: const Center(child: LensBar()),
        ),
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
        ..._over(context, rect, Rect.fromLTRB(8, 0, page.width - 8, page.height - low - row - 22), page.height * 0.62),
      ],
    );
  }

  /// In landscape and on a computer the shutter stands on the right.
  Widget _lying(BuildContext context, Size page, EdgeInsets side) {
    final ratio = ref.watch(shooterProvider.select((s) => s.ratio));
    const column = 92.0, bar = 48.0;
    final right = side.right + 8;
    final roomW = page.width - side.left - right - column, roomH = page.height - side.top - side.bottom - bar - 8;
    final wide = min(roomW, roomH * ratio), high = wide / ratio;
    final rect = Rect.fromLTWH(side.left + (roomW - wide) / 2, side.top + bar + (roomH - high) / 2, wide, high);
    return Stack(
      children: [
        AnimatedPositioned.fromRect(
          rect: rect,
          duration: pace(context),
          curve: YfMotion.curve,
          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: _picture()),
        ),
        Positioned(left: side.left, width: roomW, top: side.top, height: bar, child: const TopBar()),
        Positioned(
          left: rect.left,
          width: rect.width,
          bottom: page.height - rect.bottom,
          child: const Center(child: LensBar()),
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
                controls: _controls,
                onControls: () => _show(controls: !_controls),
              ),
            ),
          ),
        ),
        ..._over(
          context,
          rect,
          Rect.fromLTRB(max(rect.left, rect.right - 420), 0, rect.right, rect.bottom - 8),
          page.height * 0.8,
        ),
      ],
    );
  }

  /// What comes and goes over the picture: a reason why there is none, a word about a trouble, the controls.
  List<Widget> _over(BuildContext context, Rect picture, Rect panel, double most) {
    final status = ref.watch(shooterProvider.select((s) => s.capture.status));
    final none = !const {CaptureStatus.closed, CaptureStatus.opening, CaptureStatus.running}.contains(status);
    return [
      if (none)
        Positioned.fromRect(
          rect: picture,
          child: NoPicture(status: status, settings: () => unawaited(NativeCapture.systemSettings())),
        ),
      Positioned(
        left: picture.left + 12,
        right: null,
        top: picture.top + 12,
        width: picture.width - 24,
        child: const _Word(),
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
                      Text(t.what, style: YfType.strong.copyWith(color: CameraColours.ink)),
                      Text(t.out, style: YfType.caption.copyWith(color: CameraColours.inkSoft)),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
