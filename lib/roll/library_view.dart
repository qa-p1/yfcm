import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/errors.dart';
import '../core/files/share.dart';
import '../core/keys.dart';
import '../core/library.dart';
import '../core/paper.dart';
import '../core/settings.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'grouped_grid.dart';

/// A computer looks into a folder, a phone into its photo library.
final bool _folder = Platform.isLinux || Platform.isWindows || Platform.isMacOS;

/// The photos of the device itself, seen where they are. Nothing is copied before somebody edits one.
class LibraryView extends ConsumerStatefulWidget {
  const LibraryView({super.key, required this.above, required this.buttons});

  /// The switch of the page around it, below the bar.
  final Widget above;
  final List<Widget> buttons;

  @override
  ConsumerState<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends ConsumerState<LibraryView> with WidgetsBindingObserver {
  final _scroll = ScrollController();
  final _picked = <String>{};
  bool _picking = false;
  double _columns = 0;
  double _from = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Back from the settings of the system, where more may be allowed now.
    if (s == AppLifecycleState.resumed && ref.read(libraryProvider).access != LibraryAccess.all) {
      unawaited(ref.read(libraryProvider.notifier).again());
    }
  }

  void _stop() => setState(() {
    _picking = false;
    _picked.clear();
  });

  void _pick(LibraryItem x) => setState(() {
    _picking = true;
    if (!_picked.remove(x.id)) _picked.add(x.id);
  });

  static Future<void> chooseFolder(WidgetRef ref) async {
    final to = await getDirectoryPath();
    if (to == null) return;
    String? mark;
    if (Platform.isMacOS) {
      mark = await const MethodChannel('yfcm/desk').invokeMethod<String>('remember', to).onError((_, _) => null);
    }
    ref
      ..remember(libraryMark, mark ?? '')
      ..remember(libraryFolder, to);
  }

  Future<void> _bring(List<LibraryItem> items) async {
    final keeper = ref.read(libraryProvider.notifier);
    var n = 0;
    try {
      for (final x in items) {
        await keeper.bring(x);
        n++;
      }
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    }
    if (!mounted) return;
    _stop();
    if (n > 0) showYfToast(context, '${counted(n, 'photo')} in your roll.');
  }

  Future<void> _share(List<LibraryItem> items) async {
    try {
      await shareLibrary(ref, items);
      if (mounted) _stop();
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    }
  }

  /// The days with how many photos each has, and where each begins. Counted once for a list, because it can be long.
  (List<(String, int)>, List<int>) _days = const ([], []);
  List<LibraryItem>? _daysOf;

  void _count(List<LibraryItem> items) {
    if (identical(items, _daysOf)) return;
    _daysOf = items;
    final groups = <(String, int)>[], starts = <int>[];
    DateTime? day;
    for (final (i, x) in items.indexed) {
      final t = x.taken;
      if (day == null || t.day != day.day || t.month != day.month || t.year != day.year) {
        day = t;
        starts.add(i);
        groups.add((dayWords(t), 0));
      }
      groups.last = (groups.last.$1, groups.last.$2 + 1);
    }
    _days = (groups, starts);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(libraryProvider);
    final library = ref.watch(photoLibraryProvider);
    final wide = MediaQuery.sizeOf(context).width;
    if (_columns == 0) _columns = (wide / 100).clamp(4, 12).roundToDouble();
    final columns = _columns.round();
    _count(s.items);
    final (groups, starts) = _days;
    final picked = [
      for (final x in s.items)
        if (_picked.contains(x.id)) x,
    ];
    final folder = ref.setting(libraryFolder);
    return PopScope(
      canPop: !_picking,
      onPopInvokedWithResult: (gone, _) => gone ? null : _stop(),
      child: KeyBinds(
        autofocus: true,
        binds: {YfKey.backFromAll: (_) => _picking ? _stop() : context.pop()},
        child: Scaffold(
          body: BackdropGroup(
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    onScaleStart: (_) => _from = _columns,
                    onScaleUpdate: (d) {
                      if (d.pointerCount > 1) setState(() => _columns = (_from / d.scale).clamp(3, 14));
                    },
                    child: Scrollbar(
                      controller: _scroll,
                      interactive: true,
                      child: CustomScrollView(
                        controller: _scroll,
                        slivers: [
                          SliverToBoxAdapter(child: _bar(context, picked.length)),
                          SliverToBoxAdapter(child: widget.above),
                          if (s.access == LibraryAccess.some)
                            SliverToBoxAdapter(
                              child: _Note(
                                'yfcm sees only the photos that you chose.',
                                button: 'Choose more',
                                onTap: () => unawaited(ref.read(libraryProvider.notifier).more()),
                              ),
                            ),
                          if (_folder && folder.isNotEmpty)
                            SliverToBoxAdapter(
                              child: _Note(folder, button: 'Another folder', onTap: () => unawaited(chooseFolder(ref))),
                            ),
                          if (s.items.isEmpty)
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(20, 24, 20, 90),
                                child: s.ready ? _empty(context, s.access) : const SizedBox(),
                              ),
                            )
                          else
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              sliver: GroupedGrid(
                                groups: groups,
                                columns: columns,
                                cell: (g, i) {
                                  final x = s.items[starts[g] + i];
                                  return _Cell(
                                    x,
                                    library: library,
                                    size: wide / columns,
                                    picking: _picking,
                                    picked: _picked.contains(x.id),
                                    onHold: () {
                                      unawaited(HapticFeedback.mediumImpact());
                                      _pick(x);
                                    },
                                    onTap: () => _picking ? _pick(x) : _look(s.items, starts[g] + i),
                                  );
                                },
                              ),
                            ),
                          const SliverToBoxAdapter(child: SizedBox(height: 120)),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: MediaQuery.paddingOf(context).bottom + 14,
                  child: AnimatedSwitcher(
                    duration: pace(context, 240),
                    child: !_picking || picked.isEmpty
                        ? const SizedBox()
                        : Center(
                            child: Glass(
                              radius: 30,
                              padding: const EdgeInsets.all(6),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 8,
                                children: [
                                  GlassButton(icon: Ph.export, label: 'Share', onTap: () => unawaited(_share(picked))),
                                  if (picked.every((x) => !x.film))
                                    GlassButton(
                                      icon: Ph.downloadSimple,
                                      label: 'Into the roll',
                                      onTap: () => unawaited(_bring(picked)),
                                    ),
                                ],
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _look(List<LibraryItem> all, int at) => unawaited(
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: pace(context, 320),
        reverseTransitionDuration: pace(context, 260),
        pageBuilder: (_, _, _) => LibraryViewer(all, at),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ),
    ),
  );

  Widget _bar(BuildContext context, int n) {
    final p = context.yf;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, 8),
      child: Row(
        children: [
          GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: () => context.pop()),
          const SizedBox(width: 12),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: YfText(_picking ? '$n chosen' : 'Photos', style: YfType.heading.copyWith(color: p.ink)),
            ),
          ),
          if (_picking)
            Tap(
              label: 'Done',
              onTap: _stop,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: YfText('Done', style: YfType.strong.copyWith(color: p.accentText)),
              ),
            )
          else
            for (final b in [
              ...widget.buttons,
              if (ref.watch(libraryProvider.select((s) => s.items.isNotEmpty)))
                GlassButton(
                  icon: Ph.checkCircle,
                  label: 'Choose',
                  size: 44,
                  onTap: () => setState(() => _picking = true),
                ),
            ])
              Padding(padding: const EdgeInsets.only(left: 6), child: b),
        ],
      ),
    );
  }

  Widget _empty(BuildContext context, LibraryAccess may) {
    if (_folder) {
      final had = ref.setting(libraryFolder).isNotEmpty;
      return YfEmpty(
        icon: Ph.folderOpen,
        title: !had
            ? 'Photos of this computer'
            : may == LibraryAccess.refused
            ? 'The folder is not there'
            : 'No photos in this folder',
        detail: had ? 'Choose another one. yfcm looks into all folders in it.' : 'Choose a folder, and its photos are seen here. They stay where they are, and yfcm copies one only when you edit it.',
        action: had ? null : YfPrimaryButton(label: 'Choose a folder', onTap: () => unawaited(chooseFolder(ref))),
      );
    }
    return switch (may) {
      LibraryAccess.ask => YfEmpty(
        icon: Ph.images,
        title: 'Photos of this phone',
        detail: 'They are seen here and stay where they are. yfcm copies one only when you edit it.',
        action: YfPrimaryButton(label: 'Show them', onTap: () => unawaited(ref.read(libraryProvider.notifier).ask())),
      ),
      LibraryAccess.refused => YfEmpty(
        icon: Ph.lockSimple,
        title: 'yfcm may not see your photos',
        detail: 'Allow it in the settings of the system. Bringing single photos in works without it.',
        action: YfPrimaryButton(
          label: 'Settings',
          onTap: () => unawaited(const MethodChannel('yfcm/capture').invokeMethod<void>('settings')),
        ),
      ),
      _ => const YfEmpty(icon: Ph.images, title: 'No photos yet', detail: 'There is nothing in your photo library.'),
    };
  }
}

/// Hands photos of the library to another app, as they are.
Future<void> shareLibrary(WidgetRef ref, List<LibraryItem> items) async {
  final library = ref.read(photoLibraryProvider);
  final files = [for (final x in items) ?await library.file(x)];
  if (files.isEmpty) throw YfTrouble(Trouble.openFailed);
  await shareFiles([for (final f in files) f.path]);
}

class _Note extends StatelessWidget {
  const _Note(this.words, {required this.button, required this.onTap});
  final String words;
  final String button;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: YfText(
              words,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
          ),
          Tap(
            label: button,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: YfText(button, style: YfType.strong.copyWith(color: p.accentText)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(
    this.item, {
    required this.library,
    required this.size,
    required this.picking,
    required this.picked,
    required this.onTap,
    required this.onHold,
  });
  final LibraryItem item;
  final PhotoLibrary library;
  final double size;
  final bool picking;
  final bool picked;
  final VoidCallback onTap;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    // A few sizes only, so that pulling two fingers does not ask for every photo again at each step.
    final px = size * MediaQuery.devicePixelRatioOf(context);
    final want = px <= 160 ? 160 : (px <= 280 ? 280 : 480);
    return Semantics(
      button: true,
      selected: picking ? picked : null,
      label: YfWords.of('${item.film ? 'Film' : 'Photo'}, ${dayWords(item.taken)}, ${timeWords(item.taken)}'),
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onHold,
        onSecondaryTap: onHold,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedPadding(
              duration: pace(context, 160),
              padding: EdgeInsets.all(picked ? 8 : 0),
              child: ColoredBox(
                color: p.raised,
                child: Image(
                  image: LibraryPicture(library, item, want),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) =>
                      Center(child: Icon(item.film ? Ph.filmStrip : Ph.imageBroken, size: 20, color: p.inkFaint)),
                ),
              ),
            ),
            if (item.film) const Positioned(left: 6, bottom: 6, child: Icon(PhFill.play, size: 13, color: Paper.white)),
            if (picking)
              Positioned(
                right: 6,
                bottom: 6,
                child: Icon(picked ? PhFill.checkCircle : Ph.circle, size: 22, color: picked ? p.accent : Paper.white),
              ),
          ],
        ),
      ),
    );
  }
}

/// One photo of the library on black ground, with what can be done with it.
class LibraryViewer extends ConsumerStatefulWidget {
  const LibraryViewer(this.items, this.start, {super.key});
  final List<LibraryItem> items;
  final int start;

  @override
  ConsumerState<LibraryViewer> createState() => _LibraryViewerState();
}

class _LibraryViewerState extends ConsumerState<LibraryViewer> {
  late final _pages = PageController(initialPage: widget.start);
  late int _at = widget.start;
  bool _busy = false;
  bool _bare = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int by) => unawaited(
    _pages.animateToPage(
      (_at + by).clamp(0, widget.items.length - 1),
      duration: pace(context, 260),
      curve: YfMotion.curve,
    ),
  );

  Future<void> _do(Future<void> Function() what) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await what();
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Now it is copied, and from here on it is a photo of the roll.
  Future<void> _edit(LibraryItem x, String way) => _do(() async {
    final shot = await ref.read(libraryProvider.notifier).bring(x);
    if (mounted) await context.push('/$way/${shot.id}');
  });

  @override
  Widget build(BuildContext context) => Theme(
    data: yfTheme(YfBrand.yfcm.dark),
    child: Builder(
      builder: (context) {
        final p = context.yf;
        final x = widget.items[_at];
        final library = ref.watch(photoLibraryProvider);
        final size = MediaQuery.sizeOf(context),
            px = (size.shortestSide * MediaQuery.devicePixelRatioOf(context)).round();
        return KeyBinds(
          autofocus: true,
          binds: {
            YfKey.back: (_) => Navigator.pop(context),
            YfKey.nextPhoto: (_) => _go(1),
            YfKey.photoBefore: (_) => _go(-1),
            YfKey.share: (_) => unawaited(_do(() => shareLibrary(ref, [x]))),
            if (!x.film) YfKey.edit: (_) => unawaited(_edit(x, 'edit')),
          },
          child: Scaffold(
            backgroundColor: Paper.black,
            body: BackdropGroup(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    onTap: () => setState(() => _bare = !_bare),
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: widget.items.length,
                      onPageChanged: (i) => setState(() => _at = i),
                      itemBuilder: (_, i) => Semantics(
                        image: true,
                        label: YfWords.of('Photo, ${dayWords(widget.items[i].taken)}'),
                        child: InteractiveViewer(
                          maxScale: 8,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              // The small one is there at once, the large one comes over it.
                              for (final want in [280, px])
                                Image(
                                  image: LibraryPicture(library, widget.items[i], want),
                                  fit: BoxFit.contain,
                                  gaplessPlayback: true,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) => want == px
                                      ? const SizedBox()
                                      : Center(child: Icon(Ph.filmStrip, size: 40, color: p.inkFaint)),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    ignoring: _bare,
                    child: AnimatedOpacity(
                      duration: pace(context, 180),
                      opacity: _bare ? 0 : 1,
                      child: SafeArea(
                        minimum: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                GlassButton(
                                  icon: Ph.caretLeft,
                                  label: 'Back',
                                  size: 44,
                                  onTap: () => Navigator.pop(context),
                                ),
                                Expanded(
                                  child: Column(
                                    children: [
                                      YfText(dayWords(x.taken), style: YfType.strong.copyWith(color: p.ink)),
                                      YfText(timeWords(x.taken), style: YfType.caption.copyWith(color: p.inkSoft)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 44),
                              ],
                            ),
                            const Spacer(),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              spacing: 14,
                              children: [
                                GlassButton(
                                  icon: Ph.export,
                                  label: 'Share',
                                  onTap: _busy ? null : () => unawaited(_do(() => shareLibrary(ref, [x]))),
                                ),
                                if (!x.film) ...[
                                  GlassButton(
                                    icon: Ph.squaresFour,
                                    label: 'All looks on this photo',
                                    onTap: _busy ? null : () => unawaited(_edit(x, 'all')),
                                  ),
                                  GlassButton(
                                    icon: Ph.slidersHorizontal,
                                    label: 'Edit',
                                    onTap: _busy ? null : () => unawaited(_edit(x, 'edit')),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
