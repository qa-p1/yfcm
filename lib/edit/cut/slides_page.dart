import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../../core/bridge/api/cutting.dart' as rust;
import '../../core/closet.dart' show cameraByIdProvider;
import '../../core/errors.dart';
import '../../core/files/places.dart';
import '../../core/files/whole.dart';
import '../../core/film/cut.dart' show Tune;
import '../../core/film/job_view.dart';
import '../../core/film/jobs.dart';
import '../../core/film/pick.dart';
import '../../core/film/room.dart';
import '../../core/film/writer.dart';
import '../../core/log.dart';
import '../../core/look/paper_view.dart' show imageOf;
import '../../core/look/pieces.dart';
import '../../core/moving.dart';
import '../../core/paper.dart';
import '../../core/recipe.dart';
import '../../core/rust.dart';
import '../../core/shots.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/rail.dart';
import '../../core/widgets/shot_picker.dart';
import '../tools/knobs.dart' show ToolButton, tidy;
import 'line.dart' show clock;

/// The longest side of the film. A test makes a small one.
final slidesLongestProvider = Provider<int>((_) => 1920);

/// Photos as an evening with a slide projector: each falls into its place with a click, stands for a while and is lifted
/// out. What comes out is a film with its sound.
class SlidesPage extends ConsumerStatefulWidget {
  const SlidesPage({super.key, required this.ids});
  final List<String> ids;

  @override
  ConsumerState<SlidesPage> createState() => _SlidesPageState();
}

class _SlidesPageState extends ConsumerState<SlidesPage> with SingleTickerProviderStateMixin {
  static const most = 80;

  late final List<Shot> _shots = [
    for (final id in widget.ids) ?ref.read(shotsProvider).where((s) => s.id == id && !s.isFilm).firstOrNull,
  ];
  final _recipes = <String, Recipe>{};
  double _each = 4;
  double _ratio = 1.5;
  bool _colours = true;
  double _projector = 0.7;
  Tune? _music;
  bool _busy = false;

  ui.Image? _image;
  late final Ticker _clock = createTicker(_tick);
  late double _at = _rest;
  double _from = 0;
  bool _drawing = false;
  bool _stale = false;
  bool _failed = false;

  Directory get _folder => Directory(p.join(ref.read(placesProvider).cache.path, 'slides'));

  /// Behind the change of a slide, when its focus is found.
  double get _rest => _each * 0.45;
  double get _long => _shots.length * _each;

  @override
  void initState() {
    super.initState();
    unawaited(_ready());
  }

  @override
  void dispose() {
    _clock.dispose();
    _image?.dispose();
    unawaited(rust.filmRest().then((_) {}, onError: (Object e) => Log.say('rest', e)));
    super.dispose();
  }

  /// Reads how each photo is developed, and shows the first one.
  Future<void> _ready() async {
    await Rust.ready();
    await _folder.create(recursive: true);
    for (final s in _shots) {
      if (_recipes.containsKey(s.id)) continue;
      await readyPage(s);
      _recipes[s.id] = await s.recipe();
    }
    if (mounted) _draw();
  }

  String _doc() {
    // The camera that films shows of slides knows the colours of the lamp.
    final lamp = ref.read(cameraByIdProvider)['slides'];
    final look = lamp == null || !_colours ? null : Recipe.of(lamp);
    return jsonEncode({
      'each': _each,
      'ratio': _ratio,
      'projector': _projector,
      if (look != null) 'look': jsonDecode(look.withoutPaper.write()),
      if (_music != null) 'music': [_music!.all],
      'slides': [
        for (final s in _shots)
          if (_recipes[s.id] case final r?)
            {
              'from': s.originalPath,
              'recipe': r.write(),
              'shape': r.rest['shape'] ?? 0,
              'mirror': r.rest['mirror'] == true,
              'zoom': r.rest['cut'] ?? 1,
            },
      ],
    });
  }

  void _tick(Duration t) {
    final at = _from + t.inMicroseconds / 1e6;
    if (at >= _long) {
      _stop();
      setState(() => _at = _rest);
    } else {
      setState(() => _at = at);
    }
    _draw();
  }

  void _play() {
    if (_clock.isActive) return _stop();
    _from = _at <= _rest || _at >= _long - 0.1 ? 0 : _at;
    unawaited(_clock.start());
    setState(() {});
  }

  void _stop() {
    _clock.stop();
    setState(() {});
  }

  /// What is asked for while it draws waits, and only the last of it is drawn.
  Future<void> _draw() async {
    if (_drawing) {
      _stale = true;
      return;
    }
    if (_shots.isEmpty || _recipes.length < _shots.length) return;
    _drawing = true;
    do {
      _stale = false;
      try {
        final image = await imageOf(
          await rust.slidesLook(folder: _folder.path, doc: _doc(), t: _at, longest: _clock.isActive ? 640 : 1080),
        );
        if (!mounted) return image.dispose();
        final old = _image;
        setState(() {
          _image = image;
          _failed = false;
        });
        if (old != null) unawaited(Future<void>.delayed(const Duration(milliseconds: 100), old.dispose));
      } on Object catch (e) {
        Log.say('slides', e);
        if (mounted) setState(() => _failed = true);
      }
    } while (_stale && mounted && _shots.isNotEmpty);
    _drawing = false;
  }

  void _put(VoidCallback how) {
    setState(how);
    unawaited(_draw());
  }

  /// Shows a slide while it stands.
  void _show(int i) {
    if (_clock.isActive) _stop();
    _put(() => _at = i * _each + _rest);
  }

  Future<void> _add() async {
    final got = await pickShots(context, title: 'Photos for the show', most: most - _shots.length);
    if (got.isEmpty || !mounted) return;
    setState(
      () => _shots.addAll([
        for (final s in got)
          if (!_shots.contains(s)) s,
      ]),
    );
    await _ready();
  }

  Future<void> _addMusic() async {
    try {
      final f = await ref.read(pickMusicProvider)();
      if (f == null || !mounted) return;
      if (await rust.soundSeconds(path: f.path) == null) throw YfTrouble(Trouble.musicStrange, f.path);
      final name = 'music-${DateTime.now().millisecondsSinceEpoch}${p.extension(f.path).toLowerCase()}';
      await copyWhole(f, File(p.join(_folder.path, name)));
      if (mounted) {
        setState(
          () => _music = Tune({
            'id': 1,
            'file': name,
            'name': p.basenameWithoutExtension(f.path),
            'volume': 0.7,
            'fade_out': 2.0,
            'again': true,
          }),
        );
      }
    } on Object catch (e) {
      final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.openFailed, e).trouble;
      if (mounted) showYfToast(context, '${t.what} ${t.out}');
    }
  }

  Future<void> _make() async {
    if (_clock.isActive) _stop();
    setState(() => _busy = true);
    try {
      final now = DateTime.now();
      final room = ref.read(filmRoomProvider);
      final to = File(
        p.join(
          ref.read(placesProvider).cache.path,
          'films',
          '${now.millisecondsSinceEpoch}',
          'yfcm-slide-show.${await FilmWriter.ending()}',
        ),
      );
      final job = await ref
          .read(filmJobsProvider.notifier)
          .start(
            'Slide show',
            to,
            (path) => rust.slidesExport(
              folder: _folder.path,
              doc: _doc(),
              to: path,
              pack: cutPack(longest: ref.read(slidesLongestProvider), pace: 30, taken: now, camera: 'slides'),
            ),
            finish: (film) async {
              // It stands in the roll, where it can be cut like any other film.
              await room.bring(film, saved: true);
              return (film, null);
            },
          );
      if (!mounted) return;
      await showYfSheet<void>(
        context,
        builder: (_) => JobView(job.id, says: 'It stands in your roll too, where it can be cut.'),
      );
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.yf;
    ref.listen(cameraByIdProvider, (_, _) => unawaited(_draw()));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): context.pop,
        const SingleActivator(LogicalKeyboardKey.space): _play,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: c.bg,
          body: SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth > 720 && box.maxWidth > box.maxHeight;
                final stage = _stage(context);
                final tools = _tools(context);
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                      child: Row(
                        spacing: 12,
                        children: [
                          GlassButton(icon: Ph.x, label: 'Close', size: 44, onTap: context.pop),
                          Expanded(
                            child: YfText(
                              'Slide show',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: YfType.heading.copyWith(color: c.ink),
                            ),
                          ),
                          YfText(clock(_long), style: YfType.numberSmall.copyWith(color: c.inkSoft)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: wide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: stage),
                                SizedBox(width: 380, child: tools),
                              ],
                            )
                          : Column(
                              children: [
                                Expanded(flex: 9, child: stage),
                                Expanded(flex: 12, child: tools),
                              ],
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _stage(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
    child: Center(
      child: AspectRatio(
        aspectRatio: _ratio,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Paper.black),
              if (_shots.isEmpty)
                Center(
                  child: YfText(
                    'Choose some photos.',
                    style: YfType.body.copyWith(color: Paper.white.withValues(alpha: 0.7)),
                  ),
                )
              else if (_failed)
                Center(
                  child: YfText(
                    'This photo could not be opened.',
                    style: YfType.body.copyWith(color: Paper.white.withValues(alpha: 0.7)),
                  ),
                )
              else
                Semantics(
                  image: true,
                  label: YfWords.of('Slide ${(_at / _each).floor() + 1} of ${_shots.length}'),
                  child: RawImage(image: _image, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                ),
              if (_shots.isNotEmpty)
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Theme(
                    data: yfTheme(YfBrand.yfcm.dark),
                    child: GlassButton(
                      icon: _clock.isActive ? PhFill.pause : PhFill.play,
                      label: _clock.isActive ? 'Stand still' : 'Play',
                      size: 44,
                      onTap: _play,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _tools(BuildContext context) {
    final c = context.yf;
    return Column(
      children: [
        _tray(context),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Rail(
                  label: 'Time for each',
                  value: _each,
                  usual: 4,
                  min: 1.5,
                  max: 12,
                  says: (v) => '${v.toStringAsFixed(1)} s',
                  onChanged: (v) => _put(() {
                    final i = (_at / _each).floor();
                    _each = (v * 2).round() / 2;
                    _at = i * _each + _rest;
                  }),
                ),
                Rail(
                  label: 'Sound of the projector',
                  value: _projector,
                  usual: 0.7,
                  onChanged: (v) => setState(() => _projector = tidy(v)),
                ),
                Named(
                  label: 'Shape',
                  child: Chips<double>(
                    label: 'Shape',
                    values: {1.5: 'Slide', 16 / 9: '16:9', 4 / 3: '4:3', 1.0: '1:1', 4 / 5: '4:5', 9 / 16: '9:16'},
                    selected: _ratio,
                    onTap: (v) => _put(() => _ratio = v),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SwitchChip('Warm light and dust', on: _colours, onTap: (v) => _put(() => _colours = v)),
                    if (_music == null)
                      ToolButton(Ph.musicNotes, 'Add music', onTap: () => unawaited(_addMusic()))
                    else
                      ToolButton(Ph.x, _music!.name, onTap: () => setState(() => _music = null)),
                  ],
                ),
                if (_music case final m?)
                  Rail(
                    label: 'Music',
                    value: m.volume,
                    usual: 0.7,
                    onChanged: (v) => setState(() => _music = m.put('volume', tidy(v))),
                  ),
                const SizedBox(height: 8),
                YfText(
                  'The film has the sound. Here you see how the slides fall.',
                  style: YfType.caption.copyWith(color: c.inkSoft),
                ),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: YfPrimaryButton(
            label: 'Make the film',
            icon: Ph.filmStrip,
            busy: _busy,
            onTap: _shots.isEmpty ? null : () => unawaited(_make()),
          ),
        ),
      ],
    );
  }

  /// The slides in their order. Held ones go somewhere else, and the chosen one has buttons for the same.
  Widget _tray(BuildContext context) {
    final c = context.yf;
    final now = (_at / _each).floor().clamp(0, _shots.isEmpty ? 0 : _shots.length - 1);
    void move(int from, int to) {
      _shots.insert(to, _shots.removeAt(from));
      _show(to);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 68,
          child: ReorderableListView.builder(
            scrollDirection: Axis.horizontal,
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _shots.length,
            onReorderItem: move,
            proxyDecorator: (child, _, _) => Material(color: c.bg.withValues(alpha: 0), child: child),
            footer: _shots.length >= most
                ? null
                : Tap(
                    label: 'Add photos',
                    round: 12,
                    onTap: () => unawaited(_add()),
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: c.ink.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Ph.plus, color: c.ink),
                    ),
                  ),
            itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
              key: ValueKey(_shots[i].id),
              index: i,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Tap(
                  label: 'Slide ${i + 1}',
                  selected: i == now,
                  round: 12,
                  tip: false,
                  onTap: () => _show(i),
                  child: Container(
                    width: 60,
                    height: 60,
                    foregroundDecoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: i == now ? Border.all(color: c.accent, width: 3) : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        File(_shots[i].viewPath),
                        fit: BoxFit.cover,
                        cacheWidth: 180,
                        errorBuilder: (_, _, _) => ColoredBox(color: c.raised),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_shots.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Row(
              spacing: 6,
              children: [
                Expanded(
                  child: YfText('Slide ${now + 1} of ${_shots.length}', style: YfType.strong.copyWith(color: c.ink)),
                ),
                ToolButton(Ph.arrowLeft, 'Earlier', wide: false, onTap: now > 0 ? () => move(now, now - 1) : null),
                ToolButton(
                  Ph.arrowRight,
                  'Later',
                  wide: false,
                  onTap: now < _shots.length - 1 ? () => move(now, now + 1) : null,
                ),
                ToolButton(
                  Ph.trash,
                  'Take this slide out',
                  wide: false,
                  onTap: () {
                    _shots.removeAt(now);
                    if (_shots.isEmpty) {
                      setState(() => _image = null);
                    } else {
                      _show(now.clamp(0, _shots.length - 1));
                    }
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }
}

extension on Recipe {
  /// Only the light of the lamp. The slides have paper and dates of their own.
  Recipe get withoutPaper => Recipe(
    camera: camera,
    p: this.p,
    seed: seed,
    strength: strength,
    rest: {
      for (final e in rest.entries)
        if (!const {'frame', 'stamp', 'reel'}.contains(e.key)) e.key: e.value,
    },
  );
}
