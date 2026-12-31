import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/capture/capture.dart';
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/files/share.dart';
import '../core/live.dart';
import '../core/look/pieces.dart';
import '../core/looks.dart';
import '../core/moving.dart';
import '../core/paper.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/shots.dart';
import '../core/slots.dart' show bodyPictureProvider;
import '../core/widgets/glass.dart';
import 'arrange.dart';
import 'booth_run.dart';
import 'editor_tools.dart' show patterns;
import 'keypad.dart';
import 'page_canvas.dart';
import 'pieces.dart';
import 'stand.dart';
import 'tools.dart' show printWay;

/// The booth: four photos with a countdown on one strip. For a party the device stands there alone, and only the number of
/// four digits leads out.
class BoothPage extends ConsumerStatefulWidget {
  const BoothPage({super.key});

  @override
  ConsumerState<BoothPage> createState() => _BoothPageState();
}

class _BoothPageState extends ConsumerState<BoothPage> {
  late final StreamSubscription<Press> _buttons;
  late final FinderWish _finder;
  late final Shooter _shooter;
  late final Booth _booth;
  late final Stand _stand;
  bool _turned = false;
  Timer? _next;
  int _wait = 0;

  /// How long a strip is shown at a party before the next guests.
  static const _shown = 9;

  Party? get _party => Party.of(ref.read(settingsProvider));

  @override
  void initState() {
    super.initState();
    _booth = ref.read(boothProvider.notifier);
    _finder = ref.read(finderProvider.notifier);
    _shooter = ref.read(shooterProvider.notifier);
    _stand = ref.read(standProvider);
    _buttons = ref.read(captureProvider).buttons.listen((b) {
      if (mounted && b == Press.down && ModalRoute.of(context)!.isCurrent) _press();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _shape();
      unawaited(_stand.awake(on: true));
      if (_party != null) unawaited(_stand.pinned(on: true));
      // People stand in front of the screen.
      final s = ref.read(shooterProvider);
      if (s.side == Side.back && s.lenses.any((l) => l.side == Side.front)) {
        _turned = true;
        unawaited(_shooter.turnAround());
      }
    });
  }

  @override
  void dispose() {
    _next?.cancel();
    unawaited(_buttons.cancel());
    unawaited(_stand.awake(on: false));
    final (booth, finder, shooter, back) = (_booth, _finder, _shooter, _turned);
    // Not while the page is taken apart.
    Future.microtask(() {
      booth.stop();
      finder.ask();
      if (back) unawaited(shooter.turnAround());
    });
    super.dispose();
  }

  void _shape() => _finder.ask(shape: StripSize.of(ref.read(settingsProvider).pick(boothSize)).shape, plain: true);

  void _press() {
    final now = ref.read(boothProvider);
    if (now.busy) return;
    _next?.cancel();
    unawaited(_booth.start());
  }

  void _after(BoothState? before, BoothState now) {
    if (now.phase != BoothPhase.done || before?.phase == BoothPhase.done || _party == null) return;
    // The next ones, please.
    setState(() => _wait = _shown);
    _next?.cancel();
    _next = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _wait--);
      if (_wait > 0) return;
      t.cancel();
      _booth.stop();
    });
  }

  // ---- the party

  Future<void> _begin(BuildContext context) async {
    final yes = await showYfSheet<bool>(context, builder: (_) => const _PartySheet());
    if (yes != true || !mounted) return;
    unawaited(_stand.pinned(on: true));
    setState(() {});
  }

  Future<void> _end(BuildContext context) async {
    final party = _party;
    if (party != null) {
      String two(int n) => '$n'.padLeft(2, '0');
      final open = await showYfSheet<bool>(
        context,
        builder: (sheet) => Keypad(
          title: 'End the party?',
          says: 'Forgotten? The lock ends by itself at ${two(party.until.hour)}:${two(party.until.minute)}.',
          onDone: (d) {
            final right = party.opens(d);
            if (right) Navigator.pop(sheet, true);
            return right;
          },
        ),
      );
      if (open != true || !mounted) return;
    }
    ref.remember(partyLock, const {});
    unawaited(ref.read(settingsProvider.notifier).save());
    unawaited(_stand.pinned(on: false));
    _next?.cancel();
    _booth.stop();
    setState(() {});
  }

  Future<void> _share(Shot shot) async {
    try {
      final all = ref.read(shotsProvider), now = all.where((s) => s.id == shot.id).firstOrNull ?? shot;
      await shareFiles([(await ref.read(darkroomProvider.notifier).finished(now)).path]);
    } on Object catch (e) {
      final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.shareFailed, e).trouble;
      if (mounted) showYfToast(context, '${t.what} ${t.out}');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(boothProvider, _after);
    ref.listen(settingsProvider.select((s) => s.pick(boothSize)), (_, _) => _shape());
    ref.listen(shooterProvider.select((s) => s.trouble), (_, t) {
      if (t == null) return;
      showYfToast(context, '${t.what} ${t.out}');
      _shooter.understood();
    });
    final party = Party.of(ref.watch(settingsProvider)) != null;
    final run = ref.watch(boothProvider);
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: PopScope(
        canPop: !party,
        child: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.space): _press,
              if (!party)
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    run.busy || run.phase == BoothPhase.done ? _booth.stop() : context.pop(),
            },
            child: Focus(
              autofocus: true,
              child: Builder(
                builder: (context) => Scaffold(
                  backgroundColor: Paper.black,
                  body: BackdropGroup(
                    child: SafeArea(
                      minimum: const EdgeInsets.only(bottom: 10),
                      child: LayoutBuilder(
                        builder: (context, box) => Stack(
                          fit: StackFit.expand,
                          children: [
                            party ? _partyView(context, run, box.biggest) : _boothView(context, run, box.biggest),
                            AnimatedSwitcher(
                              duration: pace(context, 260),
                              child: run.phase == BoothPhase.done
                                  ? _Result(
                                      key: ValueKey(run.shot?.id),
                                      run: run,
                                      foot: party ? _partyFoot(context) : _resultFoot(context, run),
                                      onTap: party ? _press : null,
                                    )
                                  : const SizedBox.shrink(),
                            ),
                            if (party) _lock(context),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _lock(BuildContext context) => Positioned(
    left: 8,
    bottom: 0,
    child: Opacity(
      opacity: 0.55,
      child: GlassButton(icon: Ph.lockKey, label: 'End the party', size: 44, onTap: () => unawaited(_end(context))),
    ),
  );

  Widget _boothView(BuildContext context, BoothState run, Size page) {
    final wide = page.width > page.height;
    final top = Row(
      children: [
        GlassButton(
          icon: Ph.x,
          label: run.busy ? 'Stop' : 'Close the booth',
          size: 44,
          onTap: run.busy ? _booth.stop : context.pop,
        ),
        const Spacer(),
        if (!run.busy)
          Tap(
            label: 'Party: the booth stands alone',
            round: 22,
            onTap: () => unawaited(_begin(context)),
            child: Glass(
              radius: 22,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                height: 44,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Icon(Ph.confetti, size: 20, color: context.yf.ink),
                    YfText('Party', style: YfType.strong.copyWith(color: context.yf.ink)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    final settings = IgnorePointer(
      ignoring: run.busy,
      child: AnimatedOpacity(opacity: run.busy ? 0.25 : 1, duration: pace(context, 200), child: const BoothChoices()),
    );
    final buttons = _shutterRow(context, run);
    if (wide) {
      return Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: BoothFinder(run: run),
            ),
          ),
          SizedBox(
            width: 380,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 16, 0),
              child: Column(
                children: [
                  top,
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: _Growing(run: run),
                    ),
                  ),
                  settings,
                  const SizedBox(height: 10),
                  buttons,
                ],
              ),
            ),
          ),
        ],
      );
    }
    final small = page.height < 640;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          const SizedBox(height: 6),
          top,
          const SizedBox(height: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                // The finder is as large as its shape allows, and the strip gets the rest.
                final ratio = ref.watch(shooterProvider.select((s) => s.ratio));
                final high = min(box.maxWidth / ratio, box.maxHeight * 0.66);
                return Column(
                  children: [
                    SizedBox(
                      height: high,
                      child: BoothFinder(run: run),
                    ),
                    SizedBox(height: small ? 6 : 14),
                    Expanded(child: _Growing(run: run)),
                  ],
                );
              },
            ),
          ),
          SizedBox(height: small ? 2 : 8),
          settings,
          SizedBox(height: small ? 4 : 10),
          buttons,
        ],
      ),
    );
  }

  Widget _shutterRow(BuildContext context, BoothState run) {
    final camera = ref.watch(chosenProvider);
    final can = ref.watch(shooterProvider.select((s) => s.canTurn));
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        if (camera == null)
          const SizedBox(width: 48)
        else
          Tap(
            label: 'Cameras, ${camera.name} is in use',
            onTap: run.busy ? null : () => unawaited(context.push('/shelf')),
            child: Glass(
              radius: 24,
              child: SizedBox.square(dimension: 48, child: Center(child: ref.watch(bodyPictureProvider)(camera, 34))),
            ),
          ),
        BoothShutter(run: run, onTap: run.busy ? _booth.stop : _press),
        if (can)
          GlassButton(
            icon: Ph.cameraRotate,
            label: 'Turn the camera around',
            onTap: run.busy
                ? null
                : () {
                    _turned = !_turned;
                    unawaited(_shooter.turnAround());
                  },
          )
        else
          const SizedBox(width: 48),
      ],
    );
  }

  Widget _resultFoot(BuildContext context, BoothState run) {
    final shot = run.shot!;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 14,
      children: [
        GlassButton(icon: Ph.export, label: 'Share', onTap: () => unawaited(_share(shot))),
        GlassButton(icon: Ph.printer, label: 'Print', onTap: () => unawaited(context.push(printWay([shot])))),
        GlassButton(
          icon: Ph.pencilSimple,
          label: 'Change the strip',
          onTap: () {
            _booth.stop();
            unawaited(context.push('/page?open=${shot.id}'));
          },
        ),
        GlassButton(icon: Ph.arrowCounterClockwise, label: 'Another one', on: true, onTap: _booth.stop),
      ],
    );
  }

  Widget _partyFoot(BuildContext context) =>
      YfText('The next strip in $_wait. Or tap.', style: YfType.title.copyWith(color: context.yf.ink));

  Widget _partyView(BuildContext context, BoothState run, Size page) {
    final wide = page.width > page.height;
    final finder = BoothFinder(run: run);
    final growing = _Growing(run: run);
    final words = AnimatedSwitcher(
      duration: pace(context, 220),
      child: run.busy
          ? const SizedBox(height: 96)
          : SizedBox(
              height: 96,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FittedBox(
                    child: YfText('Tap to begin', style: YfType.headline.copyWith(color: context.yf.ink)),
                  ),
                  YfText('Four photos, one strip', style: YfType.body.copyWith(color: context.yf.inkSoft)),
                ],
              ),
            ),
    );
    return Semantics(
      button: true,
      label: YfWords.of(run.busy ? 'Photos are being taken' : 'Tap to begin. Four photos, one strip.'),
      onTap: _press,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _press,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: wide
              ? Row(
                  spacing: 20,
                  children: [
                    Expanded(flex: 3, child: finder),
                    Expanded(
                      child: Column(
                        children: [
                          Expanded(child: growing),
                          words,
                        ],
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    Expanded(child: finder),
                    words,
                    SizedBox(height: page.height * 0.22, child: growing),
                    const SizedBox(height: 8),
                  ],
                ),
        ),
      ),
    );
  }
}

/// The live picture in the shape of one photo of the strip, with the countdown on it.
class BoothFinder extends ConsumerWidget {
  const BoothFinder({super.key, required this.run});
  final BoothState run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(shooterProvider.select((s) => s.live));
    final ratio = ref.watch(shooterProvider.select((s) => s.ratio));
    final status = ref.watch(shooterProvider.select((s) => s.capture.status));
    final calm = context.yfCalm;
    return Center(
      child: AspectRatio(
        aspectRatio: ratio,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: context.yf.surface),
              if (live != null) LiveView(live),
              if (status != CaptureStatus.running && status != CaptureStatus.opening && status != CaptureStatus.closed)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: YfText(
                      'There is no picture. Go back to the camera to see why.',
                      textAlign: TextAlign.center,
                      style: YfType.body.copyWith(color: context.yf.ink),
                    ),
                  ),
                ),
              if (run.phase == BoothPhase.counting)
                Semantics(
                  liveRegion: true,
                  label: YfWords.of('${run.left}'),
                  excludeSemantics: true,
                  child: AnimatedSwitcher(
                    duration: Duration(milliseconds: calm ? 120 : 260),
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: calm
                          ? child
                          : ScaleTransition(
                              scale: Tween(
                                begin: 1.5,
                                end: 1.0,
                              ).animate(CurvedAnimation(parent: a, curve: YfMotion.curve)),
                              child: child,
                            ),
                    ),
                    child: FractionallySizedBox(
                      key: ValueKey('${run.taken} ${run.left}'),
                      heightFactor: 0.5,
                      child: FittedBox(
                        child: YfText(
                          '${run.left}',
                          style: YfType.big.copyWith(
                            color: Paper.white,
                            shadows: [Shadow(color: Paper.black.withValues(alpha: 0.55), blurRadius: 18)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (run.busy)
                Positioned(
                  top: 10,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Glass(
                      radius: 14,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: YfText(
                        '${min(run.taken + 1, Booth.photos)} of ${Booth.photos}',
                        style: YfType.strong.copyWith(color: context.yf.ink),
                      ),
                    ),
                  ),
                ),
              // The screen lights the faces for a moment.
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: run.phase == BoothPhase.shooting ? 0.9 : 0,
                  duration: Duration(milliseconds: run.phase == BoothPhase.shooting ? 60 : 420),
                  child: const ColoredBox(color: Paper.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The strip while it grows.
class _Growing extends ConsumerStatefulWidget {
  const _Growing({required this.run});
  final BoothState run;

  @override
  ConsumerState<_Growing> createState() => _GrowingState();
}

class _GrowingState extends ConsumerState<_Growing> {
  PagePhotos _photos = PagePhotos();

  @override
  void didUpdateWidget(_Growing old) {
    super.didUpdateWidget(old);
    if (old.run.folder != widget.run.folder) {
      final gone = _photos;
      _photos = PagePhotos(folder: widget.run.folder);
      WidgetsBinding.instance.addPostFrameCallback((_) => gone.dispose());
    }
  }

  @override
  void dispose() {
    _photos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.run.doc ?? emptyStrip(ref.watch(settingsProvider), DateTime.now());
    return ExcludeSemantics(
      child: Center(
        child: AspectRatio(
          aspectRatio: d.ratio,
          child: PageCanvas(doc: d, photos: _photos, shots: const [], plus: false),
        ),
      ),
    );
  }
}

/// The large round button. While the booth is at work it stops it.
class BoothShutter extends StatelessWidget {
  const BoothShutter({super.key, required this.run, required this.onTap});
  final BoothState run;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const size = 76.0;
    return Tap(
      label: run.busy ? 'Stop' : 'Begin, four photos',
      tip: false,
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Paper.white, width: 4),
        ),
        child: Center(
          child: AnimatedContainer(
            duration: pace(context, 220),
            curve: YfMotion.curve,
            width: run.busy ? 28 : 60,
            height: run.busy ? 28 : 60,
            decoration: BoxDecoration(color: Paper.white, borderRadius: BorderRadius.circular(run.busy ? 7 : 30)),
          ),
        ),
      ),
    );
  }
}

/// Paper, colours, time and movement of the next strip.
class BoothChoices extends ConsumerWidget {
  const BoothChoices({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 12,
          children: [
            Chips<StripSize>(
              label: 'Paper',
              values: {for (final s in StripSize.values) s: s.word},
              selected: StripSize.of(ref.setting(boothSize)),
              onTap: (s) => ref.remember(boothSize, s.name),
            ),
            SwitchChip('Moves', on: ref.setting(boothMoves), onTap: (o) => ref.remember(boothMoves, o)),
            Chips<int>(
              label: 'Seconds',
              values: const {3: '3 s', 5: '5 s', 10: '10 s'},
              selected: ref.setting(boothSeconds).toInt(),
              onTap: (s) => ref.remember(boothSeconds, s),
            ),
          ],
        ),
      ),
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final e in Paper.papers.entries) _PaperDot(name: e.value, hex: e.key, now: ref.setting(boothPaper)),
            if (!Paper.papers.containsKey(ref.setting(boothPaper)))
              _PaperDot(name: 'Your own', hex: ref.setting(boothPaper), now: ref.setting(boothPaper)),
            Tap(
              label: 'Your own paper and words',
              onTap: () => unawaited(showYfSheet<void>(context, builder: (_) => const _PaperSheet())),
              child: Icon(Ph.slidersHorizontal, size: 22, color: context.yf.ink),
            ),
          ],
        ),
      ),
    ],
  );
}

class _PaperDot extends ConsumerWidget {
  const _PaperDot({required this.name, required this.hex, required this.now});
  final String name;
  final String hex;
  final String now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = hex == now;
    return Tap(
      label: 'Colour of the paper, $name',
      selected: on,
      tip: false,
      onTap: () => ref.remember(boothPaper, hex),
      child: AnimatedContainer(
        duration: pace(context, 160),
        width: 40,
        height: 40,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: context.yf.accent.withValues(alpha: on ? 1 : 0), width: 2),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Paper.read(hex),
            border: Border.all(color: context.yf.ink.withValues(alpha: 0.3), width: 0.5),
          ),
        ),
      ),
    );
  }
}

/// Any colour, a pattern and own words for the strips.
class _PaperSheet extends ConsumerStatefulWidget {
  const _PaperSheet();

  @override
  ConsumerState<_PaperSheet> createState() => _PaperSheetState();
}

class _PaperSheetState extends ConsumerState<_PaperSheet> {
  late final TextEditingController _words;

  @override
  void initState() {
    super.initState();
    _words = TextEditingController(text: ref.read(settingsProvider).pick(boothWords));
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      YfText('Paper of the strips', style: YfType.heading.copyWith(color: context.yf.ink)),
      ColourRow(label: 'Colour', value: ref.setting(boothPaper), onChanged: (v) => ref.remember(boothPaper, v!)),
      Named(
        label: 'Pattern',
        child: Chips<String>(
          label: 'Pattern',
          values: patterns,
          selected: ref.setting(boothPattern),
          onTap: (v) => ref.remember(boothPattern, v),
        ),
      ),
      Named(
        label: 'Words at the foot',
        child: YfField(
          controller: _words,
          hint: 'The date, when nothing stands here',
          onChanged: (t) => ref.remember(boothWords, t),
        ),
      ),
      const SizedBox(height: 4),
      YfPrimaryButton(label: 'Done', onTap: () => Navigator.pop(context)),
    ],
  );
}

/// What a party is, and its number of four digits.
class _PartySheet extends ConsumerStatefulWidget {
  const _PartySheet();

  @override
  ConsumerState<_PartySheet> createState() => _PartySheetState();
}

class _PartySheetState extends ConsumerState<_PartySheet> {
  /// 0 says what it is, 1 asks for the number, 2 asks for it once more.
  int _step = 0;
  String _first = '';

  @override
  Widget build(BuildContext context) {
    final c = context.yf;
    if (_step == 0) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          YfText('A booth for a party', style: YfType.heading.copyWith(color: c.ink)),
          YfText(
            'Put the device somewhere at the height of faces. Guests tap, get their strip, and it begins again. '
            'Nobody gets to your photos or settings without your number.',
            style: YfType.body.copyWith(color: c.inkSoft),
          ),
          if (Theme.of(context).platform == TargetPlatform.iOS)
            YfText(
              'So that nobody leaves yfcm either, turn on Guided Access of your iPhone: three presses of the side button.',
              style: YfType.body.copyWith(color: c.inkSoft),
            ),
          YfPrimaryButton(label: 'Choose a number', onTap: () => setState(() => _step = 1)),
          YfQuietButton(label: 'Not now', onTap: () => Navigator.pop(context)),
        ],
      );
    }
    return Keypad(
      key: ValueKey(_step),
      title: _step == 1 ? 'Four digits to end the party' : 'The same again',
      onDone: (d) {
        if (_step == 1) {
          setState(() {
            _first = d;
            _step = 2;
          });
          return true;
        }
        if (d != _first) {
          setState(() => _step = 1);
          return false;
        }
        ref.remember(partyLock, Party.begin(d));
        // On the disk at once: closing the app does not open it.
        unawaited(ref.read(settingsProvider.notifier).save());
        Navigator.pop(context, true);
        return true;
      },
    );
  }
}

/// The finished strip comes out of the slot at the top.
class _Result extends ConsumerStatefulWidget {
  const _Result({super.key, required this.run, required this.foot, this.onTap});
  final BoothState run;
  final Widget foot;
  final VoidCallback? onTap;

  @override
  ConsumerState<_Result> createState() => _ResultState();
}

class _ResultState extends ConsumerState<_Result> with SingleTickerProviderStateMixin {
  late final _photos = PagePhotos(folder: widget.run.folder);
  late final _out = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.yfCalm) {
        _out.value = 1;
      } else {
        unawaited(_out.forward());
      }
    });
  }

  @override
  void dispose() {
    _out.dispose();
    _photos.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.run.doc!;
    final id = widget.run.shot?.id;
    final shot = ref.watch(shotsProvider.select((all) => all.where((s) => s.id == id).firstOrNull));
    // As soon as the pictures that move are made, they move.
    final moving = shot != null && shot.moves && shot.seen > 0 && !context.yfCalm ? shot.movingPath : null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: ColoredBox(
        color: Paper.black,
        child: Column(
          children: [
            Expanded(
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: _out,
                  builder: (context, child) => FractionalTranslation(
                    translation: Offset(0, -1 + Curves.easeOutCubic.transform(_out.value)),
                    child: child,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: d.ratio,
                        child: Semantics(
                          image: true,
                          label: YfWords.of('Your strip'),
                          child: moving != null
                              ? Image.file(File(moving), fit: BoxFit.contain, gaplessPlayback: true)
                              : PageCanvas(doc: d, photos: _photos, shots: const [], plus: false),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(height: 72, child: Center(child: widget.foot)),
          ],
        ),
      ),
    );
  }
}
