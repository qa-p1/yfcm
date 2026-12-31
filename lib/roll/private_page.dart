import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/errors.dart';
import '../core/files/share.dart';
import '../core/keys.dart';
import '../core/paper.dart';
import '../core/private.dart';
import '../core/rust.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'actions.dart';
import 'grouped_grid.dart';

/// What this device can ask for in place of the code, once the library is there.
final deviceKeyProvider = FutureProvider.autoDispose<({DeviceKey? can, bool on})>((ref) async {
  await Rust.loaded();
  final can = await ref.watch(privateDoorProvider).can();
  return (can: can, on: ref.read(privateProvider.notifier).byDevice);
});

String _by(DeviceKey k) => switch (k) {
  DeviceKey.face => 'your face',
  DeviceKey.finger => 'your finger',
  DeviceKey.either => 'your face or finger',
};
IconData _sign(DeviceKey k) => k == DeviceKey.finger ? Ph.fingerprint : Ph.userFocus;

/// Photos that nobody else is to see. The page is locked again as soon as it is left, or the app goes to the back.
class PrivatePage extends ConsumerStatefulWidget {
  const PrivatePage({super.key});

  @override
  ConsumerState<PrivatePage> createState() => _PrivatePageState();
}

class _PrivatePageState extends ConsumerState<PrivatePage> with WidgetsBindingObserver {
  // Read at once, because they are needed when this page is gone.
  late final PrivateAlbum _album;
  late final PrivateDoor _door;
  final _picked = <String>{};
  bool _picking = false;
  bool _covered = false;
  Timer? _away;

  bool get _phone => Platform.isIOS || Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    _album = ref.read(privateProvider.notifier);
    _door = ref.read(privateDoorProvider);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_door.curtain(true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _away?.cancel();
    unawaited(_door.curtain(false));
    // Not while the widgets are being taken down.
    scheduleMicrotask(_album.lock);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    _away?.cancel();
    switch (s) {
      case AppLifecycleState.resumed:
        setState(() => _covered = false);
      case AppLifecycleState.inactive:
        // The list of open apps shows a picture of the page. A window without focus is no such thing.
        if (_phone) setState(() => _covered = true);
        if (!_phone) _away = Timer(const Duration(minutes: 2), _lock);
      case AppLifecycleState.hidden || AppLifecycleState.paused || AppLifecycleState.detached:
        _lock();
    }
  }

  void _lock() {
    _stop();
    _album.lock();
  }

  void _stop() {
    if (mounted) {
      setState(() {
        _picking = false;
        _picked.clear();
      });
    }
  }

  void _pick(PrivateShot s) => setState(() {
    _picking = true;
    if (!_picked.remove(s.folder)) _picked.add(s.folder);
  });

  Future<void> _try(Future<void> Function() what) async {
    try {
      await what();
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(privateProvider);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (s.open) _inside(s) else const PrivateGate(),
        if (_covered)
          ColoredBox(
            color: context.yf.bg,
            child: Center(child: Icon(Ph.lockKey, size: 40, color: context.yf.inkFaint)),
          ),
      ],
    );
  }

  Widget _inside(PrivateState s) {
    final p = context.yf;
    final wide = MediaQuery.sizeOf(context).width, columns = (wide / 130).clamp(3, 9).round();
    final days = <String, List<PrivateShot>>{};
    for (final x in s.shots) {
      (days[dayWords(x.shot.taken)] ??= []).add(x);
    }
    final groups = days.entries.toList();
    final picked = [
      for (final x in s.shots)
        if (_picked.contains(x.folder)) x,
    ];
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
                CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, 8),
                        child: Row(
                          spacing: 6,
                          children: [
                            GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: () => context.pop()),
                            const SizedBox(width: 6),
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: YfText(
                                  _picking ? '${picked.length} chosen' : 'Private',
                                  style: YfType.heading.copyWith(color: p.ink),
                                ),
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
                            else ...[
                              if (s.shots.isNotEmpty)
                                GlassButton(
                                  icon: Ph.checkCircle,
                                  label: 'Choose',
                                  size: 44,
                                  onTap: () => setState(() => _picking = true),
                                ),
                              GlassButton(
                                icon: Ph.gearSix,
                                label: 'Code and lock',
                                size: 44,
                                onTap: () => unawaited(showYfSheet<void>(context, builder: (_) => const _LockSheet())),
                              ),
                              GlassButton(icon: Ph.lockKey, label: 'Lock now', size: 44, onTap: _lock),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (s.left > 0 || s.lost > 0)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: YfText(
                            s.left > 0
                                ? '${counted(s.left, 'photo')} to go'
                                : '${counted(s.lost, 'photo')} cannot be read any more. The others are whole.',
                            style: YfType.caption.copyWith(color: s.left > 0 ? p.inkSoft : p.warn),
                          ),
                        ),
                      ),
                    if (s.shots.isEmpty)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(20, 24, 20, 90),
                          child: YfEmpty(
                            icon: Ph.lockKey,
                            title: 'Nothing in here yet',
                            detail: 'Choose photos in the roll, then More, then Private album.',
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        sliver: GroupedGrid(
                          groups: [for (final g in groups) (g.key, g.value.length)],
                          columns: columns,
                          cell: (g, i) {
                            final x = groups[g].value[i];
                            return _Cell(
                              x,
                              key: ValueKey(x.folder),
                              size: wide / columns,
                              picked: _picked.contains(x.folder),
                              picking: _picking,
                              onTap: () => _picking ? _pick(x) : _look(s.shots, x),
                              onHold: () => _pick(x),
                            );
                          },
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 120)),
                  ],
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
                            child: PrivateTools(picked, onDone: _stop, run: _try),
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

  void _look(List<PrivateShot> all, PrivateShot at) => unawaited(
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => PrivateViewer(all, all.indexOf(at)),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ),
    ),
  );
}

/// What can be done with private photos.
class PrivateTools extends ConsumerWidget {
  const PrivateTools(this.shots, {super.key, required this.onDone, required this.run});
  final List<PrivateShot> shots;
  final VoidCallback onDone;
  final Future<void> Function(Future<void> Function()) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final album = ref.read(privateProvider.notifier);
    return Glass(
      radius: 30,
      padding: const EdgeInsets.all(6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          GlassButton(
            icon: Ph.export,
            label: 'Share',
            onTap: () => unawaited(
              run(() async {
                final yes = await askFirst(
                  context,
                  title: 'Share from the private album?',
                  says: 'The other app gets a copy that is not locked.',
                  yes: 'Share a copy',
                );
                if (!yes) return;
                await shareFiles([
                  for (final s in shots) (await album.lay(s, s.shot.isFilm ? s.shot.original : 'view.jpg')).path,
                ]);
              }),
            ),
          ),
          GlassButton(
            icon: Ph.lockKeyOpen,
            label: 'Back into the roll',
            onTap: () => unawaited(
              run(() async {
                final n = await album.takeOut(shots);
                onDone();
                if (context.mounted) showYfToast(context, '${counted(n, 'photo')} back in the roll.');
              }),
            ),
          ),
          GlassButton(
            icon: Ph.trash,
            label: 'Delete for good',
            onTap: () => unawaited(
              run(() async {
                final yes = await askFirst(
                  context,
                  title: shots.length == 1 ? 'Delete this photo for good?' : 'Delete ${shots.length} photos for good?',
                  says: 'There is no bin for private photos.',
                  yes: 'Delete for good',
                  no: 'Keep',
                );
                if (!yes) return;
                await album.delete(shots);
                onDone();
              }),
            ),
          ),
        ],
      ),
    );
  }
}

/// A picture that is only in memory.
class PrivatePicture extends ConsumerStatefulWidget {
  const PrivatePicture(this.shot, {super.key, this.size, this.fit = BoxFit.cover});
  final PrivateShot shot;
  final double? size;
  final BoxFit fit;

  @override
  ConsumerState<PrivatePicture> createState() => _PrivatePictureState();
}

class _PrivatePictureState extends ConsumerState<PrivatePicture> {
  late final Future<Uint8List?> _bytes = ref.read(privateProvider.notifier).view(widget.shot);

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: widget.size == null ? Paper.clear : context.yf.raised,
    child: FutureBuilder(
      future: _bytes,
      builder: (context, got) {
        if (got.data case final bytes?) {
          return Image.memory(
            bytes,
            fit: widget.fit,
            cacheWidth: widget.size == null ? null : (widget.size! * MediaQuery.devicePixelRatioOf(context)).round(),
            gaplessPlayback: true,
          );
        }
        return got.connectionState == ConnectionState.done
            ? Center(
                child: Icon(
                  widget.shot.shot.isFilm ? Ph.filmStrip : Ph.imageBroken,
                  size: 22,
                  color: context.yf.inkFaint,
                ),
              )
            : const SizedBox.expand();
      },
    ),
  );
}

class _Cell extends StatelessWidget {
  const _Cell(
    this.shot, {
    super.key,
    required this.size,
    required this.picked,
    required this.picking,
    required this.onTap,
    required this.onHold,
  });
  final PrivateShot shot;
  final double size;
  final bool picked;
  final bool picking;
  final VoidCallback onTap;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: picking ? picked : null,
    label: YfWords.of('Private photo, ${dayWords(shot.shot.taken)}'),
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
            child: PrivatePicture(shot, size: size),
          ),
          if (picking)
            Positioned(
              right: 6,
              bottom: 6,
              child: Icon(
                picked ? PhFill.checkCircle : Ph.circle,
                size: 22,
                color: picked ? context.yf.accent : Paper.white,
              ),
            ),
        ],
      ),
    ),
  );
}

/// Private photos, one at a time on black ground.
class PrivateViewer extends ConsumerStatefulWidget {
  const PrivateViewer(this.shots, this.start, {super.key});
  final List<PrivateShot> shots;
  final int start;

  @override
  ConsumerState<PrivateViewer> createState() => _PrivateViewerState();
}

class _PrivateViewerState extends ConsumerState<PrivateViewer> {
  late final _pages = PageController(initialPage: widget.start);
  late int _at = widget.start;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int by) => unawaited(
    _pages.animateToPage(
      (_at + by).clamp(0, widget.shots.length - 1),
      duration: pace(context, 260),
      curve: YfMotion.curve,
    ),
  );

  @override
  Widget build(BuildContext context) {
    // Locked while it was open: nothing of it stays on the screen.
    ref.listen(privateProvider.select((s) => s.open), (_, open) {
      if (!open) Navigator.of(context).pop();
    });
    final open = ref.watch(privateProvider.select((s) => s.open));
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: Builder(
        builder: (context) {
          final p = context.yf;
          final s = widget.shots[_at];
          return KeyBinds(
            autofocus: true,
            binds: {
              YfKey.back: (_) => Navigator.pop(context),
              YfKey.nextPhoto: (_) => _go(1),
              YfKey.photoBefore: (_) => _go(-1),
            },
            child: Scaffold(
              backgroundColor: Paper.black,
              body: BackdropGroup(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (open)
                      PageView.builder(
                        controller: _pages,
                        itemCount: widget.shots.length,
                        onPageChanged: (i) => setState(() => _at = i),
                        itemBuilder: (_, i) => Semantics(
                          image: true,
                          label: YfWords.of('Private photo, ${dayWords(widget.shots[i].shot.taken)}'),
                          child: InteractiveViewer(
                            maxScale: 8,
                            child: PrivatePicture(
                              widget.shots[i],
                              key: ValueKey(widget.shots[i].folder),
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                    SafeArea(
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
                                child: YfText(
                                  '${dayWords(s.shot.taken)}, ${timeWords(s.shot.taken)}',
                                  textAlign: TextAlign.center,
                                  style: YfType.strong.copyWith(color: p.ink),
                                ),
                              ),
                              const SizedBox(width: 44),
                            ],
                          ),
                          const Spacer(),
                          PrivateTools(
                            [s],
                            onDone: () => Navigator.pop(context),
                            run: (what) async {
                              try {
                                await what();
                              } on YfTrouble catch (e) {
                                if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
                              }
                            },
                          ),
                        ],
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
}

/// The closed door: makes a code the first time, and asks for it from then on.
class PrivateGate extends ConsumerStatefulWidget {
  const PrivateGate({super.key, this.inSheet = false, this.onOpen});

  /// Shown in a sheet over another page, without a bar of its own.
  final bool inSheet;
  final VoidCallback? onOpen;

  @override
  ConsumerState<PrivateGate> createState() => _PrivateGateState();
}

class _PrivateGateState extends ConsumerState<PrivateGate> {
  final _code = TextEditingController();
  String? _first;
  String? _says;
  bool _busy = false;
  bool _letters = false;
  Timer? _clock;

  PrivateAlbum get _album => ref.read(privateProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Face or finger is asked for at once, so that the usual way needs no tap at all.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!ref.read(privateProvider).made) return;
      final by = await ref.read(deviceKeyProvider.future);
      if (mounted && by.on && by.can != null) await _byDevice();
    });
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_album.wait > Duration.zero || _says != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _code
      ..clear()
      ..dispose();
    super.dispose();
  }

  Future<void> _byDevice() async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await _album.openByDevice();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _says = ok ? null : 'That did not work. The code still does.';
    });
    if (ok) widget.onOpen?.call();
  }

  Future<void> _go() async {
    final code = _code.text, made = ref.read(privateProvider).made;
    if (code.length < PrivateAlbum.leastCode || _busy) return;
    if (!made && _first == null) {
      setState(() {
        _first = code;
        _says = null;
        _code.clear();
      });
      return;
    }
    if (!made && _first != code) {
      setState(() {
        _first = null;
        _says = 'The two were not the same. Start again.';
        _code.clear();
      });
      return;
    }
    setState(() => _busy = true);
    var ok = false;
    String? says;
    try {
      if (made) {
        final how = await _album.open(code);
        ok = how == Opened.open;
        says = switch (how) {
          Opened.open => null,
          Opened.wrong => 'This is not the code.',
          Opened.later => 'Too many tries.',
          Opened.damaged => 'The lock of this album cannot be read. Bring back a backup, and it opens again.',
        };
      } else {
        await _album.make(code);
        ok = true;
      }
    } on YfTrouble catch (e) {
      says = '${e.trouble.what} ${e.trouble.out}';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _says = says;
      _code.clear();
    });
    if (ok) widget.onOpen?.call();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final made = ref.watch(privateProvider.select((s) => s.made));
    final by = ref.watch(deviceKeyProvider).value;
    final wait = _album.wait;
    final waits = wait > Duration.zero;
    final (title, detail) = made
        ? ('Private album', 'Your code opens it.')
        : _first != null
        ? ('Once more', 'Type the same code again.')
        : (
            'Private album',
            'Photos in here are locked with a code of yours. They leave the roll, the search and your photo library. '
                'Choose a code of at least ${PrivateAlbum.leastCode} signs. A longer one is much safer.',
          );
    final body = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          if (!widget.inSheet) const Center(child: YfBadge(Ph.lockKey, size: 64)),
          YfText(
            title,
            textAlign: widget.inSheet ? TextAlign.start : TextAlign.center,
            style: YfType.heading.copyWith(color: p.ink),
          ),
          YfText(
            detail,
            textAlign: widget.inSheet ? TextAlign.start : TextAlign.center,
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          YfField(
            // Another keyboard needs another field.
            key: ValueKey((_letters, _first == null)),
            controller: _code,
            hint: made ? 'Code' : (_first == null ? 'A new code' : 'The same code'),
            obscure: true,
            autofocus: true,
            onPage: !widget.inSheet,
            keyboard: _letters ? TextInputType.visiblePassword : TextInputType.number,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => unawaited(_go()),
            trailing: YfIconButton(
              icon: _letters ? Ph.numpad : Ph.textAa,
              label: _letters ? 'Only digits' : 'Letters too',
              onTap: () => setState(() => _letters = !_letters),
            ),
          ),
          if (_says != null || waits)
            Semantics(
              liveRegion: true,
              child: YfText(
                waits ? 'Too many tries. The next one is possible in ${wait.inSeconds + 1} seconds.' : _says!,
                textAlign: widget.inSheet ? TextAlign.start : TextAlign.center,
                style: YfType.strong.copyWith(color: p.warn),
              ),
            ),
          YfPrimaryButton(
            label: made ? 'Open' : (_first == null ? 'Go on' : 'Make the album'),
            busy: _busy,
            onTap: _busy || waits || _code.text.length < PrivateAlbum.leastCode ? null : () => unawaited(_go()),
          ),
          if (made && (by?.on ?? false) && by?.can != null)
            YfQuietButton(
              label: 'Open with ${_by(by!.can!)}',
              icon: _sign(by.can!),
              onTap: _busy ? null : () => unawaited(_byDevice()),
            ),
          if (!made)
            YfText(
              'Nobody can open it without the code, also not yfcm. Write it down somewhere safe.',
              textAlign: widget.inSheet ? TextAlign.start : TextAlign.center,
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
        ],
      ),
    );
    if (widget.inSheet) return body;
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              Center(
                child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 70, 20, 30), child: body),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: YfIconButton(icon: Ph.arrowLeft, label: 'Back', onTap: () => context.pop()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The code and the face or finger, while the album is open.
class _LockSheet extends ConsumerStatefulWidget {
  const _LockSheet();

  @override
  ConsumerState<_LockSheet> createState() => _LockSheetState();
}

class _LockSheetState extends ConsumerState<_LockSheet> {
  final _one = TextEditingController(), _two = TextEditingController();
  String? _says;

  @override
  void dispose() {
    _one.dispose();
    _two.dispose();
    super.dispose();
  }

  Future<void> _change() async {
    if (_one.text != _two.text) return setState(() => _says = 'The two are not the same.');
    try {
      await ref.read(privateProvider.notifier).changeCode(_one.text);
      if (!mounted) return;
      showYfToast(context, 'The new code opens it from now on.');
      Navigator.pop(context);
    } on YfTrouble catch (e) {
      setState(() => _says = '${e.trouble.what} ${e.trouble.out}');
    }
  }

  @override
  Widget build(BuildContext context) {
    // Locked under the open sheet.
    ref.listen(privateProvider.select((s) => s.open), (_, open) {
      if (!open) Navigator.of(context).pop();
    });
    final p = context.yf;
    final by = ref.watch(deviceKeyProvider).value;
    final long = _one.text.length >= PrivateAlbum.leastCode;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        YfText('Code and lock', style: YfType.heading.copyWith(color: p.ink)),
        if (by?.can case final can?)
          YfSwitchRow(
            icon: _sign(can),
            title: 'Open with ${_by(can)}',
            detail: 'The code is always the way back.',
            value: by!.on,
            onChanged: (v) async {
              final on = await ref.read(privateProvider.notifier).setDevice(v);
              if (!mounted) return;
              setState(() => _says = v && !on ? 'This device did not keep the key.' : null);
              ref.invalidate(deviceKeyProvider);
            },
          ),
        YfText('Another code', style: YfType.title.copyWith(color: p.ink)),
        YfField(controller: _one, hint: 'A new code', obscure: true, onChanged: (_) => setState(() {})),
        YfField(controller: _two, hint: 'The same code', obscure: true, onChanged: (_) => setState(() {})),
        if (_says != null) YfText(_says!, style: YfType.strong.copyWith(color: p.warn)),
        YfPrimaryButton(label: 'Change the code', onTap: long ? () => unawaited(_change()) : null),
      ],
    );
  }
}

/// Takes photos out of the roll into the private album. Asks for the code first when it is locked, and locks it again.
Future<bool> hidePhotos(BuildContext context, WidgetRef ref, List<Shot> shots) async {
  final album = ref.read(privateProvider.notifier);
  if (!ref.read(privateProvider).open) {
    final open = await showYfSheet<bool>(
      context,
      builder: (context) => PrivateGate(inSheet: true, onOpen: () => Navigator.pop(context, true)),
    );
    if (open != true || !context.mounted) return false;
  }
  try {
    final n = await album.moveIn(shots);
    if (!context.mounted) return n > 0;
    final copies = album.copies, apple = Platform.isIOS || Platform.isMacOS;
    final more = copies.left > 0
        ? ' ${copies.left == 1 ? 'A finished copy is' : '${copies.left} finished copies are'} still in your photo library. Delete them there too.'
        : (copies.gone > 0 && apple ? ' Photos keeps finished copies in Recently Deleted. Empty that too.' : '');
    showYfToast(
      context,
      '${counted(n, 'photo')} in the private album.$more',
      // With a button it stays long enough to be read.
      action: more.isEmpty ? null : 'All right',
    );
    return n > 0;
  } on YfTrouble catch (e) {
    if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    return false;
  } finally {
    album.lock();
  }
}
