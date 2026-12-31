import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/bridge/api/cutting.dart' as rust;
import '../../core/film/cut.dart';
import '../../core/film/player.dart';
import '../../core/paper.dart';
import '../../core/recipe.dart';
import '../../core/widgets/glass.dart';
import 'strip.dart';
import 'work.dart';

String clock(double seconds) {
  final s = max(0, seconds);
  return '${s ~/ 60}:${(s % 60).toStringAsFixed(1).padLeft(4, '0')}';
}

/// The film as a line of small pictures. The time that is seen stands still in the middle, and the pictures are pulled
/// under it. The chosen piece has two handles. A held piece can be put somewhere else.
class FilmLine extends StatefulWidget {
  const FilmLine({
    super.key,
    required this.state,
    required this.player,
    required this.strip,
    required this.piece,
    required this.join,
    required this.sounds,
    required this.onPiece,
    required this.onJoin,
    required this.onTrim,
    required this.onTrimmed,
    required this.onMove,
  });
  final CutState state;
  final CutPlayer player;
  final FilmStrip strip;

  /// The chosen piece.
  final int? piece;

  /// The chosen border: 0 is the beginning of the film, the number of pieces its end.
  final int? join;

  /// Shows how loud it is.
  final bool sounds;
  final ValueChanged<int?> onPiece;
  final ValueChanged<int> onJoin;

  /// An end of the chosen piece is pulled, by seconds that are seen.
  final void Function(bool start, double by) onTrim;
  final ValueChanged<bool> onTrimmed;
  final void Function(int from, int to) onMove;

  /// Without large words.
  static double high(BuildContext context) => _FilmLineState._pieces + _FilmLineState._under + _FilmLineState._ruler;

  @override
  State<FilmLine> createState() => FilmLineState();
}

typedef FilmLineState = _FilmLineState;

class _FilmLineState extends State<FilmLine> with TickerProviderStateMixin {
  static const _ruler = 20.0, _pieces = 56.0, _under = 46.0, _small = 52.0;
  static const _least = 3.0, _mostScale = 480.0;

  late final _fling = AnimationController.unbounded(vsync: this)..addListener(_flung);
  late rust.CutLine _line = rust.cutLine(doc: widget.state.now.write());

  /// Points for a second.
  double _scale = 0;
  double _scaleFrom = 1;
  bool _wasPlaying = false;

  /// The time in the middle while an end is pulled, so that the other end stands still.
  double? _anchor;

  /// Which end is pulled: the begin or the end.
  bool? _pulling;

  /// Brings the line back under the time that is seen.
  late final _home = AnimationController(vsync: this)..addListener(_homing);
  double _from = 0;

  int? _lifted;
  int _drop = 0;
  double _finger = 0;

  double get _at => _anchor ?? widget.player.at;

  @override
  void didUpdateWidget(FilmLine old) {
    super.didUpdateWidget(old);
    if (!identical(old.state.now, widget.state.now)) {
      final before = _line.long;
      _line = rust.cutLine(doc: widget.state.now.write());
      // What is on the other side of the piece stands still while its begin is pulled.
      if (_pulling == true) _anchor = _anchor! + _line.long - before;
    }
  }

  @override
  void dispose() {
    _home.dispose();
    _fling.dispose();
    super.dispose();
  }

  /// All of it on the screen, or as wide as one wants.
  void widen(double by) => setState(() => _scale = (_scale * by).clamp(_least, _mostScale));

  void _flung() {
    widget.player.seek(_fling.value);
    if (_fling.value <= 0 || _fling.value >= _line.long) _fling.stop();
  }

  void _began(ScaleStartDetails d) {
    _fling.stop();
    _home.stop();
    _anchor = null;
    _scaleFrom = _scale;
    _wasPlaying = widget.player.playing;
    if (_wasPlaying) widget.player.pause();
  }

  void _moved(ScaleUpdateDetails d) {
    if (d.pointerCount > 1 && d.scale != 1) {
      setState(() => _scale = (_scaleFrom * d.horizontalScale).clamp(_least, _mostScale));
    }
    widget.player.seek((widget.player.at - d.focalPointDelta.dx / _scale).clamp(0, _line.long));
  }

  void _ended(ScaleEndDetails d) {
    final v = -d.velocity.pixelsPerSecond.dx / _scale;
    if (v.abs() * _scale < 120 || context.yfCalm) return;
    _fling.animateWith(FrictionSimulation(0.05, widget.player.at, v));
  }

  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed) return widen(exp(-e.scrollDelta.dy / 400));
    final by = e.scrollDelta.dx.abs() > e.scrollDelta.dy.abs() ? e.scrollDelta.dx : e.scrollDelta.dy;
    widget.player.seek((widget.player.at + by / _scale).clamp(0, _line.long));
  }

  // ---- the ends of a piece

  void _pull(bool start, double dx) {
    _home.stop();
    _anchor ??= widget.player.at;
    _pulling = start;
    widget.onTrim(start, dx / _scale);
  }

  void _pulled(bool start) {
    _pulling = null;
    widget.onTrimmed(start);
    if (_anchor == null) return;
    _from = _anchor!;
    _home.duration = pace(context, 240);
    _home.forward(from: 0);
  }

  void _homing() => setState(() {
    final t = YfMotion.curve.transform(_home.value);
    _anchor = _home.isCompleted ? null : _from + (widget.player.at - _from) * t;
  });

  // ---- another place

  void _held(Offset at, double wide) {
    if (at.dy < _ruler || at.dy > _ruler + _pieces) return;
    for (final (n, s) in _line.spans.indexed) {
      final (from, to) = _ends(n);
      if (at.dx >= _x(from, wide) && at.dx < _x(to, wide)) {
        _lift(s.piece, at.dx);
        return _carry(at.dx, wide);
      }
    }
  }

  void _lift(int i, double x) {
    HapticFeedback.mediumImpact();
    widget.player.pause();
    setState(() {
      _lifted = i;
      _drop = i;
      _finger = x;
    });
  }

  void _carry(double x, double wide) {
    final n = widget.state.now.pieces.length;
    final left = wide / 2 - n * _small / 2;
    final to = ((x - left) / _small).floor().clamp(0, n - 1);
    if (to != _drop) HapticFeedback.selectionClick();
    setState(() {
      _finger = x;
      _drop = to;
    });
  }

  void _put() {
    final from = _lifted;
    setState(() => _lifted = null);
    if (from != null && from != _drop) widget.onMove(from, _drop);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth;
      if (_scale == 0) _scale = (wide * 0.8 / max(0.5, _line.long)).clamp(24.0, 160.0);
      return SizedBox(
        height: _ruler + _pieces + _under,
        child: Listener(
          onPointerSignal: _wheel,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: _began,
            onScaleUpdate: _moved,
            onScaleEnd: _ended,
            onTap: () => widget.onPiece(null),
            // Not at the pieces themselves: while one is carried, all of them are drawn another way.
            onLongPressStart: widget.state.now.pieces.length < 2 ? null : (d) => _held(d.localPosition, wide),
            onLongPressMoveUpdate: (d) => _lifted == null ? null : _carry(d.localPosition.dx, wide),
            onLongPressEnd: (_) => _put(),
            onLongPressCancel: () => _lifted == null ? null : setState(() => _lifted = null),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              label: YfWords.of('The film as a line'),
              child: ClipRect(
                child: ListenableBuilder(
                  listenable: widget.player,
                  builder: (context, _) => Stack(
                    clipBehavior: Clip.none,
                    // What is not on the screen is an empty box, and that must not decide the size.
                    fit: StackFit.expand,
                    children: _lifted != null ? _carried(context, wide) : _laid(context, wide),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  double _x(double t, double wide) => wide / 2 + (t - _at) * _scale;

  /// Where a piece is seen alone: a join belongs half to each.
  (double, double) _ends(int n) {
    final s = _line.spans[n], next = n + 1 < _line.spans.length ? _line.spans[n + 1] : null;
    return (s.begins + s.lead / 2, s.begins + s.long - (next?.lead ?? 0) / 2);
  }

  List<Widget> _laid(BuildContext context, double wide) {
    final p = context.yf;
    final pieces = widget.state.now.pieces;
    final chosen = _line.spans.indexWhere((s) => s.piece == widget.piece);
    Widget join(int n, double t) {
      final x = _x(t, wide);
      if (x < -30 || x > wide + 30) return const SizedBox();
      final cut = widget.state.now;
      final j = n == 0 ? cut.open : (n >= pieces.length ? cut.close : pieces[n].join);
      final on = widget.join == n;
      final name = n == 0
          ? 'How the film begins'
          : (n >= pieces.length ? 'How the film ends' : 'Join before piece ${n + 1}');
      return Positioned(
        left: x - 22,
        top: _ruler + _pieces + 1,
        child: Tap(
          label: name,
          value: j.kind.label,
          selected: on,
          round: 12,
          onTap: () => widget.onJoin(n),
          child: AnimatedContainer(
            duration: pace(context, 160),
            width: 30,
            height: 26,
            decoration: BoxDecoration(
              color: on ? p.accent : (j.kind == JoinKind.cut ? p.ink.withValues(alpha: 0.12) : p.accentSoft),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              joinIcon(j.kind, end: n == 0 || n >= pieces.length),
              size: 16,
              color: on ? p.onAccent : (j.kind == JoinKind.cut ? p.inkSoft : p.accentText),
            ),
          ),
        ),
      );
    }

    return [
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: _ruler,
        child: CustomPaint(
          painter: _Ruler(at: _at, scale: _scale, long: _line.long, ink: p.inkSoft),
        ),
      ),
      for (final (n, s) in _line.spans.indexed)
        if (_ends(n) case (final from, final to) when _x(to, wide) > 0 && _x(from, wide) < wide)
          Positioned(
            key: ValueKey(pieces[s.piece].id),
            left: _x(from, wide) + 0.75,
            top: _ruler,
            width: max(2, (to - from) * _scale - 1.5),
            height: _pieces,
            child: _piece(context, s.piece, Offset(_x(from, wide), wide), s.long),
          ),
      for (final t in widget.state.now.music)
        if (_x(t.at, wide) < wide)
          Positioned(
            left: max(-8, _x(t.at, wide)),
            top: _ruler + _pieces + 1,
            width: max(
              0,
              min(wide + 8, _x(t.long > 0 ? min(_line.long, t.at + t.long) : _line.long, wide)) -
                  max(-8, _x(t.at, wide)),
            ),
            height: 4,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(color: p.accentText, borderRadius: BorderRadius.circular(2)),
              ),
            ),
          ),
      // Between very short pieces there is room for one of them. The panel goes through all.
      for (final (n, s) in _line.spans.indexed)
        if (n == 0 || widget.join == s.piece || (_ends(n).$1 - _ends(n - 1).$1) * _scale > 30)
          join(s.piece, _ends(n).$1),
      join(pieces.length, _line.long),
      if (chosen >= 0) ...[
        for (final start in const [true, false]) _handle(context, start, _ends(chosen), wide),
      ],
      Positioned(
        left: wide / 2 - 1.25,
        top: _ruler - 5,
        width: 2.5,
        height: _pieces + 10,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Paper.white,
              borderRadius: BorderRadius.circular(2),
              boxShadow: [BoxShadow(color: Paper.black.withValues(alpha: 0.6), blurRadius: 4)],
            ),
          ),
        ),
      ),
    ];
  }

  Widget _piece(BuildContext context, int i, Offset at, double long) {
    final e = widget.state.now.pieces[i];
    final p = context.yf;
    final on = widget.piece == i;
    final said = widget.state.films[e.film];
    return Semantics(
      button: true,
      selected: on,
      label: YfWords.of('Piece ${i + 1}, ${long.toStringAsFixed(1)} seconds'),
      onTap: () => widget.onPiece(on ? null : i),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => widget.onPiece(on ? null : i),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: CustomPaint(
            painter: PiecePainter(
              piece: e,
              look: widget.state.settled.pieces.where((o) => o.id == e.id).firstOrNull?.recipe ?? widget.state.base,
              strip: widget.strip,
              ratio: said == null ? 1 : said.wide / said.high,
              ground: p.raised,
              left: at.dx,
              screen: at.dy,
              sounds: widget.sounds && (said?.sound ?? false) && !e.mute,
              wave: Paper.white,
            ),
            foregroundPainter: _Badge(
              text: [
                if (e.back) 'back',
                if (e.ramp.isNotEmpty) 'ramp' else if (e.speed != 1) '${short(e.speed)}×',
                if (e.mute) 'mute',
              ].join('  '),
              on: on,
              ring: p.accent,
              style: YfType.small.copyWith(color: Paper.white),
            ),
          ),
        ),
      ),
    );
  }

  Widget _handle(BuildContext context, bool start, (double, double) ends, double wide) {
    final p = context.yf;
    final x = _x(start ? ends.$1 : ends.$2, wide);
    final narrow = (ends.$2 - ends.$1) * _scale < 60;
    if (x < -40 || x > wide + 40) return const SizedBox();
    // The visible part stands inside of its piece. The finger gets more room, outside when the piece is slim.
    final left = start ? (narrow ? x - 30 : x - 10) : (narrow ? x - 14 : x - 34);
    return Positioned(
      left: left,
      top: _ruler,
      width: 44,
      height: _pieces,
      child: Semantics(
        slider: true,
        label: YfWords.of(start ? 'Begin of the piece' : 'End of the piece'),
        value: YfWords.of(clock(start ? ends.$1 : ends.$2)),
        increasedValue: 'a little later',
        decreasedValue: 'a little earlier',
        onIncrease: () => _nudge(start, 0.1),
        onDecrease: () => _nudge(start, -0.1),
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: (_) {
              _fling.stop();
              widget.player.pause();
              HapticFeedback.selectionClick();
            },
            onHorizontalDragUpdate: (d) => _pull(start, d.delta.dx),
            onHorizontalDragEnd: (_) => _pulled(start),
            onHorizontalDragCancel: () => _anchor == null ? null : _pulled(start),
            child: Align(
              alignment: Alignment(((x + (start ? 0 : -14)) - left) / 30 * 2 - 1, 0),
              child: Container(
                width: 14,
                height: _pieces,
                decoration: BoxDecoration(
                  color: p.accent,
                  borderRadius: BorderRadius.horizontal(
                    left: Radius.circular(start ? 8 : 0),
                    right: Radius.circular(start ? 0 : 8),
                  ),
                ),
                child: Center(
                  child: Container(
                    width: 2.5,
                    height: 18,
                    decoration: BoxDecoration(color: p.onAccent, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _nudge(bool start, double by) {
    widget.onTrim(start, by);
    widget.onTrimmed(start);
  }

  /// All pieces as small squares, the held one under the finger.
  List<Widget> _carried(BuildContext context, double wide) {
    final pieces = widget.state.now.pieces;
    final order = [for (var i = 0; i < pieces.length; i++) i];
    order.insert(_drop, order.removeAt(_lifted!));
    final left = wide / 2 - pieces.length * _small / 2;
    Widget square(int i, double x, {required bool held}) => AnimatedPositioned(
      key: ValueKey(pieces[i].id),
      duration: held ? Duration.zero : pace(context, 180),
      curve: YfMotion.curve,
      left: x,
      top: _ruler + (held ? -4 : 4),
      width: _small - 4,
      height: _small - 4,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: held ? Border.all(color: context.yf.accent, width: 2) : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: CustomPaint(
            painter: PiecePainter(
              piece: pieces[i],
              look: pieces[i].recipe ?? widget.state.base,
              strip: widget.strip,
              ratio: 1,
              ground: context.yf.raised,
              left: 0,
              screen: wide,
              sounds: false,
              wave: Paper.white,
            ),
          ),
        ),
      ),
    );
    return [
      for (final (n, i) in order.indexed)
        if (i != _lifted) square(i, left + n * _small + 2, held: false),
      square(_lifted!, _finger - _small / 2 + 2, held: true),
    ];
  }
}

String short(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(v < 1 ? 2 : 1);

IconData joinIcon(JoinKind k, {bool end = false}) => switch (k) {
  JoinKind.cut => end ? Ph.square : Ph.lineVertical,
  JoinKind.fade => Ph.intersect,
  JoinKind.dip => Ph.moon,
  JoinKind.flash => Ph.sun,
  JoinKind.burn => Ph.fire,
  JoinKind.holes => Ph.circlesThree,
  JoinKind.flare => Ph.flame,
};

/// The pictures of one piece beside each other.
class PiecePainter extends CustomPainter {
  PiecePainter({
    required this.piece,
    required this.look,
    required this.strip,
    required this.ratio,
    required this.ground,
    required this.left,
    required this.screen,
    required this.sounds,
    required this.wave,
  }) : super(repaint: strip);
  final Piece piece;
  final Recipe look;
  final FilmStrip strip;
  final double ratio;
  final Color ground;

  /// Where the piece begins on the screen, and how wide that is. What is not seen is not made.
  final double left;
  final double screen;
  final bool sounds;
  final Color wave;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    final one = (size.height * ratio).clamp(size.height * 0.6, size.height * 1.8);
    // In steps of two, so that a line that is pulled wider asks for new pictures seldom.
    final n = pow(2, max(0, (log(size.width / one) / ln2).round())).toInt().clamp(1, 1024);
    final each = size.width / n;
    final times = rust.cutSteps(piece: piece.write(), steps: n);
    final first = max(0, (-left / each).floor()), last = min(n, ((screen - left) / each).ceil());
    final paint = Paint()..filterQuality = FilterQuality.medium;
    for (var i = first; i < last; i++) {
      final image = strip.ask(piece.film, _even(times[i], piece.to - piece.from, n), look);
      if (image == null) continue;
      final to = Rect.fromLTWH(i * each, 0, each + 0.5, size.height);
      canvas.drawImageRect(image, _middle(image, to.size), to, paint);
    }
    if (!sounds) return;
    final parts = (size.width / 3).floor().clamp(1, 1200);
    final v = strip.sound(piece.film, piece.from, piece.to, (parts / 16).ceil() * 16);
    if (v == null || v.isEmpty) return;
    canvas.drawRect(
      Rect.fromLTRB(0, size.height * 0.55, size.width, size.height),
      Paint()..color = Paper.black.withValues(alpha: 0.45),
    );
    _waves(canvas, piece.back ? Float32List.fromList(v.reversed.toList()) : v, size, wave, piece.volume);
  }

  /// Pictures of nearly the same time are one.
  double _even(double t, double long, int n) {
    final step = max(0.05, long / n / 2);
    return ((t / step).round() * step).clamp(piece.from, max(piece.from, piece.to - 0.01));
  }

  static Rect _middle(ui.Image image, Size to) {
    final fit = applyBoxFit(BoxFit.cover, Size(image.width.toDouble(), image.height.toDouble()), to).source;
    return Alignment.center.inscribe(fit, Offset.zero & Size(image.width.toDouble(), image.height.toDouble()));
  }

  static void _waves(Canvas canvas, Float32List v, Size size, Color ink, double loud) {
    final paint = Paint()
      ..color = ink.withValues(alpha: 0.85)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final step = size.width / v.length;
    for (var i = 0; i < v.length; i++) {
      final h = max(0.8, (v[i] * loud).clamp(0.0, 1.0) * size.height * 0.4);
      canvas.drawLine(Offset((i + 0.5) * step, size.height - 2 - h), Offset((i + 0.5) * step, size.height - 2), paint);
    }
  }

  @override
  bool shouldRepaint(PiecePainter old) =>
      !identical(old.piece.all, piece.all) ||
      !identical(old.look, look) ||
      old.left != left ||
      old.screen != screen ||
      old.sounds != sounds;
}

/// What is special about a piece, in few letters, and a ring around the chosen one.
class _Badge extends CustomPainter {
  const _Badge({required this.text, required this.on, required this.ring, required this.style});
  final String text;
  final bool on;
  final Color ring;
  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    if (on) {
      canvas.drawRRect(
        RRect.fromRectAndRadius((Offset.zero & size).deflate(1.25), const Radius.circular(7)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = ring,
      );
    }
    if (text.isEmpty || size.width < 40) return;
    final words = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '',
    )..layout(maxWidth: size.width - 26);
    final at = Offset(on ? 18 : 6, 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius((at & words.size).inflate(3), const Radius.circular(5)),
      Paint()..color = Paper.black.withValues(alpha: 0.55),
    );
    words
      ..paint(canvas, at)
      ..dispose();
  }

  @override
  bool shouldRepaint(_Badge old) => old.text != text || old.on != on;
}

class _Ruler extends CustomPainter {
  const _Ruler({required this.at, required this.scale, required this.long, required this.ink});
  final double at;
  final double scale;
  final double long;
  final Color ink;

  static const _steps = [0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0, 300.0];

  @override
  void paint(Canvas canvas, Size size) {
    final step = _steps.firstWhere((s) => s * scale >= 54, orElse: () => 600.0);
    final paint = Paint()
      ..color = ink.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    final first = max(0, ((at - size.width / 2 / scale) / step).floor());
    for (var i = first; i * step <= long + 1e-6; i++) {
      final x = size.width / 2 + (i * step - at) * scale;
      if (x > size.width) break;
      final t = i * step;
      final words = TextPainter(
        text: TextSpan(
          text: t >= 60
              ? '${t ~/ 60}:${(t % 60).round().toString().padLeft(2, '0')}'
              : t == t.roundToDouble()
              ? '${t.round()}'
              : t.toStringAsFixed(1),
          style: YfType.small.copyWith(color: ink),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.drawLine(Offset(x, size.height - 4), Offset(x, size.height - 1), paint);
      words
        ..paint(canvas, Offset(x - words.width / 2, size.height - 5 - words.height))
        ..dispose();
      canvas.drawCircle(Offset(x + step * scale / 2, size.height - 3), 0.8, paint);
    }
  }

  @override
  bool shouldRepaint(_Ruler old) => old.at != at || old.scale != scale || old.long != long;
}
