import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:yf_kit/yf_kit.dart';

import '../../core/bridge/api/cutting.dart' as rust;
import '../../core/bridge/api/easel.dart' as easel_;
import '../../core/bridge/api/photo.dart' show Develop;
import '../../core/closet.dart' show cameraByIdProvider;
import '../../core/darkroom.dart';
import '../../core/easel.dart';
import '../../core/edits.dart';
import '../../core/errors.dart';
import '../../core/files/places.dart';
import '../../core/film/cut.dart';
import '../../core/film/pick.dart';
import '../../core/film/player.dart';
import '../../core/keys.dart';
import '../../core/live.dart' show LiveView;
import '../../core/log.dart';
import '../../core/look/editors.dart';
import '../../core/look/extras.dart';
import '../../core/look/pieces.dart' show targetProvider;
import '../../core/look/place.dart' show PlaceLayer;
import '../../core/look/stamp_editor.dart';
import '../../core/paper.dart';
import '../../core/recipe.dart';
import '../../core/shots.dart';
import '../../core/widgets/copy_sheet.dart';
import '../../core/widgets/glass.dart';
import '../tools/camera_tool.dart';
import '../tools/colour_tools.dart';
import '../tools/curve_tool.dart';
import '../tools/knobs.dart';
import '../tools/words_tool.dart';
import 'export_sheet.dart';
import 'line.dart';
import 'panels.dart';
import 'strip.dart';
import 'work.dart';

/// What can be done with a film: first the line, then the look.
enum CutTool {
  pieces('Cut', Ph.scissors),
  speed('Speed', Ph.gauge),
  shape('Shape', Ph.crop),
  joins('Joins', Ph.intersect),
  sound('Sound', Ph.speakerHigh),
  music('Music', Ph.musicNotes),
  camera('Camera', Ph.camera, look: true),
  light('Light', Ph.sun, look: true, word: 'light'),
  colour('Colour', Ph.dropHalf, look: true, word: 'colour'),
  curves('Curves', Ph.bezierCurve, look: true, word: 'curves'),
  colours('Colours', Ph.palette, look: true, word: 'colours'),
  tones('Tones', Ph.circlesThree, look: true, word: 'wheels'),
  detail('Detail', Ph.diamondsFour, look: true, word: 'detail'),
  lens('Lens', Ph.aperture, look: true, word: 'lens'),
  glass('Glass', Ph.sparkle, look: true, part: 'glass'),
  texture('Texture', Ph.grains, look: true, part: 'texture'),
  date('Date', Ph.calendarBlank, look: true, part: 'stamp'),
  words('Words', Ph.textT, look: true, part: 'frame');

  const CutTool(this.label, this.icon, {this.look = false, this.word, this.part});
  final String label;
  final IconData icon;
  final bool look;
  final String? word;
  final String? part;

  bool on(CutState s, int piece) {
    final e = s.now.pieces[piece], r = s.recipeOf(piece);
    return switch (this) {
      pieces => s.now.pieces.length > 1,
      speed => e.speed != 1 || e.ramp.isNotEmpty || e.back,
      shape => s.now.ratio != 0 || e.places.isNotEmpty || e.whole || e.quarters != 0 || e.mirror,
      joins =>
        s.now.open.kind != JoinKind.cut ||
            s.now.close.kind != JoinKind.cut ||
            s.now.pieces.any((e) => e.join.kind != JoinKind.cut),
      sound => e.mute || e.volume != 1,
      music => s.now.music.isNotEmpty,
      camera => r.camera != 'none',
      words => ((r.rest['frame'] as Part?)?['words'] as List?)?.isNotEmpty ?? false,
      _ => word != null ? r.edit[word] != null : r.rest[part] != null,
    };
  }
}

/// A film and everything that can be done with it. The film itself is never touched.
class CutPage extends ConsumerStatefulWidget {
  const CutPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<CutPage> createState() => _CutPageState();
}

class _CutPageState extends ConsumerState<CutPage> {
  final _line = GlobalKey<FilmLineState>();
  final _chips = {for (final t in CutTool.values) t: GlobalKey()};
  AppLifecycleListener? _life;
  CutPlayer? _player;
  FilmStrip? _strip;
  CutTool _tool = CutTool.pieces;

  /// The piece that was tapped. Without one, tools work on the piece under the line.
  int? _chosen;
  int _under = 0;
  int? _join;
  int _tune = 0;
  bool _end = false;
  bool _everywhere = true;
  bool _comparing = false;
  bool _picking = false;
  bool _busy = false;
  String _colour = 'red';

  /// A picture of the film on the easel, for small cameras and curves.
  Easel? _easel;
  int? _easelOf;
  int _easels = 0;

  CutWork get _work => ref.read(cutWorkProvider(widget.id).notifier);
  CutState? get _s => ref.read(cutWorkProvider(widget.id));

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onHide: () => _player?.pause(),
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
    _player
      ?..removeListener(_moved)
      ..dispose();
    _strip?.dispose();
    _easel?.dispose();
    super.dispose();
  }

  CutPlayer _open(CutState s) =>
      _player ??= ref.read(cutPlayerProvider)(folder: s.shot.folder, base: s.base)..addListener(_moved);

  int _pieceAt(CutState s, double t) {
    if (s.now.pieces.length == 1) return 0;
    final spans = rust.cutLine(doc: s.now.write()).spans;
    return spans.lastWhere((e) => e.begins + e.lead / 2 <= t + 1e-6, orElse: () => spans.first).piece;
  }

  String? _trouble;
  void _moved() {
    final s = _s, player = _player;
    if (!mounted || s == null || player == null) return;
    final under = _pieceAt(s, player.at);
    if (under != _under || player.trouble != _trouble) {
      setState(() {
        _under = under;
        _trouble = player.trouble;
      });
      if (_tool.look && _chosen == null) _putOnEasel();
    }
  }

  int _piece(CutState s) => (_chosen ?? _under).clamp(0, s.now.pieces.length - 1);

  // ---- changes

  void _touch(String what, Cut to) => _work.touch(what, to);
  void _touchPiece(String what, Piece Function(Piece) how) {
    final s = _s!;
    _touch(what, s.now.withPiece(_piece(s), how));
  }

  void _dress(String what, Recipe to) {
    final s = _s!, i = _piece(s);
    var r = to;
    if (to.camera != s.recipeOf(i).camera) {
      // What moves in a film camera comes and goes with it.
      final c = ref.read(cameraByIdProvider)[to.camera];
      r = to.withRest('reel', c == null || c.reel.isEmpty ? null : c.reel);
    }
    _touch(what, s.now.dressed(r, only: _everywhere ? null : i));
  }

  void _choose(CutTool t) {
    _work.settle();
    setState(() {
      _tool = t;
      _picking = false;
      if (t != CutTool.joins) _join = null;
      if (t == CutTool.joins) _join ??= _s == null ? 0 : _nearJoin(_s!);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chips[t]?.currentContext case final c? when c.mounted) {
        unawaited(Scrollable.ensureVisible(c, alignment: 0.5, duration: pace(c, 220), curve: YfMotion.curve));
      }
      if (mounted && t != CutTool.words && t.part == null) ref.read(targetProvider.notifier).aim(null);
    });
    if (t.look) _putOnEasel();
  }

  int _nearJoin(CutState s) {
    final spans = rust.cutLine(doc: s.now.write()).spans;
    if (spans.length < 2) return 0;
    var best = 1;
    for (var i = 1; i < spans.length; i++) {
      final at = _player?.at ?? 0;
      if ((spans[i].begins - at).abs() < (spans[best].begins - at).abs()) best = i;
    }
    return best;
  }

  /// A picture of the piece in full size, without its look, lies ready for tools that ask for one.
  void _putOnEasel({bool again = false}) {
    final s = _s;
    if (s == null) return;
    final piece = _piece(s), id = s.now.pieces[piece].id;
    if (_easelOf == id && !again) return;
    _easelOf = id;
    unawaited(_lay(s, piece));
  }

  Future<File> _still(CutState s, double t, String name) async {
    final to = File(path.join(ref.read(placesProvider).cache.path, 'cut', name));
    await to.parent.create(recursive: true);
    await rust.cutStill(folder: s.shot.folder, doc: s.now.write(), t: t, to: to.path, taken: '');
    return to;
  }

  Future<Easel?> _lay(CutState s, int piece) async {
    final turn = ++_easels;
    try {
      final spans = rust.cutLine(doc: s.now.write()).spans;
      final span = spans.where((e) => e.piece == piece).firstOrNull ?? spans.first;
      final at = (_player?.at ?? 0).clamp(
        span.begins + span.lead,
        max(span.begins + span.lead, span.begins + span.long - 0.05),
      );
      final file = await _still(s, at.toDouble(), '${s.shot.id}-${turn % 4}.jpg');
      if (!mounted || turn != _easels) return null;
      final easel = Easel(
        Develop(from: file.path, recipe: s.recipeOf(piece).write(), shape: 0, mirror: false, zoom: 1, longest: 0),
        enough: 1200,
      );
      await easel.open();
      if (!mounted || turn != _easels) {
        easel.dispose();
        return null;
      }
      final old = _easel;
      setState(() => _easel = easel);
      easel.addListener(() => mounted && _tool == CutTool.curves ? setState(() {}) : null);
      WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
      return easel;
    } on Object catch (e) {
      Log.say('still', e);
      return null;
    }
  }

  // ---- the line

  void _trim(bool start, double by) {
    final s = _s!, i = _chosen;
    if (i == null) return;
    final e = s.now.pieces[i];
    final span = rust.cutLine(doc: s.now.write()).spans.where((o) => o.piece == i).firstOrNull;
    if (span == null) return;
    final fast = span.long > 0.01 ? (e.to - e.from) / span.long : 1.0;
    final to = s.now.trimmed(
      i,
      start: start,
      by: by * fast * (e.back ? -1 : 1),
      most: s.films[e.film]?.seconds ?? e.to,
    );
    _touch(start ? 'Begin moved' : 'End moved', to);
    _show();
    _edge(start);
  }

  /// Shows the end that is being moved.
  void _edge(bool start) {
    final s = _s!, i = _chosen;
    final span = rust.cutLine(doc: s.now.write()).spans.where((o) => o.piece == i).firstOrNull;
    if (span != null) _player?.seek(start ? span.begins + span.lead : span.begins + span.long - 0.04);
  }

  void _split() {
    final s = _s!, t = _player!.at;
    final to = rust.cutSplit(doc: s.now.write(), t: t);
    if (to == null) return;
    HapticFeedback.mediumImpact();
    _work.step('Split', Cut.read(to));
    setState(() => _chosen = null);
  }

  void _cutHere({required bool start}) {
    final s = _s!, t = _player!.at;
    final seen = rust.cutSeen(doc: s.now.write(), t: t);
    if (seen == null || seen.piece != _piece(s)) return;
    final e = s.now.pieces[seen.piece];
    final low = start != e.back;
    final by = seen.film - (low ? e.from : e.to);
    _work.step(
      start ? 'Begins here' : 'Ends here',
      s.now.trimmed(seen.piece, start: start, by: by, most: s.films[e.film]?.seconds ?? e.to),
    );
    if (start) {
      final span = rust.cutLine(doc: _s!.now.write()).spans.where((o) => o.piece == seen.piece).firstOrNull;
      if (span != null) _player!.seek(span.begins + span.lead);
    }
  }

  void _away() {
    final s = _s!, i = _piece(s);
    if (s.now.pieces.length < 2) return;
    _work.step('Piece taken away', s.now.without(i));
    setState(() => _chosen = null);
    _player!.seek(min(_player!.at, rust.cutLine(doc: _s!.now.write()).long));
  }

  void _put(int from, int to) {
    _work.step('Piece moved', _s!.now.moved(from, to));
    setState(() => _chosen = _chosen == null ? null : to);
    final spans = rust.cutLine(doc: _s!.now.write()).spans;
    final span = spans.where((o) => o.piece == to).firstOrNull;
    if (span != null) _player!.seek(span.begins + span.lead);
  }

  void _frame(int by) {
    final s = _s!;
    _player!
      ..pause()
      ..seek(_player!.at + by / max(1, s.films[s.now.pieces[_piece(s)].film]?.fps ?? 30));
  }

  // ---- things from outside

  Future<void> _add() async {
    final s = _s!;
    _player!.pause();
    final phone = Platform.isIOS || Platform.isAndroid;
    final own = [
      for (final o in ref.read(rollProvider))
        if (o.isFilm && o.seen > 0) o,
    ];
    final from = !phone && own.length < 2
        ? 'files'
        : await showYfSheet<String>(
            context,
            builder: (context) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                YfText('Add a film', style: YfType.heading.copyWith(color: context.yf.ink)),
                const SizedBox(height: 8),
                if (own.isNotEmpty)
                  YfRow(
                    icon: Ph.filmStrip,
                    title: 'Your roll',
                    detail: 'With its look, as it was filmed',
                    onTap: () => Navigator.pop(context, 'roll'),
                  ),
                if (phone)
                  YfRow(
                    icon: Ph.images,
                    title: 'Photo library',
                    detail: 'Films of your phone',
                    onTap: () => Navigator.pop(context, 'library'),
                  ),
                YfRow(
                  icon: Ph.folderOpen,
                  title: 'Files',
                  detail: 'yfcm works on a copy',
                  onTap: () => Navigator.pop(context, 'files'),
                ),
              ],
            ),
          );
    if (!mounted || from == null) return;
    var after = _piece(s);
    try {
      if (from == 'roll') {
        final shot = await _pickFilm(own);
        if (shot == null || !mounted) return;
        setState(() => _busy = true);
        await _work.add(
          File(shot.originalPath),
          what: 'Film added',
          after: after,
          recipe: filmBase(await shot.recipe()),
        );
      } else {
        final files = await ref.read(pickFilmsProvider)(library: from == 'library');
        if (files.isEmpty || !mounted) return;
        setState(() => _busy = true);
        for (final f in files) {
          await _work.add(
            f,
            what: 'Film added',
            after: after++,
            recipe: Recipe(camera: 'none', p: const {}, seed: s.base.seed, strength: 0),
          );
        }
      }
    } on YfTrouble catch (e) {
      _say(e.trouble);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Shot?> _pickFilm(List<Shot> own) => showYfSheet<Shot>(
    context,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText('Films in your roll', style: YfType.heading.copyWith(color: context.yf.ink)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (i, o) in own.indexed)
              Tap(
                label: 'Film ${i + 1}, ${clock(((o.rest['seconds'] as num?) ?? 0).toDouble())}',
                round: 12,
                tip: false,
                onTap: () => Navigator.pop(context, o),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(File(o.viewPath), width: 96, height: 96, fit: BoxFit.cover, cacheWidth: 260),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  Future<void> _addMusic() async {
    _player!.pause();
    try {
      final f = await ref.read(pickMusicProvider)();
      if (f == null || !mounted) return;
      setState(() => _busy = true);
      await _work.addMusic(f, at: _player!.at);
      if (mounted) setState(() => _tune = max(0, _s!.now.music.length - 1));
    } on YfTrouble catch (e) {
      _say(e.trouble);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(Trouble t) {
    if (mounted) showYfToast(context, '${t.what} ${t.out}');
  }

  /// The picture under the line as a photo in the roll, in full size and with its look. It can be developed anew like any
  /// other.
  Future<void> _photo() async {
    final s = _s;
    if (s == null || _busy) return;
    _player!.pause();
    HapticFeedback.mediumImpact();
    setState(() => _busy = true);
    try {
      final shots = ref.read(shotsProvider.notifier);
      final at = s.shot.taken.add(Duration(milliseconds: (_player!.at * 1000).round() + 1));
      final folder = shots.folder(at: at);
      try {
        final to = path.join(folder.path, 'original.jpg');
        String two(int n) => '$n'.padLeft(2, '0');
        final of = await rust.cutStill(
          folder: s.shot.folder,
          doc: s.now.write(),
          t: _player!.at,
          to: to,
          taken: '${at.year}:${two(at.month)}:${two(at.day)} ${two(at.hour)}:${two(at.minute)}:${two(at.second)}',
        );
        final r = s.recipeOf(of.piece);
        final recipe = Recipe(
          camera: r.camera,
          p: r.p,
          seed: r.seed,
          strength: r.strength,
          rest: {
            for (final e in r.rest.entries)
              // How a film was framed and moved is no part of a photo. Its place in the cut is a crop.
              if (!const {'reel', 'shape', 'mirror', 'cut', 'baked'}.contains(e.key)) e.key: e.value,
          },
        ).withEdit('crop', of.crop.isEmpty ? null : jsonDecode(of.crop));
        await shots.noteDown(folder, recipe);
        final shot = Shot(
          id: path.basename(folder.path),
          folder: folder.path,
          taken: at,
          original: 'original.jpg',
          camera: recipe.camera,
          ratio: s.ratio,
          rest: {'film': s.shot.id},
        );
        await shots.add(shot);
        ref.read(darkroomProvider.notifier).develop(shot.id);
        if (!mounted) return;
        showYfToast(
          context,
          'The photo is in your roll.',
          action: 'See it',
          onAction: () => mounted ? unawaited(context.push('/roll/${shot.id}')) : null,
        );
      } on Object {
        await folder.delete(recursive: true).then((_) {}, onError: (Object _) {});
        rethrow;
      }
    } on Object catch (e) {
      _say(e is YfTrouble ? e.trouble : YfTrouble(Trouble.saveFailed, e).trouble);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leave() async {
    final work = _work;
    _player?.pause();
    if (context.canPop()) context.pop();
    await work.finish();
  }

  // ---- the page

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(cutWorkProvider(widget.id));
    ref.listen(targetProvider, (_, _) => setState(() {}));
    ref.listen(cutWorkProvider(widget.id).select((s) => s?.trouble), (_, t) {
      if (t != null) _say(t);
    });
    ref.listen(cutWorkProvider(widget.id), (_, _) {
      if (mounted) setState(() {});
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
              for (final mac in const [false, true]) ...{
                SingleActivator(LogicalKeyboardKey.keyZ, control: !mac, meta: mac): _work.undo,
                SingleActivator(LogicalKeyboardKey.keyZ, control: !mac, meta: mac, shift: true): _work.redo,
                SingleActivator(LogicalKeyboardKey.keyY, control: !mac, meta: mac): _work.redo,
              },
              const SingleActivator(LogicalKeyboardKey.bracketRight): () => _tellTool(1),
              const SingleActivator(LogicalKeyboardKey.bracketLeft): () => _tellTool(-1),
            },
            child: KeyBinds(
              autofocus: true,
              binds: {
                YfKey.backFromCut: (_) => unawaited(_leave()),
                if (s != null) ...{
                  YfKey.playFilm: (_) => _player?.toggle(),
                  YfKey.frameNext: (_) => _frame(1),
                  YfKey.frameBefore: (_) => _frame(-1),
                  YfKey.splitFilm: (_) => _split(),
                  YfKey.beginHere: (_) => _cutHere(start: true),
                  YfKey.endHere: (_) => _cutHere(start: false),
                  YfKey.pieceAway: (_) => _away(),
                  YfKey.filmPhoto: (_) => unawaited(_photo()),
                  YfKey.lineWider: (_) => _line.currentState?.widen(1.4),
                  YfKey.lineNarrower: (_) => _line.currentState?.widen(1 / 1.4),
                },
              },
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

  void _tellTool(int by) => _choose(CutTool.values[(_tool.index + by) % CutTool.values.length]);

  Widget _nothing(BuildContext context) {
    final failed = _work.failed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
          child: GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: () => unawaited(_leave())),
        ),
        if (failed != null)
          Expanded(
            child: Center(
              child: YfEmpty(icon: Ph.filmSlate, title: failed.what, detail: failed.out),
            ),
          ),
      ],
    );
  }

  /// Puts what is new into the player, once its size is known.
  (int, int)? _size;
  Cut? _shown;
  void _show() {
    final s = _s, size = _size;
    if (s == null || size == null || _player == null) return;
    var cut = s.now;
    if (_comparing) cut = cut.withPieces([for (final e in cut.pieces) e.put('recipe', null)]);
    final was = _shown;
    _shown = cut;
    _player!.show(cut, size, onlySeen: was != null && _heard(was) == _heard(cut));
  }

  /// All that has to do with sound and time.
  static String _heard(Cut c) => jsonEncode([
    for (final e in c.pieces)
      [
        for (final w in const ['film', 'from', 'to', 'speed', 'ramp', 'back', 'volume', 'mute', 'voice', 'join'])
          e.all[w],
        // The camera has a sound of its own.
        (e.all['recipe'] as Part?)?['reel'],
      ],
    c.all['music'],
  ]);

  Widget _page(BuildContext context, CutState s) {
    final player = _open(s);
    _strip ??= FilmStrip(s.shot.folder);
    if ((_chosen ?? 0) >= s.now.pieces.length) _chosen = null;
    if ((_join ?? 0) > s.now.pieces.length) _join = s.now.pieces.length;
    if (_tune >= s.now.music.length) _tune = max(0, s.now.music.length - 1);
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > 720 && box.maxWidth > box.maxHeight;
        final stage = Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: _stage(context, s, player),
          ),
        );
        final panel = AnimatedSwitcher(
          duration: pace(context, 180),
          layoutBuilder: (now, old) => Stack(alignment: Alignment.topCenter, children: [...old, ?now]),
          child: SingleChildScrollView(
            key: ValueKey(_tool),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: Center(
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: _panel(context, s)),
            ),
          ),
        );
        final line = FilmLine(
          key: _line,
          state: s,
          player: player,
          strip: _strip!,
          piece: _chosen,
          join: _tool == CutTool.joins ? _join : null,
          sounds: _tool == CutTool.sound || _tool == CutTool.music,
          onPiece: (i) {
            setState(() => _chosen = i);
            if (_tool == CutTool.joins) _choose(CutTool.pieces);
            if (_tool.look) _putOnEasel();
          },
          onJoin: (i) {
            _choose(CutTool.joins);
            setState(() {
              _join = i;
              _chosen = null;
            });
            _seekJoin(i);
          },
          onTrim: _trim,
          onTrimmed: (start) {
            _work.settle();
            _edge(start);
          },
          onMove: _put,
        );
        if (wide) {
          return Row(
            children: [
              Expanded(
                child: Column(
                  children: [_bar(context, s), stage, _clock(context, s, player), line, const SizedBox(height: 8)],
                ),
              ),
              SizedBox(
                width: 360,
                child: ColoredBox(
                  color: context.yf.bg,
                  child: Column(
                    children: [
                      _tools(context, s),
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
            stage,
            _clock(context, s, player),
            line,
            // Always the same room, or the film would jump with each tool.
            SizedBox(
              height: (box.maxHeight * (box.maxHeight < 640 ? 0.21 : 0.27)).clamp(112, 260),
              child: Align(alignment: Alignment.topCenter, child: panel),
            ),
            _tools(context, s),
          ],
        );
      },
    );
  }

  /// Shows a join from a moment before it.
  void _seekJoin(int i) {
    final s = _s!;
    final l = rust.cutLine(doc: s.now.write());
    final to = i <= 0 ? 0.0 : (i >= l.spans.length ? l.long - 1 : l.spans[i].begins - 0.6);
    _player!.seek(max(0, to));
  }

  Widget _bar(BuildContext context, CutState s) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
    child: Row(
      children: [
        GlassButton(icon: Ph.caretLeft, label: 'Done, back to the roll', size: 44, onTap: () => unawaited(_leave())),
        const Spacer(),
        GlassButton(icon: Ph.arrowUUpLeft, label: 'Undo', size: 44, onTap: s.canUndo ? _work.undo : null),
        const SizedBox(width: 6),
        GlassButton(icon: Ph.arrowUUpRight, label: 'Redo', size: 44, onTap: s.canRedo ? _work.redo : null),
        const Spacer(),
        GlassButton(
          icon: Ph.squareHalf,
          label: _comparing ? 'Show the film as it is now' : 'Show the film as it was filmed',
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
          onTap: () {
            _player?.pause();
            _work.settle();
            unawaited(showFilmExport(context, _s!, at: _player?.at ?? 0));
          },
        ),
      ],
    ),
  );

  Widget _clock(BuildContext context, CutState s, CutPlayer player) {
    final p = context.yf;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      child: Row(
        children: [
          ListenableBuilder(
            listenable: player,
            builder: (context, _) => GlassButton(
              icon: player.playing ? PhFill.pause : PhFill.play,
              label: player.playing ? 'Stand still' : 'Play',
              size: 44,
              onTap: player.toggle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ListenableBuilder(
              listenable: player,
              builder: (context, _) => FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: clock(player.at),
                        style: YfType.number.copyWith(color: p.ink),
                      ),
                      TextSpan(
                        text: '  ${clock(player.long)}',
                        style: YfType.numberSmall.copyWith(color: p.inkSoft),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          GlassButton(icon: Ph.cameraPlus, label: 'Photo of this picture', size: 44, onTap: _busy ? null : _photo),
          const SizedBox(width: 6),
          GlassButton(
            icon: Ph.magnifyingGlassMinus,
            label: 'Narrower line',
            size: 44,
            onTap: () => _line.currentState?.widen(1 / 1.6),
          ),
          const SizedBox(width: 6),
          GlassButton(
            icon: Ph.magnifyingGlassPlus,
            label: 'Wider line',
            size: 44,
            onTap: () => _line.currentState?.widen(1.6),
          ),
        ],
      ),
    );
  }

  // ---- the picture

  Widget _stage(BuildContext context, CutState s, CutPlayer player) => LayoutBuilder(
    builder: (context, box) {
      final fit = applyBoxFit(BoxFit.contain, Size(s.ratio * 1000, 1000), box.biggest).destination;
      final size = CutPlayer.sizeFor(fit, MediaQuery.devicePixelRatioOf(context));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _size = size;
        _show();
      });
      final i = _piece(s);
      final target = ref.read(targetProvider);
      final Widget layer = switch (_tool) {
        CutTool.shape when !s.now.pieces[i].whole => _ShapeLayer(onMove: _drag, onZoom: _zoom, size: fit),
        CutTool.colour || CutTool.colours when _picking => MouseRegion(
          cursor: SystemMouseCursors.precise,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => unawaited(_picked(Offset(d.localPosition.dx / fit.width, d.localPosition.dy / fit.height))),
          ),
        ),
        _ when _tool.part != null && target != null => PlaceLayer(
          glass: s.recipeOf(i).rest['glass'] as Part?,
          stamp: s.recipeOf(i).rest['stamp'] as Part?,
          frame: s.recipeOf(i).rest['frame'] as Part?,
          onChanged: (e, to) => _dress(_tool.label, _s!.recipeOf(i).withRest(e.name, to)),
        ),
        _ => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: player.toggle,
          onLongPressStart: (_) => setState(() => _comparing = true),
          onLongPressEnd: (_) => setState(() => _comparing = false),
          excludeFromSemantics: true,
        ),
      };
      return Center(
        child: ListenableBuilder(
          listenable: player,
          builder: (context, layer) => Semantics(
            image: true,
            label: YfWords.of('The film'),
            child: SizedBox.fromSize(
              size: fit,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: context.yf.raised),
                    if (player.trouble != null)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: YfText(
                            '${Trouble.filmStrange.what} ${Trouble.filmStrange.out}',
                            textAlign: TextAlign.center,
                            style: YfType.body.copyWith(color: context.yf.inkSoft),
                          ),
                        ),
                      )
                    else if (player.picture != null)
                      LiveView(player.picture!),
                    layer!,
                    if (_comparing)
                      Positioned(
                        top: 10,
                        left: 0,
                        right: 0,
                        child: IgnorePointer(
                          child: Center(
                            child: Glass(
                              radius: 14,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              child: YfText('As it was filmed', style: YfType.small.copyWith(color: Paper.white)),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          child: layer,
        ),
      );
    },
  );

  /// The frame in the upright film: its left upper corner, and where its two sides go.
  (Offset, Offset, Offset) _corners(CutState s, int i, double part) {
    final e = s.now.pieces[i], said = s.films[e.film];
    final c = rust.cutCorners(
      piece: e.write(),
      part_: part,
      filmRatio: said == null ? s.ratio : said.wide / said.high,
      ratio: s.ratio,
    );
    final from = Offset(c[0], c[1]);
    return (from, Offset(c[2], c[3]) - from, Offset(c[6], c[7]) - from);
  }

  double get _part => _end && (_s!.now.pieces[_piece(_s!)].places.length > 1) ? 1 : 0;

  /// The picture goes with the finger.
  void _drag(Offset by) {
    final s = _s!, i = _piece(s);
    _toEnd(s, i);
    final (from, across, down) = _corners(s, i, _part);
    final middle = from + across / 2 + down / 2 - across * by.dx - down * by.dy;
    _place('Moved', {'x': tidy(middle.dx.clamp(0, 1)), 'y': tidy(middle.dy.clamp(0, 1))});
  }

  void _zoom(double by, double turn) {
    final s = _s!, e = s.now.pieces[_piece(s)];
    final now = _placeOf(e);
    _toEnd(s, _piece(s));
    _place('Closer', {
      'size': tidy((now.number('size', 1) / by).clamp(0.2, 1)),
      if (turn != 0) 'turn': tidy((now.number('turn') - turn * 180 / pi).clamp(-45, 45)),
    });
  }

  Part _placeOf(Piece e) => e.places.isEmpty ? const {} : (_part == 1 ? e.places.last : e.places.first);

  void _place(String what, Part to) {
    final last = _part == 1;
    _touchPiece(what, (e) {
      final all = [...e.places];
      if (all.isEmpty) all.add(const {});
      final n = last ? all.length - 1 : 0;
      all[n] = {...all[n], ...to};
      // A place that was moved out of the film comes back to its rim, or a finger would pull at nothing for a while.
      final fresh = e.put('places', all);
      if (to.containsKey('x') || to.containsKey('size')) {
        final s = _s!, said = s.films[e.film];
        final c = rust.cutCorners(
          piece: fresh.write(),
          part_: last ? 1 : 0,
          filmRatio: said == null ? s.ratio : said.wide / said.high,
          ratio: s.ratio,
        );
        all[n] = {...all[n], 'x': tidy((c[0] + c[4]) / 2), 'y': tidy((c[1] + c[5]) / 2)};
      }
      final plain =
          all.length == 1 &&
          all[0].number('size', 1) > 0.999 &&
          all[0].number('turn') == 0 &&
          (all[0].number('x', 0.5) - 0.5).abs() < 0.002 &&
          (all[0].number('y', 0.5) - 0.5).abs() < 0.002;
      return e.put('places', plain ? null : all);
    });
    _show();
  }

  /// The end of a movement is seen at the end of the piece.
  void _toEnd(CutState s, int i) {
    if (s.now.pieces[i].places.length < 2) return;
    final span = rust.cutLine(doc: s.now.write()).spans.where((o) => o.piece == i).firstOrNull;
    if (span == null) return;
    final to = _part == 1 ? span.begins + span.long - 0.04 : span.begins + span.lead;
    if ((_player!.at - to).abs() > 0.05) {
      _player!
        ..pause()
        ..seek(to);
    }
  }

  Future<void> _picked(Offset at) async {
    final s = _s!, i = _piece(s);
    _player!.pause();
    setState(() => _picking = false);
    final seen = rust.cutSeen(doc: s.now.write(), t: _player!.at);
    // A new picture of this very moment.
    final easel = await _lay(s, seen?.piece ?? i);
    if (easel?.facts == null || !mounted) return;
    final (from, across, down) = _corners(s, seen?.piece ?? i, seen?.part_ ?? 0);
    final p = from + across * at.dx + down * at.dy;
    try {
      final t = await easel_.easelTouch(id: easel!.facts!.id, x: p.dx.clamp(0, 1), y: p.dy.clamp(0, 1));
      if (!mounted) return;
      final r = _s!.recipeOf(i);
      if (_tool == CutTool.colour) {
        _dress(
          'Grey picked',
          r.withEdit('colour', {...?r.edit.inner('colour'), 'warmth': tidy(t.warmth), 'tint': tidy(t.tint)}),
        );
      } else if (t.colour case final c?) {
        setState(() => _colour = Paper.eight.keys.elementAt(c));
      } else {
        showYfToast(context, 'This is grey. Tap something with a colour.');
      }
    } on Object catch (e) {
      Log.say('pick', e);
    }
  }

  // ---- under the thumb

  Widget _tools(BuildContext context, CutState s) {
    final p = context.yf;
    final i = _piece(s);
    return SizedBox(
      height: 46 + MediaQuery.textScalerOf(context).scale(14),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            for (final t in CutTool.values) ...[
              if (t == CutTool.camera)
                Container(width: 1, height: 26, margin: const EdgeInsets.symmetric(horizontal: 4), color: p.line),
              Tap(
                key: _chips[t],
                label: t.label,
                value: t.on(s, i) ? 'In use' : null,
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
                          if (t != CutTool.camera && t.on(s, i))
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
          ],
        ),
      ),
    );
  }

  Widget _panel(BuildContext context, CutState s) {
    final i = _piece(s), e = s.now.pieces[i], n = s.now.pieces.length;
    final said = s.films[e.film];
    final spans = rust.cutLine(doc: s.now.write()).spans;
    final span = spans.where((o) => o.piece == i).firstOrNull;
    if (_tool.look) return _look(context, s, i);
    return switch (_tool) {
      CutTool.speed => SpeedPanel(
        piece: e,
        touch: _touchPiece,
        long: span?.long ?? 0,
        sound: (said?.sound ?? false) && !e.mute,
      ),
      CutTool.shape => ShapePanel(
        ratio: s.now.ratio,
        piece: e,
        end: _end,
        onShape: (v) => _work.step('Shape', s.now.put('ratio', v == 0 ? null : v)),
        onEnd: (v) {
          setState(() => _end = v);
          _toEnd(s, i);
        },
        touch: (what, how) {
          _touchPiece(what, how);
          if (what == 'Movement') setState(() => _end = false);
        },
        onPlace: (what, word, to) {
          _toEnd(s, i);
          _place(what, {word: tidy(to)});
        },
      ),
      CutTool.joins => _joinPanel(s, n),
      CutTool.sound => SoundPanel(
        piece: e,
        has: said?.sound ?? false,
        many: n > 1,
        touch: _touchPiece,
        onAll: (on) => _work.step(
          'All without sound',
          s.now.withPieces([for (final o in s.now.pieces) o.put('mute', on ? true : null)]),
        ),
      ),
      CutTool.music => ListenableBuilder(
        listenable: _player!,
        builder: (context, _) => MusicPanel(
          music: s.now.music,
          open: _tune,
          at: _player!.at,
          onOpen: (t) => setState(() => _tune = t),
          onAdd: _busy ? () {} : () => unawaited(_addMusic()),
          touch: (what, how) =>
              _touch(what, s.now.withMusic([for (final (n, m) in s.now.music.indexed) n == _tune ? how(m) : m])),
          onAway: () => _work.step('Music taken away', s.now.withMusic([...s.now.music]..removeAt(_tune))),
        ),
      ),
      _ => ListenableBuilder(
        listenable: _player!,
        builder: (context, _) {
          final at = _player!.at;
          final from = span?.begins ?? 0, to = from + (span?.long ?? 0);
          final inside = at > from + 0.05 && at < to - 0.05;
          return PiecePanel(
            count: n,
            piece: i,
            // The line may stand in another piece than the chosen one.
            onSplit: spans.any((o) => at > o.begins + 0.05 && at < o.begins + o.long - 0.05) ? _split : null,
            onBegin: inside ? () => _cutHere(start: true) : null,
            onEnd: inside ? () => _cutHere(start: false) : null,
            onMove: (to) => _put(i, to),
            onTwice: () => _work.step('Piece twice', s.now.twice(i)),
            onAway: n > 1 ? _away : null,
            onAdd: _busy ? () {} : () => unawaited(_add()),
          );
        },
      ),
    };
  }

  Widget _joinPanel(CutState s, int n) {
    final at = _join ?? 0;
    final join = at == 0 ? s.now.open : (at >= n ? s.now.close : s.now.pieces[at].join);
    void go(Join j) {
      _touch(
        at == 0 ? 'Begin of the film' : (at >= n ? 'End of the film' : 'Join'),
        at == 0
            ? s.now.withEnd(open: j)
            : at >= n
            ? s.now.withEnd(close: j)
            : s.now.withPiece(at, (e) => e.withJoin(j)),
      );
      // A join is only known when it is seen.
      _seekJoin(at);
      _show();
      _player!.play();
      _stopAfter(at, n);
    }

    return JoinPanel(
      at: at,
      count: n,
      join: join,
      onAt: (v) {
        setState(() => _join = v);
        _seekJoin(v);
      },
      onChanged: go,
      onAll: () => _work.step(
        'The same joins',
        s.now.withPieces([for (final (k, e) in s.now.pieces.indexed) k == 0 ? e : e.withJoin(join)]),
      ),
    );
  }

  /// Plays over a join and stands still behind it.
  Timer? _after;
  void _stopAfter(int at, int n) {
    _after?.cancel();
    final l = rust.cutLine(doc: _s!.now.write());
    final to = at >= l.spans.length ? l.long : l.spans[at].begins + max(1, l.spans[at].lead) + 0.6;
    _after = Timer.periodic(const Duration(milliseconds: 60), (t) {
      if (!mounted || !(_player?.playing ?? false)) return t.cancel();
      if (_player!.at >= to || _player!.at < 0) {
        _player!.pause();
        t.cancel();
      }
    });
  }

  Widget _look(BuildContext context, CutState s, int i) {
    final r = s.recipeOf(i);
    Part? part(String name) => r.rest[name] as Part?;
    final easel = _easel;
    if (_tool == CutTool.curves && easel != null) easel.show(r.withRest('frame', null), longest: 400);
    final c = ref.watch(cameraByIdProvider)[r.camera];
    final tool = switch (_tool) {
      CutTool.camera when easel == null => const SizedBox(height: 100),
      CutTool.camera => CameraTool(key: ObjectKey(easel), easel: easel!, recipe: r, taken: s.shot.taken, touch: _dress),
      CutTool.light => EditKnobs(word: 'light', knobs: lightKnobs, recipe: r, touch: _dress),
      CutTool.colour => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EditKnobs(word: 'colour', knobs: colourKnobs, recipe: r, touch: _dress),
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
          if (_picking) const Hint('Tap something in the film that should be grey or white.'),
        ],
      ),
      CutTool.curves => CurveTool(recipe: r, touch: _dress, image: easel?.image),
      CutTool.colours => EightTool(
        recipe: r,
        touch: _dress,
        open: _colour,
        onOpen: (c) => setState(() => _colour = c),
        picking: _picking,
        onPick: (on) => setState(() => _picking = on),
      ),
      CutTool.tones => ToneTool(recipe: r, touch: _dress),
      CutTool.detail => EditKnobs(word: 'detail', knobs: detailKnobs, recipe: r, touch: _dress),
      CutTool.lens => EditKnobs(word: 'lens', knobs: lensKnobs, recipe: r, touch: _dress),
      CutTool.glass => GlassEditor(value: part('glass'), onChanged: (v) => _dress('Glass', r.withRest('glass', v))),
      CutTool.texture => TextureEditor(
        value: part('texture'),
        onChanged: (v) => _dress('Texture', r.withRest('texture', v)),
      ),
      CutTool.date => StampEditor(
        value: part('stamp'),
        onChanged: (v) => _dress(
          'Date',
          r.withRest(
            'stamp',
            v == null
                ? null
                : {...Extras.dated(v, taken: s.shot.taken, camera: c?.name ?? ''), if (v['off'] == true) 'off': true},
          ),
        ),
      ),
      _ => WordsTool(frame: part('frame'), onChanged: (what, to) => _dress(what, r.withRest('frame', to))),
    };
    if (s.now.pieces.length < 2) return tool;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfSegmented<bool>(
          values: const [true, false],
          labels: ['The whole film', 'Piece ${i + 1}'],
          value: _everywhere,
          onChanged: (v) => setState(() => _everywhere = v),
        ),
        const SizedBox(height: 10),
        tool,
      ],
    );
  }

  // ---- more

  Future<void> _more(BuildContext context) async {
    final s = _s;
    if (s == null) return;
    _player?.pause();
    final what = await showYfSheet<String>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (icon, title, detail, word) in [
            (Ph.clockCounterClockwise, 'History', 'Go back to any step', 'history'),
            (Ph.image, 'Picture for the roll', 'The one under the line stands for the film', 'cover'),
            (Ph.copy, 'Copy the look', 'To put it onto photos or other films', 'copy'),
            if (ref.read(editCopyProvider) != null) (Ph.clipboardText, 'Paste a look', 'Onto this film', 'paste'),
            if (s.now.write() != s.steps.first.cut.write())
              (Ph.arrowCounterClockwise, 'Start over', 'As it was filmed. You can undo this', 'over'),
          ])
            YfRow(icon: icon, title: title, detail: detail, onTap: () => Navigator.pop(context, word)),
        ],
      ),
    );
    if (!context.mounted || what == null) return;
    _work.settle();
    switch (what) {
      case 'history':
        await showCutHistory(context, widget.id);
      case 'cover':
        _work.step('Picture for the roll', s.now.put('cover', tidy(_player!.at)));
      case 'copy':
        final done = await showCopy(context, ref, s.recipeOf(_piece(s)));
        if (done && context.mounted)
          showYfToast(context, 'Copied. Paste it onto photos in the roll, or onto a film here.');
      case 'paste':
        final c = ref.read(editCopyProvider);
        if (c != null) _dress('Pasted', s.recipeOf(_piece(s)).pasted(c.recipe, c.parts));
      case 'over':
        setState(() => _chosen = null);
        _work.step('Started over', s.steps.first.cut);
    }
  }
}

/// Every step of the work, the newest on top. A tap goes there.
Future<void> showCutHistory(BuildContext context, String id) => showYfSheet<void>(
  context,
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final s = ref.watch(cutWorkProvider(id));
      if (s == null) return const SizedBox();
      final p = context.yf;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          YfText('History', style: YfType.heading.copyWith(color: p.ink)),
          const SizedBox(height: 12),
          for (var i = s.steps.length - 1; i >= 0; i--)
            YfRow(
              icon: i == s.at ? PhFill.checkCircle : (i > s.at ? Ph.arrowUUpRight : Ph.circle),
              title: s.steps[i].what,
              detail: i == s.at ? 'The film as it is now' : (i > s.at ? 'Taken back' : null),
              trailing: const SizedBox(),
              onTap: () => ref.read(cutWorkProvider(id).notifier).goTo(i),
            ),
          const SizedBox(height: 8),
          YfText(
            'The history stays with the film. The film itself is never changed.',
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
        ],
      );
    },
  ),
);

/// One finger moves the picture in its shape, two bring it closer and turn it. Lines help while it moves.
class _ShapeLayer extends StatefulWidget {
  const _ShapeLayer({required this.onMove, required this.onZoom, required this.size});

  /// By parts of the frame.
  final ValueChanged<Offset> onMove;
  final void Function(double by, double turn) onZoom;
  final Size size;

  @override
  State<_ShapeLayer> createState() => _ShapeLayerState();
}

class _ShapeLayerState extends State<_ShapeLayer> {
  bool _on = false;
  double _scale = 1, _turn = 0;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: (e) {
      if (e is PointerScrollEvent) widget.onZoom(exp(-e.scrollDelta.dy / 600), 0);
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: (_) => setState(() {
        _on = true;
        _scale = 1;
        _turn = 0;
      }),
      onScaleUpdate: (d) {
        if (d.pointerCount > 1) {
          widget.onZoom(d.scale / _scale, d.rotation - _turn);
          _scale = d.scale;
          _turn = d.rotation;
        }
        final by = d.focalPointDelta;
        if (by != Offset.zero) widget.onMove(Offset(by.dx / widget.size.width, by.dy / widget.size.height));
      },
      onScaleEnd: (_) => setState(() => _on = false),
      child: AnimatedOpacity(
        opacity: _on ? 1 : 0,
        duration: pace(context, 160),
        child: CustomPaint(painter: const _Thirds(), child: const SizedBox.expand()),
      ),
    ),
  );
}

class _Thirds extends CustomPainter {
  const _Thirds();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Paper.white.withValues(alpha: 0.5)
      ..strokeWidth = 0.8;
    for (final t in const [1 / 3, 2 / 3]) {
      canvas
        ..drawLine(Offset(size.width * t, 0), Offset(size.width * t, size.height), p)
        ..drawLine(Offset(0, size.height * t), Offset(size.width, size.height * t), p);
    }
  }

  @override
  bool shouldRepaint(_Thirds old) => false;
}
