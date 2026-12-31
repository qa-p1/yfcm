import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/keys.dart';
import '../core/shooter.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'door.dart';
import 'files.dart';

/// Lets the person take a part of the screen and gives it to who takes looks from pictures.
Future<void> lookFromScreen(BuildContext context, WidgetRef ref) async {
  final steal = ref.read(stealFromProvider);
  final path = await ref.read(deskDoorProvider).region();
  if (path != null && steal != null && context.mounted) await steal(context, path);
}

/// The menu of a computer in the top bar: files, many photos, the webcam, keys.
class DeskButton extends ConsumerStatefulWidget {
  const DeskButton({super.key});

  @override
  ConsumerState<DeskButton> createState() => _DeskButtonState();
}

class _DeskButtonState extends ConsumerState<DeskButton> {
  final _menu = OverlayPortalController();
  final _link = LayerLink();

  /// Has the keys while the menu is open.
  final _keys = FocusNode(debugLabel: 'menu');

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_menu.isShowing) return _hide();
    _menu.show();
    WidgetsBinding.instance.addPostFrameCallback((_) => _keys.requestFocus());
  }

  void _hide() {
    _keys.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    _menu.hide();
  }

  void _do(VoidCallback what) {
    _hide();
    what();
  }

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
    link: _link,
    child: OverlayPortal(
      controller: _menu,
      overlayChildBuilder: _open,
      child: Tap(
        label: 'Menu',
        onTap: _toggle,
        child: SizedBox.square(dimension: 44, child: Icon(Ph.list, size: 23, color: context.yf.ink)),
      ),
    ),
  );

  Widget _open(BuildContext context) {
    final files = ref.read(filesProvider);
    final cameras = ref.watch(shooterProvider.select((s) => s.webcams));
    final shooter = ref.read(shooterProvider.notifier);
    ref.watch(settingsWebcam);
    final region = ref.watch(stealFromProvider) != null && (ref.watch(canRegionProvider).value ?? false);
    void go(String to) => _do(() => unawaited(context.push(to)));
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: _hide,
            onSecondaryTap: _hide,
          ),
        ),
        Positioned(
          width: 300,
          child: CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.bottomLeft,
            offset: const Offset(0, 6),
            child: KeyBinds(
              binds: {YfKey.leave: (_) => _hide()},
              child: Focus(
                focusNode: _keys,
                child: TweenAnimationBuilder(
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: pace(context, 180),
                  curve: YfMotion.curve,
                  builder: (context, v, child) => Opacity(
                    opacity: v,
                    child: Transform.scale(
                      scale: context.yfCalm ? 1 : 0.92 + 0.08 * v,
                      alignment: Alignment.topLeft,
                      child: child,
                    ),
                  ),
                  child: Glass(
                    radius: 20,
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Item(Ph.image, 'Open photos', of: YfKey.open, onTap: () => _do(() => unawaited(files.ask()))),
                        _Item(
                          Ph.folderOpen,
                          'Open a folder',
                          of: YfKey.openFolder,
                          onTap: () => _do(() => unawaited(files.askFolder())),
                        ),
                        _Item(Ph.stack, 'Many photos at once', of: YfKey.batch, onTap: () => go('/batch')),
                        if (region)
                          _Item(
                            Ph.selection,
                            'Look from the screen',
                            onTap: () => _do(() => unawaited(lookFromScreen(this.context, ref))),
                          ),
                        const _Line(),
                        if (cameras.length > 1) ...[
                          for (final c in cameras)
                            _Item(
                              Ph.webcam,
                              c.name,
                              on: c.id == shooter.webcam?.id,
                              onTap: () => _do(() => unawaited(shooter.useWebcam(c))),
                            ),
                          const _Line(),
                        ],
                        _Item(Ph.devices, 'Photos from your phone', onTap: () => go('/near')),
                        _Item(Ph.archive, 'Backup', onTap: () => go('/backup')),
                        _Item(
                          Ph.cornersOut,
                          'Whole screen',
                          of: YfKey.full,
                          onTap: () => _do(() => unawaited(ref.read(deskDoorProvider).full())),
                        ),
                        _Item(Ph.gearSix, 'Settings', of: YfKey.settings, onTap: () => go('/settings')),
                        _Item(Ph.keyboard, 'Keys', of: YfKey.help, onTap: () => go('/keys')),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Changes when another webcam was chosen.
final settingsWebcam = Provider((ref) => ref.watch(shooterProvider.select((s) => s.capture.status)));

class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    child: Divider(height: 1, color: context.yf.ink.withValues(alpha: 0.12)),
  );
}

class _Item extends StatelessWidget {
  const _Item(this.icon, this.words, {required this.onTap, this.of, this.on = false});
  final IconData icon;
  final String words;
  final YfKey? of;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Tap(
      label: words,
      selected: on ? true : null,
      round: 14,
      tip: false,
      onTap: onTap,
      child: _Hover(
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              spacing: 12,
              children: [
                Icon(icon, size: 20, color: on ? p.accentText : p.ink),
                Expanded(
                  child: YfText(
                    words,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.body.copyWith(color: on ? p.accentText : p.ink),
                  ),
                ),
                if (on) Icon(Ph.check, size: 16, color: p.accentText),
                if (of != null) YfText(of!.caps.join(' '), style: YfType.caption.copyWith(color: p.inkSoft)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A soft ground under what the mouse rests on.
class _Hover extends StatefulWidget {
  const _Hover({required this.child});
  final Widget child;

  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  bool _on = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _on = true),
    onExit: (_) => setState(() => _on = false),
    child: AnimatedContainer(
      duration: pace(context, 120),
      decoration: BoxDecoration(
        color: context.yf.ink.withValues(alpha: _on ? 0.1 : 0),
        borderRadius: BorderRadius.circular(14),
      ),
      child: widget.child,
    ),
  );
}
