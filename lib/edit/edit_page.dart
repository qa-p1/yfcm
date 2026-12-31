import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/depth.dart' as deep;
import '../core/depth.dart';
import '../core/bridge/api/easel.dart' as rust;
import '../core/cameras.dart';
import '../core/darkroom.dart';
import '../core/easel.dart';
import '../core/edits.dart';
import '../core/errors.dart';
import '../core/files/places.dart';
import '../core/log.dart';
import '../core/look/editors.dart';
import '../core/look/extras.dart';
import '../core/look/frame_editor.dart';
import '../core/look/pieces.dart';
import '../core/look/place.dart';
import '../core/look/stamp_editor.dart';
import '../core/paper.dart';
import '../core/recipe.dart';
import '../core/widgets/copy_sheet.dart';
import '../core/widgets/glass.dart';
import 'finder.dart';
import 'sheets.dart';
import 'stage.dart';
import 'tools/camera_tool.dart';
import 'tools/colour_tools.dart';
import 'tools/crop_tool.dart';
import 'tools/curve_tool.dart';
import 'tools/knobs.dart';
import 'tools/local_tool.dart';
import 'tools/portrait_tool.dart';
import 'tools/words_tool.dart';
import 'work.dart';

/// The tools, in the order in which one works on a negative.
enum EditTool {
  camera('Camera', Ph.camera, []),
  light('Light', Ph.sun, ['light']),
  colour('Colour', Ph.dropHalf, ['colour']),
  crop('Crop', Ph.crop, ['crop']),
  curves('Curves', Ph.bezierCurve, ['curves']),
  colours('Colours', Ph.palette, ['colours']),
  tones('Tones', Ph.circlesThree, ['wheels']),
  detail('Detail', Ph.diamondsFour, ['detail']),
  local('Places', Ph.paintBrush, ['local']),
  portrait('Portrait', Ph.userFocus, [], part: 'depth'),
  lamp('Lamp', Ph.lightbulb, ['lamp']),
  heal('Heal', Ph.bandaids, ['heal']),
  lens('Lens', Ph.aperture, ['lens']),
  glass('Glass', Ph.sparkle, [], part: 'glass'),
  texture('Texture', Ph.grains, [], part: 'texture'),
  date('Date', Ph.calendarBlank, [], part: 'stamp'),
  frame('Frame', Ph.frameCorners, [], part: 'frame'),
  words('Words', Ph.textT, [], part: 'frame');

  const EditTool(this.label, this.icon, this.words_, {this.part});
  final String label;
  final IconData icon;

  /// Its words inside of `edit`, or its part of the recipe.
  final List<String> words_;
  final String? part;

  /// Whether it did something to a photo.
  bool on(Recipe r) => switch (this) {
    camera => r.camera != 'none',
    words => ((r.rest['frame'] as Part?)?['words'] as List?)?.isNotEmpty ?? false,
    frame => ((r.rest['frame'] as Part?)?['kind'] ?? 'none') != 'none',
    _ => words_.any((w) => r.edit[w] != null) || (part != null && r.rest[part] != null),
  };
}

/// The negative of a photo and everything that can be done with it.
class EditPage extends ConsumerStatefulWidget {
  const EditPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<EditPage> createState() => _EditPageState();
}

class _EditPageState extends ConsumerState<EditPage> {
  final _stage = GlobalKey<StageState>();
  final _chips = {for (final t in EditTool.values) t: GlobalKey()};
  Easel? _easel;
  EditTool _tool = EditTool.light;
  bool _comparing = false;
  AppLifecycleListener? _life;

  // What the tools remember while the page is open.
  String _colour = 'red';
  bool _picking = false;
  int? _place;
  Brush _brush = const Brush();
  bool _finding = false;
  String? _trouble;
  double _spot = 0.02;
  String _shape = 'Free';
  Part? _wish;
  bool _turning = false;
  Timer? _still;
  String? _cropNote;
  Easel? _whole;
  String _wholeOf = '';

  Work get _work => ref.read(workProvider(widget.id).notifier);

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onPause: () => unawaited(_work.finish()),
      onExitRequested: () async {
        await _work.finish();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _life?.dispose();
    _still?.cancel();
    _easel?.dispose();
    _whole?.dispose();
    super.dispose();
  }

  Easel _open(WorkState s) {
    if (_easel case final e?) return e;
    // The light is the same for every recipe, only how it was framed belongs to the shot.
    final e = _easel = Easel(developOf(s.shot, s.steps.first.recipe))..addListener(_drawn);
    unawaited(e.open().then((_) => mounted ? setState(() {}) : null, onError: (Object e) => Log.say('open', e)));
    return e;
  }

  void _drawn() {
    // The curves want to know the new picture.
    if (mounted && _tool == EditTool.curves) setState(() {});
  }

  void _touch(String what, Recipe to) => _work.touch(what, to);

  void _choose(EditTool t) {
    _work.settle();
    setState(() {
      _tool = t;
      _picking = false;
      _place = null;
      _trouble = null;
      _cropNote = null;
      _wish = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chips[t]?.currentContext case final c? when c.mounted) {
        unawaited(Scrollable.ensureVisible(c, alignment: 0.5, duration: pace(c, 220), curve: YfMotion.curve));
      }
      if (mounted && t != EditTool.words && (t.part == null || t == EditTool.portrait))
        ref.read(targetProvider.notifier).aim(null);
    });
  }

  Future<void> _leave() async {
    final work = _work;
    if (context.canPop()) context.pop();
    await work.finish();
  }

  /// A step that changes nothing but the easel, for keys.
  void _tellTool(int by) => _choose(_tools[(_tools.indexOf(_tool) + by) % _tools.length]);

  /// A lamp needs depth beside the shot, and nobody sees a tool that has none.
  List<EditTool> get _tools {
    final shot = ref.read(workProvider(widget.id))?.shot;
    final depth = shot != null && File(path.join(shot.folder, 'depth.png')).existsSync();
    return [
      for (final t in EditTool.values)
        if (t != EditTool.lamp || depth) t,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(workProvider(widget.id));
    ref.listen(targetProvider, (_, _) => setState(() {}));
    ref.listen(workProvider(widget.id).select((s) => s?.trouble), (_, t) {
      if (t != null) showYfToast(context, '${t.trouble.what} ${t.trouble.out}');
    });
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: Builder(
        builder: (context) => PopScope(
          onPopInvokedWithResult: (gone, _) {
            if (gone) unawaited(_work.finish());
          },
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () => unawaited(_leave()),
              const SingleActivator(LogicalKeyboardKey.backslash): () => setState(() => _comparing = !_comparing),
              const SingleActivator(LogicalKeyboardKey.bracketRight): () => _tellTool(1),
              const SingleActivator(LogicalKeyboardKey.bracketLeft): () => _tellTool(-1),
              // Control everywhere, and Command as well for a Mac.
              for (final mac in const [false, true]) ...{
                SingleActivator(LogicalKeyboardKey.keyZ, control: !mac, meta: mac): _work.undo,
                SingleActivator(LogicalKeyboardKey.keyZ, control: !mac, meta: mac, shift: true): _work.redo,
                SingleActivator(LogicalKeyboardKey.keyY, control: !mac, meta: mac): _work.redo,
                SingleActivator(LogicalKeyboardKey.equal, control: !mac, meta: mac): () =>
                    _stage.currentState?.zoom(1.5),
                SingleActivator(LogicalKeyboardKey.minus, control: !mac, meta: mac): () =>
                    _stage.currentState?.zoom(1 / 1.5),
                if (s != null) ...{
                  SingleActivator(LogicalKeyboardKey.keyC, control: !mac, meta: mac): () =>
                      unawaited(showCopy(context, ref, s.now)),
                  SingleActivator(LogicalKeyboardKey.keyV, control: !mac, meta: mac): _paste,
                },
              },
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                backgroundColor: Paper.black,
                resizeToAvoidBottomInset: true,
                body: SafeArea(child: s == null ? _nothing(context) : _page(context, s)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _nothing(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: GlassButton(icon: Ph.x, label: 'Close', size: 44, onTap: () => unawaited(_leave())),
    ),
  );

  Widget _page(BuildContext context, WorkState s) {
    final easel = _open(s);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > 720 && box.maxWidth > box.maxHeight;
        final stage = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: _tool == EditTool.crop ? _cropStage(s, easel) : _photo(s, easel),
        );
        final panel = AnimatedSwitcher(
          duration: pace(context, 180),
          layoutBuilder: (now, old) => Stack(alignment: Alignment.topCenter, children: [...old, ?now]),
          child: SingleChildScrollView(
            key: ValueKey(_tool),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Center(
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: _panel(context, s, easel)),
            ),
          ),
        );
        if (wide) {
          return Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    _bar(context, s),
                    Expanded(child: stage),
                  ],
                ),
              ),
              SizedBox(
                width: 340,
                child: ColoredBox(
                  color: context.yf.bg,
                  child: Column(
                    children: [
                      _strip(context, s),
                      Expanded(
                        child: Align(alignment: Alignment.topCenter, child: panel),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            _bar(context, s),
            Expanded(child: stage),
            // Always the same room, or the photo would jump with each tool.
            SizedBox(
              height: (box.maxHeight * 0.36).clamp(120, 300),
              child: Align(alignment: Alignment.topCenter, child: panel),
            ),
            _strip(context, s),
          ],
        );
      },
    );
  }

  Widget _bar(BuildContext context, WorkState s) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
    child: Row(
      children: [
        GlassButton(icon: Ph.caretLeft, label: 'Done, back to the photo', size: 44, onTap: () => unawaited(_leave())),
        const Spacer(),
        GlassButton(icon: Ph.arrowUUpLeft, label: 'Undo', size: 44, onTap: s.canUndo ? _work.undo : null),
        const SizedBox(width: 6),
        GlassButton(icon: Ph.arrowUUpRight, label: 'Redo', size: 44, onTap: s.canRedo ? _work.redo : null),
        const Spacer(),
        GlassButton(
          icon: Ph.squareHalf,
          label: _comparing ? 'Show the photo as it is now' : 'Show how it was before',
          size: 44,
          on: _comparing,
          onTap: () => setState(() => _comparing = !_comparing),
        ),
        const SizedBox(width: 6),
        GlassButton(icon: Ph.dotsThree, label: 'More', size: 44, onTap: () => unawaited(_more(context))),
        const SizedBox(width: 6),
        GlassButton(
          icon: Ph.export,
          label: 'Export',
          size: 44,
          onTap: () => unawaited(showExport(context, s.shot, s.now, _before(s), placed: _placed)),
        ),
      ],
    ),
  );

  Widget _strip(BuildContext context, WorkState s) {
    final p = context.yf;
    return SizedBox(
      height: 46 + MediaQuery.textScalerOf(context).scale(14),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            for (final t in _tools)
              Tap(
                key: _chips[t],
                label: t.label,
                value: t.on(s.now) ? 'In use' : null,
                selected: t == _tool,
                round: 14,
                tip: false,
                onTap: () => _choose(t),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 64),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(t.icon, size: 22, color: t == _tool ? p.accentText : p.inkSoft),
                          if (t != EditTool.camera && t.on(s.now))
                            Positioned(
                              right: -5,
                              top: -2,
                              child: DecoratedBox(
                                decoration: BoxDecoration(shape: BoxShape.circle, color: p.accent),
                                child: const SizedBox.square(dimension: 6),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      YfText(
                        t.label,
                        maxLines: 1,
                        style: YfType.small.copyWith(color: t == _tool ? p.accentText : p.inkSoft),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ---- the photo ----

  /// How it was when it was taken, cut and framed as it is now, so that both lie on each other.
  Recipe _before(WorkState s) {
    final first = s.steps.first.recipe;
    return first.withEdit('crop', s.now.edit['crop']).withRest('frame', s.now.rest['frame']);
  }

  bool get _placed {
    final said = _easel?.facts?.exif ?? '';
    return said.isNotEmpty && (jsonDecode(said) as Map<String, Object?>)['place'] != null;
  }

  double get _ratio => _easel?.ratio ?? 0.75;

  Widget _photo(WorkState s, Easel easel) {
    final target = ref.read(targetProvider);
    final LayerBuilder? layer = switch (_tool) {
      EditTool.colours || EditTool.colour when _picking => (_, lay) => PickLayer(lay: lay, onPick: _picked),
      EditTool.local when _place != null || placesOf(s.now).isNotEmpty => (_, lay) => LocalLayer(
        lay: lay,
        recipe: s.now,
        open: _place,
        onOpen: (i) => setState(() => _place = i),
        brush: _brush,
        touch: _touch,
        ratio: _ratio,
      ),
      EditTool.portrait => (_, lay) => PortraitLayer(
        lay: lay,
        recipe: s.now,
        hand: _hand,
        size: _paint,
        ratio: _ratio,
        onFocus: _focus,
        onLine: _painted,
      ),
      EditTool.lamp => (_, lay) => PickLayer(lay: lay, onPick: _moveLamp),
      EditTool.heal => (_, lay) => HealLayer(
        lay: lay,
        recipe: s.now,
        size: _spot,
        ratio: _ratio,
        onSpot: _heal,
        onAway: (i) =>
            _work.step('Spot taken away', s.now.withEdit('heal', [...(s.now.edit['heal']! as List)]..removeAt(i))),
      ),
      _ when _tool.part != null && target != null => (_, lay) {
        final paper = PlaceLayer.onPaper(target);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: paper ? Offset.zero & lay.size : lay.hole,
              child: PlaceLayer(
                glass: s.now.rest['glass'] as Part?,
                stamp: s.now.rest['stamp'] as Part?,
                frame: s.now.rest['frame'] as Part?,
                onChanged: (e, to) => _touch(_tool.label, s.now.withRest(e.name, to)),
              ),
            ),
          ],
        );
      },
      _ => null,
    };
    return Stage(
      key: _stage,
      easel: easel,
      recipe: s.now,
      before: _before(s),
      moving: s.moving,
      comparing: _comparing,
      layer: _comparing ? null : layer,
    );
  }

  Future<void> _picked(Offset at) async {
    final s = ref.read(workProvider(widget.id));
    final id = _easel?.facts?.id;
    if (s == null || id == null) return;
    try {
      final t = await rust.easelTouch(id: id, x: at.dx, y: at.dy);
      if (!mounted) return;
      if (_tool == EditTool.colour) {
        setState(() => _picking = false);
        _work.step(
          'Grey picked',
          s.now.withEdit('colour', {...?s.now.edit.inner('colour'), 'warmth': tidy(t.warmth), 'tint': tidy(t.tint)}),
        );
      } else if (t.colour case final c?) {
        setState(() {
          _colour = Paper.eight.keys.elementAt(c);
          _picking = false;
        });
      } else {
        showYfToast(context, 'This is grey. Tap something with a colour.');
      }
    } on Object catch (e) {
      Log.say('pick', e);
    }
  }

  Future<void> _heal(Offset at) async {
    final s = ref.read(workProvider(widget.id));
    final id = _easel?.facts?.id;
    if (s == null || id == null) return;
    final all = [for (final h in (s.now.edit['heal'] as List?) ?? const []) h as Part];
    if (all.length >= HealTool.most) return;
    final from = await rust.easelCover(
      id: id,
      x: at.dx,
      y: at.dy,
      size: _spot,
      others: [
        for (final h in all) ...[h.number('x'), h.number('y'), h.number('size')],
      ],
    );
    if (!mounted) return;
    unawaited(HapticFeedback.selectionClick());
    _work.step(
      'Spot healed',
      s.now.withEdit('heal', [
        ...all,
        {
          'x': tidy5(at.dx),
          'y': tidy5(at.dy),
          'size': tidy5(_spot),
          'from': [tidy5(from[0]), tidy5(from[1])],
        },
      ]),
    );
  }

  // ---- near and far ----

  PortraitHand _hand = PortraitHand.focus;
  double _paint = 0.05;
  bool _deepening = false;

  static const _noMarks = {
    'oval': [0.5, 0.52, 0.23, 0.32],
  };

  Part? _marksOf(Part? d) => (d?['marks'] as Map?)?.cast<String, Object?>();

  void _portrait(String what, Map<String, Object?> to) {
    final s = ref.read(workProvider(widget.id))!;
    final d = s.now.depth;
    final next = {...?d, ...to}..removeWhere((_, v) => v == null || v == 0);
    if (d?['file'] != null) return _touch(what, s.now.withDepth(next));
    unawaited(_deepen(what, next, _marksOf(d)));
  }

  void _focus(Offset at) {
    final s = ref.read(workProvider(widget.id))!;
    final d = {...?s.now.depth, 'x': tidy(at.dx), 'y': tidy(at.dy)};
    final marks = _marksOf(d);
    // Without a camera that knows, the oval goes where the finger is.
    final oval = marks?['oval'] as List?;
    if (d['file'] == null || (oval != null && !_measured(s))) {
      final o = oval ?? _noMarks['oval']!;
      final to = {
        ...?marks,
        'oval': [tidy(at.dx), tidy(at.dy), o[2], o[3]],
      };
      return unawaited(_deepen('Focus', {if (d['f'] == null) 'f': 2.0, ...d}, to));
    }
    _touch('Focus', s.now.withDepth(d));
  }

  void _painted(List<double> line) {
    final s = ref.read(workProvider(widget.id))!;
    final d = s.now.depth;
    final marks = _marksOf(d) ?? (_knows(s) ? const <String, Object?>{} : _noMarks);
    unawaited(
      _deepen(
        _hand == PortraitHand.near ? 'Near, painted' : 'Far, painted',
        {if (d == null) 'f': 2.0, ...?d},
        {
          ...marks,
          'lines': [
            ...?(marks['lines'] as List?),
            {'points': line, 'size': tidy(_paint), 'away': _hand == PortraitHand.far},
          ],
        },
      ),
    );
  }

  /// The device wrote down how far away things were, or a first picture of it was made.
  bool _knows(WorkState s) => File(path.join(s.shot.folder, depthFile)).existsSync();

  /// The first picture of it came from the device, not from marks.
  bool _measured(WorkState s) => File(path.join(s.shot.folder, depthBase)).existsSync();

  /// Makes the picture of depth out of what the camera knew and what the person marked. Each has a file of its own, so
  /// that every step can be taken back.
  Future<void> _deepen(String what, Part to, Part? marks) async {
    final easel = _easel;
    final s = ref.read(workProvider(widget.id));
    final id = easel?.facts?.id;
    if (s == null || id == null || _deepening) return;
    final places = ref.read(placesProvider);
    final first = path.join(s.shot.folder, depthFile);
    final x = (to['x'] as num?)?.toDouble() ?? 0.5, y = (to['y'] as num?)?.toDouble() ?? 0.52;
    var base = to['base'] as String?;
    if (to['file'] == null && _knows(s) && marks == null) {
      // The camera knew it.
      _touch(what, s.now.withDepth({...to, 'file': homeName(places, first), 'x': x, 'y': y}));
      return;
    }
    setState(() => _deepening = true);
    try {
      final measured = _measured(s);
      base ??= measured ? homeName(places, path.join(s.shot.folder, depthBase)) : null;
      base ??= s.now.depth?['marks'] == null && _knows(s) ? homeName(places, first) : null;
      if (base == null) {
        final person = path.join(s.shot.folder, 'person.png');
        if (await findPerson(s.shot, person) != null) base = homeName(places, person);
      }
      final said = {...(marks ?? _noMarks)};
      if (measured || (base != null && marks?['oval'] == null)) said.remove('oval');
      final name = _knows(s) ? 'depth-${DateTime.now().millisecondsSinceEpoch}.png' : depthFile;
      final file = path.join(s.shot.folder, name);
      await deep.easelDepth(
        id: id,
        base: base == null ? null : path.join(places.data.path, path.joinAll(path.posix.split(base))),
        marks: jsonEncode(said),
        x: x,
        y: y,
        to: file,
      );
      if (!mounted) return;
      _touch(
        what,
        s.now.withDepth({...to, 'file': homeName(places, file), 'base': ?base, 'x': x, 'y': y, 'marks': said}),
      );
    } on Object catch (e) {
      Log.say('depth', e);
      if (mounted) showYfToast(context, 'Near and far could not be told apart here.');
    } finally {
      if (mounted) setState(() => _deepening = false);
    }
  }

  void _moveLamp(Offset at) {
    final s = ref.read(workProvider(widget.id))!;
    _touch('Lamp moved', s.now.withEdit('lamp', {..._lampOf(s), 'x': tidy(at.dx), 'y': tidy(at.dy)}));
  }

  Part _lampOf(WorkState s) =>
      s.now.edit.inner('lamp') ??
      {
        'x': 0.35,
        'y': 0.3,
        'near': 0.5,
        'much': 0.5,
        'depth': path.posix.joinAll(
          path.split(path.relative(path.join(s.shot.folder, 'depth.png'), from: ref.read(placesProvider).data.path)),
        ),
      };

  // ---- the cut ----

  /// How the shot was cut when it was taken, or by the last crop.
  Cut _cutOf(Recipe r) {
    final c = r.edit.inner('crop');
    if (c != null) return Cut.of(c, _ratio);
    final d = _easel?.develop;
    return Cut.taken(_ratio, shape: d?.shape ?? 0, zoom: d?.zoom ?? 1);
  }

  Widget _cropStage(WorkState s, Easel easel) {
    if (easel.facts == null) return const SizedBox.expand();
    // The whole negative with its look but without paper, once for each look. The cut itself is only painted.
    final bare = s.now.withRest('frame', null).withEdit('crop', const {'wide': 1.0});
    final key = bare.write();
    if (_wholeOf != key) {
      _wholeOf = key;
      _whole ??= Easel(easel.develop)..addListener(() => mounted ? setState(() {}) : null);
      _whole!.show(bare, longest: 1600);
    }
    final cut = _cutOf(s.now);
    return CropStage(image: _whole!.image, cut: cut, free: _shape == 'Free', turning: _turning, onChanged: _cropped);
  }

  void _cropped(String what, Cut to) {
    final s = ref.read(workProvider(widget.id))!;
    var next = to;
    if (what == 'Straightened' || what == 'Perspective') {
      // Turning makes the cut smaller. Turning back gives it its old size again.
      final wish = _wish ??= _cutOf(s.now).part;
      next = Cut(
        wish,
        to.ratio,
      ).fitted({'angle': to.angle, 'down': to.part.number('down'), 'across': to.part.number('across')});
      setState(() => _turning = true);
      _still?.cancel();
      _still = Timer(const Duration(milliseconds: 500), () {
        if (mounted) setState(() => _turning = false);
      });
    } else {
      _wish = null;
    }
    _touch(what, s.now.withEdit('crop', next.tidied));
  }

  void _shaped(String name) {
    final s = ref.read(workProvider(widget.id))!;
    setState(() => _shape = name);
    final to = cropShapes[name]!;
    final cut = _cutOf(s.now);
    if (to == 0) return;
    final d = _easel!.develop;
    final taken = d.shape > 0 ? d.shape : _ratio;
    // Upright photos stay upright.
    final shape = to < 0 ? _ratio : (cut.shape < 1 || (cut.shape == 1 && taken < 1) ? 1 / to : to);
    _cropped('Crop', cut.shaped(shape));
  }

  Future<void> _level() async {
    final id = _easel?.facts?.id;
    final s = ref.read(workProvider(widget.id));
    if (id == null || s == null) return;
    final by = await rust.easelLevel(id: id);
    if (!mounted) return;
    setState(() => _cropNote = by == null ? 'No straight lines were found in it.' : null);
    if (by == null) return;
    final cut = _cutOf(s.now);
    // What is seen on the negative, for a picture that may be mirrored.
    _cropped('Straightened', cut.fitted({'angle': cut.mirror ? -by : by}));
    _work.settle();
  }

  // ---- places that are found ----

  Future<void> _addPlace(String kind) async {
    final s = ref.read(workProvider(widget.id))!;
    final all = placesOf(s.now);
    String? file;
    if (const {'sky', 'person', 'background'}.contains(kind)) {
      setState(() {
        _finding = true;
        _trouble = null;
      });
      file = await ref.read(finderProvider).find(kind, s.shot, _easel!);
      if (!mounted) return;
      setState(() {
        _finding = false;
        _trouble = file == null
            ? switch (kind) {
                'sky' => 'No sky was found in this photo.',
                _ => 'No person was found in this photo.',
              }
            : null;
      });
      if (file == null) return;
    }
    _work.step(
      '${placeKinds[kind]!.$1} added',
      s.now.withEdit('local', [
        ...all,
        {
          'kind': kind,
          'file': ?file,
          if (kind == 'circle' || kind == 'line') ...{'x': 0.5, 'y': 0.5},
          if (kind == 'circle') ...{'wide': 0.2, 'high': 0.2},
          if (kind == 'line') 'wide': 0.15,
        },
      ]),
    );
    setState(() => _place = all.length);
  }

  // ---- under the thumb ----

  Widget _panel(BuildContext context, WorkState s, Easel easel) {
    final r = s.now;
    Part? part(String name) => r.rest[name] as Part?;
    return switch (_tool) {
      EditTool.camera => CameraTool(easel: easel, recipe: r, taken: s.shot.taken, touch: _touch),
      EditTool.light => EditKnobs(word: 'light', knobs: lightKnobs, recipe: r, touch: _touch),
      EditTool.colour => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EditKnobs(word: 'colour', knobs: colourKnobs, recipe: r, touch: _touch),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: ToolButton(
              Ph.eyedropper,
              'Pick something grey',
              on: _picking,
              onTap: () => setState(() => _picking = !_picking),
            ),
          ),
          if (_picking) const Hint('Tap something in the photo that should be grey or white.'),
        ],
      ),
      EditTool.crop when easel.facts == null => const SizedBox(),
      EditTool.crop => CropTool(
        cut: _cutOf(r),
        shape: _shape,
        note: _cropNote,
        onShape: _shaped,
        onChanged: _cropped,
        onLevel: () => unawaited(_level()),
        onReset: r.edit['crop'] == null
            ? null
            : () {
                _wish = null;
                _work.step('Crop taken back', r.withEdit('crop', null));
              },
      ),
      EditTool.curves => CurveTool(recipe: r, touch: _touch, image: easel.image),
      EditTool.colours => EightTool(
        recipe: r,
        touch: _touch,
        open: _colour,
        onOpen: (c) => setState(() => _colour = c),
        picking: _picking,
        onPick: (on) => setState(() => _picking = on),
      ),
      EditTool.tones => ToneTool(recipe: r, touch: _touch),
      EditTool.detail => EditKnobs(word: 'detail', knobs: detailKnobs, recipe: r, touch: _touch),
      EditTool.local => LocalTool(
        recipe: r,
        touch: _touch,
        open: _place,
        onOpen: (i) => setState(() => _place = i),
        onAdd: (k) => unawaited(_addPlace(k)),
        kinds: ['brush', 'circle', 'line', 'sky', ...?ref.watch(foundKindsProvider).value],
        brush: _brush,
        onBrush: (b) => setState(() => _brush = b),
        busy: _finding,
        trouble: _trouble,
      ),
      EditTool.portrait => PortraitTool(
        recipe: r,
        hand: _hand,
        size: _paint,
        busy: _deepening,
        onHand: (h) => setState(() => _hand = h),
        onSize: (v) => setState(() => _paint = v),
        onPart: _portrait,
        onMarks: (what, marks) => unawaited(_deepen(what, {...?r.depth}, marks)),
        onAway: () => _work.step('No portrait', r.withDepth(null)),
      ),
      EditTool.lamp => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Hint('Tap the photo to put the lamp there.'),
          Knobs(
            knobs: const [
              Knob('much', 'Strength', min: 0),
              Knob('near', 'Farther away', min: 0),
              Knob('warmth', 'Warmth', colours: Paper.warmth),
              Knob('x', 'Across', min: 0),
              Knob('y', 'Down', min: 0),
            ],
            value: r.edit.inner('lamp') ?? {..._lampOf(s), 'much': 0},
            onChanged: (label, to) =>
                _touch('Lamp, ${label.toLowerCase()}', r.withEdit('lamp', (to['much'] ?? 0) == 0 ? null : to)),
          ),
        ],
      ),
      EditTool.heal => HealTool(recipe: r, touch: _touch, size: _spot, onSize: (v) => setState(() => _spot = v)),
      EditTool.lens => EditKnobs(word: 'lens', knobs: lensKnobs, recipe: r, touch: _touch),
      EditTool.glass => GlassEditor(value: part('glass'), onChanged: (v) => _touch('Glass', r.withRest('glass', v))),
      EditTool.texture => TextureEditor(
        value: part('texture'),
        onChanged: (v) => _touch('Texture', r.withRest('texture', v)),
      ),
      EditTool.date => StampEditor(
        value: part('stamp'),
        onChanged: (v) => _touch('Date', r.withRest('stamp', _dated(s, v))),
      ),
      EditTool.frame => FrameEditor(
        value: part('frame'),
        onChanged: (v) => _touch('Frame', r.withRest('frame', _framed(s, v))),
        ratio: _pictureRatio(r),
        picture: (_) => easel.image == null
            ? const ColoredBox(color: Paper.black)
            : RawImage(image: easel.image, fit: BoxFit.cover),
      ),
      EditTool.words => WordsTool(frame: part('frame'), onChanged: (what, to) => _touch(what, r.withRest('frame', to))),
    };
  }

  double _pictureRatio(Recipe r) {
    final shape = _easel?.shape(r);
    return shape == null ? 0.75 : shape.wide / shape.high;
  }

  String _cameraName(Recipe r) =>
      (ref.read(camerasProvider).value ?? const <Camera>[]).where((c) => c.id == r.camera).firstOrNull?.name ?? '';
  Part? _dated(WorkState s, Part? v) => v == null
      ? null
      : {...Extras.dated(v, taken: s.shot.taken, camera: _cameraName(s.now)), if (v['off'] == true) 'off': true};
  Part? _framed(WorkState s, Part? v) =>
      v == null ? null : Extras.framed(v, taken: s.shot.taken, camera: _cameraName(s.now));

  // ---- more ----

  void _paste() {
    final s = ref.read(workProvider(widget.id));
    final c = ref.read(editCopyProvider);
    if (s == null || c == null) return;
    _work.step('Pasted', s.now.pasted(c.recipe, c.parts));
  }

  Future<void> _more(BuildContext context) async {
    final s = ref.read(workProvider(widget.id));
    if (s == null) return;
    final what = await showYfSheet<String>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (icon, title, detail, word) in [
            (Ph.clockCounterClockwise, 'History', 'Go back to any step', 'history'),
            (Ph.copy, 'Copy settings', 'To put them onto other photos', 'copy'),
            if (ref.read(editCopyProvider) != null) (Ph.clipboardText, 'Paste settings', 'Onto this photo', 'paste'),
            (Ph.cameraPlus, 'Keep as a camera', 'And shoot with it live', 'keep'),
            if (s.now.write() != s.steps.first.recipe.write())
              (Ph.arrowCounterClockwise, 'Start over', 'As it was taken. You can undo this', 'over'),
          ])
            YfRow(icon: icon, title: title, detail: detail, onTap: () => Navigator.pop(context, word)),
        ],
      ),
    );
    if (!context.mounted || what == null) return;
    _work.settle();
    switch (what) {
      case 'history':
        await showHistory(context, widget.id);
      case 'copy':
        final done = await showCopy(context, ref, s.now);
        if (done && context.mounted) showYfToast(context, 'Copied. Choose photos in the roll and paste.');
      case 'paste':
        _paste();
      case 'keep':
        try {
          final name = await showKeep(context, ref, s.now);
          if (name != null && context.mounted) showYfToast(context, '$name is among your cameras.');
        } on YfTrouble catch (e) {
          if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
        }
      case 'over':
        _work.step('Started over', s.steps.first.recipe);
    }
  }
}

double tidy5(double v) => (v * 100000).round() / 100000;
