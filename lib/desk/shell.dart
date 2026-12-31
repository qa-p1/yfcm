import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/keys.dart';
import '../core/rust.dart';
import '../core/shooter.dart';
import '../core/widgets/glass.dart';
import 'batch.dart';
import 'desk_button.dart';
import 'door.dart';
import 'files.dart';
import 'watch.dart';

/// Stands around all pages on a computer: files that are dropped anywhere, keys that work everywhere, the menu of a Mac, and
/// a small sign while photos are made in the background.
class DeskShell extends ConsumerStatefulWidget {
  const DeskShell({super.key, required this.router, required this.words, required this.child});
  final GoRouter router;
  final GlobalKey<ScaffoldMessengerState> words;
  final Widget child;

  @override
  ConsumerState<DeskShell> createState() => _DeskShellState();
}

class _DeskShellState extends ConsumerState<DeskShell> {
  StreamSubscription<DeskEvent>? _events;
  bool _over = false;

  DeskDoor get _door => ref.read(deskDoorProvider);
  Files get _files => ref.read(filesProvider);

  @override
  void initState() {
    super.initState();
    _files
      ..router = widget.router
      ..words = widget.words;
    _events = _door.events.listen((e) {
      switch (e) {
        case DeskFiles(:final paths):
          setState(() => _over = false);
          unawaited(_files.take(paths));
        case DeskDrag(:final over):
          if (over != _over) setState(() => _over = over);
        case DeskCameras():
          unawaited(ref.read(shooterProvider.notifier).lookAgain());
      }
    }, onError: (Object _) {});
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final watcher = ref.read(watcherProvider.notifier);
      unawaited(Rust.ready().then((_) => watcher.resume(), onError: (Object _) {}));
      final first = [...ref.read(startFilesProvider), ...await _door.waiting()];
      if (mounted && first.isNotEmpty) await _files.take(first);
    });
  }

  @override
  void dispose() {
    unawaited(_events?.cancel());
    super.dispose();
  }

  String get _page => widget.router.routerDelegate.currentConfiguration.isEmpty
      ? '/'
      : widget.router.routerDelegate.currentConfiguration.last.matchedLocation;

  /// Opens a page once: a second press closes it.
  void _to(String page) {
    if (_page == page) {
      if (widget.router.canPop()) widget.router.pop();
      return;
    }
    unawaited(widget.router.push(page));
  }

  @override
  Widget build(BuildContext context) {
    final body = KeyBinds(
      binds: {
        YfKey.help: (_) => _to('/keys'),
        YfKey.open: (_) => unawaited(_files.ask()),
        YfKey.openFolder: (_) => unawaited(_files.askFolder()),
        YfKey.batch: (_) => _to('/batch'),
        YfKey.settings: (_) => _to('/settings'),
        YfKey.full: (_) => unawaited(_door.full()),
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          ListenableBuilder(
            listenable: widget.router.routerDelegate,
            builder: (context, _) => _Making(hidden: _page == '/batch', onTap: () => _to('/batch')),
          ),
          IgnorePointer(
            child: AnimatedSwitcher(
              duration: pace(context, 200),
              child: _over ? const _DropHere() : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
    return Platform.isMacOS ? PlatformMenuBar(menus: _menus(), child: body) : body;
  }

  /// The menu at the top of a Mac. Other desktops have it behind the button in the top bar.
  List<PlatformMenuItem> _menus() {
    PlatformMenuItem item(String words, VoidCallback what, [YfKey? key]) =>
        PlatformMenuItem(label: words, shortcut: key?.activator, onSelected: what);
    PlatformMenuItem own(PlatformProvidedMenuItemType type) => PlatformProvidedMenuItem(type: type);
    final region = ref.watch(canRegionProvider).value ?? false;
    return [
      PlatformMenu(
        label: 'yfcm',
        menus: [
          PlatformMenuItemGroup(members: [own(PlatformProvidedMenuItemType.about)]),
          PlatformMenuItemGroup(members: [item('Settings…', () => _to('/settings'), YfKey.settings)]),
          PlatformMenuItemGroup(members: [own(PlatformProvidedMenuItemType.servicesSubmenu)]),
          PlatformMenuItemGroup(
            members: [
              own(PlatformProvidedMenuItemType.hide),
              own(PlatformProvidedMenuItemType.hideOtherApplications),
              own(PlatformProvidedMenuItemType.showAllApplications),
            ],
          ),
          PlatformMenuItemGroup(members: [own(PlatformProvidedMenuItemType.quit)]),
        ],
      ),
      PlatformMenu(
        label: 'File',
        menus: [
          PlatformMenuItemGroup(
            members: [
              item('Open Photos…', () => unawaited(_files.ask()), YfKey.open),
              item('Open Folder…', () => unawaited(_files.askFolder()), YfKey.openFolder),
            ],
          ),
          PlatformMenuItemGroup(
            members: [
              item('Many Photos at Once', () => _to('/batch'), YfKey.batch),
              if (region)
                item('Look from the Screen…', () {
                  final c = widget.router.routerDelegate.navigatorKey.currentContext;
                  if (c != null) unawaited(lookFromScreen(c, ref));
                }),
              item('Photos from Your Phone…', () => _to('/near')),
              item('Backup…', () => _to('/backup')),
            ],
          ),
        ],
      ),
      PlatformMenu(
        label: 'Window',
        menus: [
          own(PlatformProvidedMenuItemType.minimizeWindow),
          own(PlatformProvidedMenuItemType.zoomWindow),
          own(PlatformProvidedMenuItemType.toggleFullScreen),
        ],
      ),
      PlatformMenu(label: 'Help', menus: [item('Keys', () => _to('/keys'))]),
    ];
  }
}

/// While something is held over the window.
class _DropHere extends StatelessWidget {
  const _DropHere();

  @override
  Widget build(BuildContext context) => Theme(
    data: yfTheme(YfBrand.yfcm.dark),
    child: Builder(
      builder: (context) {
        final p = context.yf;
        return Container(
          margin: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.bg.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.accent, width: 2.5),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 14,
              children: [
                const YfBadge(Ph.downloadSimple, size: 68, filled: true),
                YfText(
                  'Let go to open',
                  style: YfType.heading.copyWith(color: p.ink, decoration: TextDecoration.none),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Says that photos are being made while another page is open, and leads back to them.
class _Making extends ConsumerWidget {
  const _Making({required this.hidden, required this.onTap});
  final bool hidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(batchProvider);
    final show = !hidden && (s.busy || s.trouble != null);
    return Align(
      alignment: Alignment.bottomLeft,
      child: AnimatedSwitcher(
        duration: pace(context, 240),
        child: !show
            ? const SizedBox.shrink()
            : Theme(
                data: yfTheme(YfBrand.yfcm.dark),
                child: Builder(
                  builder: (context) {
                    final p = context.yf;
                    return Padding(
                      padding: const EdgeInsets.all(14),
                      child: Tap(
                        label: s.trouble == null
                            ? 'Developing ${s.over} of ${s.items.length}. Show them'
                            : '${s.trouble!.what} Show them',
                        round: 22,
                        tip: false,
                        onTap: onTap,
                        child: Glass(
                          radius: 22,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 10,
                            children: [
                              SizedBox.square(
                                dimension: 18,
                                child: s.trouble != null
                                    ? Icon(Ph.warningCircle, size: 18, color: p.warn)
                                    : CircularProgressIndicator(
                                        value: s.items.isEmpty ? null : s.over / s.items.length,
                                        strokeWidth: 2.6,
                                        color: p.accent,
                                        backgroundColor: p.line,
                                      ),
                              ),
                              YfText(
                                s.trouble?.what ?? '${s.over} of ${s.items.length}',
                                style: YfType.strong.copyWith(color: p.ink, decoration: TextDecoration.none),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }
}
