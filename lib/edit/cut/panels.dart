import 'dart:math';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/film/cut.dart';
import '../../core/look/extras.dart';
import '../../core/look/pieces.dart' show SwitchChip;
import '../../core/widgets/glass.dart';
import '../../core/widgets/rail.dart';
import '../tools/colour_tools.dart' show Hint;
import '../tools/knobs.dart';
import 'line.dart';

/// Changes a piece: what it is called in the history, and how.
typedef PieceTouch = void Function(String what, Piece Function(Piece) how);

String _seconds(double v) => '${v.toStringAsFixed(1)} s';

/// Buttons beside each other, on as many lines as they need.
class Buttons extends StatelessWidget {
  const Buttons(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(spacing: 8, runSpacing: 8, children: children),
  );
}

/// What can be done with the pieces themselves. Everything that a finger does on the line is here as a button too.
class PiecePanel extends StatelessWidget {
  const PiecePanel({
    super.key,
    required this.count,
    required this.piece,
    required this.onSplit,
    required this.onBegin,
    required this.onEnd,
    required this.onMove,
    required this.onTwice,
    required this.onAway,
    required this.onAdd,
  });
  final int count;
  final int piece;

  /// Null where the line stands too close to a border.
  final VoidCallback? onSplit;
  final VoidCallback? onBegin;
  final VoidCallback? onEnd;
  final ValueChanged<int> onMove;
  final VoidCallback onTwice;
  final VoidCallback? onAway;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Buttons([
        ToolButton(Ph.scissors, 'Split here', onTap: onSplit),
        ToolButton(Ph.caretLineLeft, 'Begin here', onTap: onBegin),
        ToolButton(Ph.caretLineRight, 'End here', onTap: onEnd),
        ToolButton(Ph.copy, 'Twice', onTap: onTwice),
        if (count > 1) ...[
          ToolButton(Ph.arrowLeft, 'Earlier', onTap: piece > 0 ? () => onMove(piece - 1) : null),
          ToolButton(Ph.arrowRight, 'Later', onTap: piece < count - 1 ? () => onMove(piece + 1) : null),
          ToolButton(Ph.trash, 'Take away', onTap: onAway),
        ],
        ToolButton(Ph.plus, 'Add a film', onTap: onAdd),
      ]),
      Hint(
        count > 1
            ? 'Pull the ends of a piece to make it shorter. Hold a piece to put it somewhere else.'
            : 'Tap the film, then pull its ends to make it shorter.',
      ),
    ],
  );
}

/// How fast, evenly or with a ramp, and which way round.
class SpeedPanel extends StatelessWidget {
  const SpeedPanel({super.key, required this.piece, required this.touch, required this.long, required this.sound});
  final Piece piece;
  final PieceTouch touch;

  /// Seconds that the piece is seen now.
  final double long;
  final bool sound;

  static const slowest = 0.1, fastest = 8.0;
  static double _to(double v) => log(v / slowest) / log(fastest / slowest);
  static double _of(double part) => slowest * pow(fastest / slowest, part).toDouble();
  static double _tidy(double v) => v >= 3 ? (v * 10).round() / 10 : (v * 20).round() / 20;

  static const ramps = <String, List<double>>{
    'Slow in the middle': [1.5, 1, 0.3, 1, 1.5],
    'Fast in the middle': [1, 2, 5, 2, 1],
    'Slower and slower': [2, 1.6, 1, 0.5, 0.25],
    'Faster and faster': [0.25, 0.5, 1, 2, 4],
  };

  static List<List<double>> _points(List<double> v) => [
    for (final (i, s) in v.indexed) [i / (v.length - 1), s],
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final ramp = piece.ramp;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfSegmented<bool>(
          values: const [false, true],
          labels: const ['Even', 'Ramp'],
          value: ramp.isNotEmpty,
          onChanged: (on) => touch(
            on ? 'Speed, ramp' : 'Speed',
            (e) => on ? e.put('ramp', _points(ramps.values.first)) : e.put('ramp', null),
          ),
        ),
        const SizedBox(height: 10),
        if (ramp.isEmpty)
          Rail(
            label: 'Speed',
            value: _to(piece.speed.clamp(slowest, fastest)),
            usual: _to(1),
            says: (v) => '${short(_tidy(_of(v)))}×',
            onChanged: (v) => touch('Speed', (e) => e.put('speed', _tidy(_of(v)).clamp(slowest, fastest))),
          )
        else ...[
          RampEditor(
            points: ramp,
            onChanged: (v) => touch(
              'Speed, ramp',
              (e) => e.put('ramp', [
                for (final (a, s) in v) [a, _tidy(s)],
              ]),
            ),
          ),
          Buttons([
            for (final r in ramps.entries)
              ToolButton(
                Ph.waveSine,
                r.key,
                on:
                    '${_points(r.value)}' ==
                    '${[
                      for (final (a, s) in ramp) [a, s],
                    ]}',
                onTap: () => touch('Speed, ramp', (e) => e.put('ramp', _points(r.value))),
              ),
          ]),
        ],
        Buttons([
          SwitchChip(
            'Backwards',
            on: piece.back,
            onTap: (on) => touch(on ? 'Backwards' : 'Forwards', (e) => e.put('back', on ? true : null)),
          ),
          if (sound)
            SwitchChip(
              'Voices stay as high as they are',
              on: piece.keepsVoice,
              onTap: (on) => touch('Voices', (e) => e.put('voice', on ? null : false)),
            ),
        ]),
        YfText('This piece takes ${_seconds(long)} now.', style: YfType.caption.copyWith(color: p.inkSoft)),
      ],
    );
  }
}

/// Speeds along a piece as a line with points that a finger moves up and down.
class RampEditor extends StatefulWidget {
  const RampEditor({super.key, required this.points, required this.onChanged});
  final List<(double, double)> points;
  final ValueChanged<List<(double, double)>> onChanged;

  @override
  State<RampEditor> createState() => _RampEditorState();
}

class _RampEditorState extends State<RampEditor> {
  int? _held;
  static const _high = 112.0;

  void _put(int i, double part) {
    final v = SpeedPanel._of(part.clamp(0.0, 1.0));
    widget.onChanged([for (final (n, o) in widget.points.indexed) n == i ? (o.$1, (v - 1).abs() < 0.06 ? 1 : v) : o]);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth;
      double x(double at) => 22 + at * (wide - 44);
      double y(double v) => 14 + (1 - SpeedPanel._to(v.clamp(SpeedPanel.slowest, SpeedPanel.fastest))) * (_high - 28);
      const names = ['At the begin', 'After a quarter', 'In the middle', 'After three quarters', 'At the end'];
      return SizedBox(
        height: _high,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onVerticalDragStart: (d) {
            final i = widget.points.indexed
                .reduce(
                  (a, b) => (x(a.$2.$1) - d.localPosition.dx).abs() < (x(b.$2.$1) - d.localPosition.dx).abs() ? a : b,
                )
                .$1;
            HapticFeedback.selectionClick();
            setState(() => _held = i);
          },
          onVerticalDragUpdate: (d) =>
              _held == null ? null : _put(_held!, 1 - (d.localPosition.dy - 14) / (_high - 28)),
          onVerticalDragEnd: (_) => setState(() => _held = null),
          child: CustomPaint(
            painter: _RampPainter(
              [for (final (a, v) in widget.points) Offset(x(a), y(v))],
              [for (final (_, v) in widget.points) '${short(v)}×'],
              held: _held,
              middle: y(1),
              ink: context.yf.ink,
              soft: context.yf.inkSoft,
              line: context.yf.accent,
              ground: context.yf.ink.withValues(alpha: 0.06),
            ),
            child: Stack(
              children: [
                for (final (i, (a, v)) in widget.points.indexed)
                  Positioned(
                    left: x(a) - 22,
                    top: 0,
                    width: 44,
                    height: _high,
                    child: Semantics(
                      slider: true,
                      label: YfWords.of(widget.points.length == names.length ? names[i] : 'Point ${i + 1}'),
                      value: YfWords.of('${short(v)} times'),
                      increasedValue: 'faster',
                      decreasedValue: 'slower',
                      onIncrease: () => _put(i, SpeedPanel._to(v) + 0.05),
                      onDecrease: () => _put(i, SpeedPanel._to(v) - 0.05),
                      child: const SizedBox.expand(),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _RampPainter extends CustomPainter {
  const _RampPainter(
    this.points,
    this.words, {
    required this.held,
    required this.middle,
    required this.ink,
    required this.soft,
    required this.line,
    required this.ground,
  });
  final List<Offset> points;
  final List<String> words;
  final int? held;
  final double middle;
  final Color ink;
  final Color soft;
  final Color line;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)), Paint()..color = ground)
      ..drawLine(
        Offset(10, middle),
        Offset(size.width - 10, middle),
        Paint()
          ..color = soft.withValues(alpha: 0.35)
          ..strokeWidth = 1,
      );
    final way = Path()..moveTo(0, points.first.dy);
    for (final o in points) {
      way.lineTo(o.dx, o.dy);
    }
    way.lineTo(size.width, points.last.dy);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)));
    canvas.drawPath(
      way,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..color = line,
    );
    canvas.restore();
    for (final (i, o) in points.indexed) {
      canvas
        ..drawCircle(o, i == held ? 11 : 8, Paint()..color = ink)
        ..drawCircle(o, 3, Paint()..color = line);
      final t = TextPainter(
        text: TextSpan(
          text: YfWords.say(words[i]),
          style: YfType.small.copyWith(color: i == held ? ink : soft),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final above = o.dy > 34;
      t
        ..paint(canvas, Offset(o.dx - t.width / 2, above ? o.dy - 14 - t.height : o.dy + 13))
        ..dispose();
    }
  }

  @override
  bool shouldRepaint(_RampPainter old) => '${old.points}' != '$points' || old.held != held;
}

/// Shapes of a film, by their names. 0 is as it was filmed.
const filmShapes = <String, double>{
  'As filmed': 0,
  '9:16': 9 / 16,
  '4:5': 4 / 5,
  '1:1': 1,
  '4:3': 4 / 3,
  '16:9': 16 / 9,
  'Cinema': 2.39,
};

/// The shape of the whole film, and where the picture lies in it: still, or moving from one place to another.
class ShapePanel extends StatelessWidget {
  const ShapePanel({
    super.key,
    required this.ratio,
    required this.piece,
    required this.end,
    required this.onShape,
    required this.onEnd,
    required this.touch,
    required this.onPlace,
  });

  /// What was chosen, 0 for as it was filmed.
  final double ratio;
  final Piece piece;

  /// The end of the movement is being set, not its begin.
  final bool end;
  final ValueChanged<double> onShape;
  final ValueChanged<bool> onEnd;
  final PieceTouch touch;

  /// Changes the place that is being set.
  final void Function(String what, String word, double to) onPlace;

  @override
  Widget build(BuildContext context) {
    final places = piece.places;
    final moves = places.length > 1;
    final now = places.isEmpty ? const <String, Object?>{} : (end && moves ? places.last : places.first);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final s in filmShapes.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _ShapeButton(
                    s.key,
                    s.value,
                    on: (ratio - s.value).abs() < 0.01,
                    onTap: () => onShape(s.value),
                  ),
                ),
            ],
          ),
        ),
        Buttons([
          SwitchChip(
            'Show all of the picture',
            on: piece.whole,
            onTap: (on) => touch(on ? 'All of the picture' : 'Picture fills', (e) => e.put('whole', on ? true : null)),
          ),
          ToolButton(
            Ph.arrowClockwise,
            'Turn right',
            wide: false,
            onTap: () =>
                touch('Turned', (e) => e.put('quarters', (e.quarters + 1) % 4 == 0 ? null : (e.quarters + 1) % 4)),
          ),
          ToolButton(
            Ph.flipHorizontal,
            'Mirror',
            wide: false,
            on: piece.mirror,
            onTap: () => touch('Mirrored', (e) => e.put('mirror', e.mirror ? null : true)),
          ),
        ]),
        if (!piece.whole) ...[
          YfSegmented<bool>(
            values: const [false, true],
            labels: const ['Stands still', 'Moves'],
            value: moves,
            onChanged: (on) => touch(on ? 'Movement' : 'No movement', (e) {
              final first = e.places.firstOrNull ?? const <String, Object?>{};
              if (!on) return e.put('places', first.isEmpty ? null : [first.with_('at', null)]);
              // Something to begin with: slowly closer.
              final size = first.number('size', 1);
              return e.put('places', [
                {...first, 'at': 0.0},
                {...first, 'at': 1.0, 'size': size * 0.7},
              ]);
            }),
          ),
          if (moves) ...[
            const SizedBox(height: 8),
            YfSegmented<bool>(
              values: const [false, true],
              labels: const ['At the begin', 'At the end'],
              value: end,
              onChanged: onEnd,
            ),
          ],
          Rail(
            label: 'Closer',
            value: 1 / now.number('size', 1) - 1,
            max: 4,
            says: (v) => '${short(double.parse((v + 1).toStringAsFixed(1)))}×',
            onChanged: (v) => onPlace('Closer', 'size', 1 / (v + 1)),
          ),
          Rail(
            label: 'Straighten',
            value: now.number('turn'),
            min: -45,
            max: 45,
            says: (v) => '${v.toStringAsFixed(1)}°',
            onChanged: (v) => onPlace('Straightened', 'turn', v),
          ),
          Rail(label: 'Across', value: now.number('x', 0.5), usual: 0.5, onChanged: (v) => onPlace('Moved', 'x', v)),
          Rail(label: 'Down', value: now.number('y', 0.5), usual: 0.5, onChanged: (v) => onPlace('Moved', 'y', v)),
          const Hint('Or move the picture with your finger. Two fingers bring it closer.'),
        ],
      ],
    );
  }
}

class _ShapeButton extends StatelessWidget {
  const _ShapeButton(this.name, this.ratio, {required this.on, required this.onTap});
  final String name;
  final double ratio;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final ink = on ? p.accentText : p.inkSoft;
    final r = ratio == 0 ? 1.0 : ratio;
    return Tap(
      label: name,
      selected: on,
      round: 12,
      tip: false,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 30,
              child: Center(
                child: ratio == 0
                    ? Icon(Ph.filmStrip, size: 24, color: ink)
                    : Container(
                        width: r >= 1 ? 26 : 26 * r,
                        height: r >= 1 ? 26 / r : 26,
                        decoration: BoxDecoration(
                          color: on ? p.accentSoft : null,
                          border: Border.all(color: ink, width: 1.8),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
              ),
            ),
            YfText(name, style: YfType.small.copyWith(color: ink)),
          ],
        ),
      ),
    );
  }
}

/// How one piece goes over into the next, or how the film begins and ends.
class JoinPanel extends StatelessWidget {
  const JoinPanel({
    super.key,
    required this.at,
    required this.count,
    required this.join,
    required this.onAt,
    required this.onChanged,
    required this.onAll,
  });

  /// 0 is the begin of the film, `count` its end.
  final int at;
  final int count;
  final Join join;
  final ValueChanged<int> onAt;
  final ValueChanged<Join> onChanged;
  final VoidCallback? onAll;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final rim = at == 0 || at == count;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: YfText(
                at == 0
                    ? 'How the film begins'
                    : (at == count ? 'How the film ends' : 'From piece $at to piece ${at + 1}'),
                style: YfType.strong.copyWith(color: p.ink),
              ),
            ),
            ToolButton(Ph.caretLeft, 'The join before', wide: false, onTap: at > 0 ? () => onAt(at - 1) : null),
            const SizedBox(width: 6),
            ToolButton(Ph.caretRight, 'The next join', wide: false, onTap: at < count ? () => onAt(at + 1) : null),
          ],
        ),
        const SizedBox(height: 4),
        Buttons([
          for (final k in JoinKind.values)
            // Light that holds two pictures together needs both of them.
            ToolButton(
              joinIcon(k, end: rim),
              rim && k == JoinKind.cut ? 'At once' : (rim && k == JoinKind.dip ? 'Black' : k.label),
              on: join.kind == k,
              onTap: () => onChanged((kind: k, long: join.long)),
            ),
        ]),
        if (join.kind != JoinKind.cut)
          Rail(
            label: 'How long',
            value: join.long,
            usual: 0.5,
            min: 0.1,
            max: 3,
            says: _seconds,
            onChanged: (v) => onChanged((kind: join.kind, long: (v * 20).round() / 20)),
          ),
        if (!rim && count > 2) Buttons([ToolButton(Ph.checks, 'The same between all pieces', onTap: onAll)]),
      ],
    );
  }
}

/// How loud a piece is.
class SoundPanel extends StatelessWidget {
  const SoundPanel({
    super.key,
    required this.piece,
    required this.has,
    required this.many,
    required this.touch,
    required this.onAll,
  });
  final Piece piece;

  /// The film of the piece has sound.
  final bool has;
  final bool many;
  final PieceTouch touch;
  final ValueChanged<bool>? onAll;

  @override
  Widget build(BuildContext context) {
    if (!has) return const Hint('This piece was filmed without sound.');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Rail(
          label: 'Volume',
          value: piece.mute ? 0 : piece.volume,
          usual: 1,
          max: 2,
          onChanged: (v) =>
              touch('Volume', (e) => e.put('mute', v == 0 ? true : null).put('volume', v == 0 ? 1.0 : tidy(v))),
        ),
        Buttons([
          SwitchChip(
            'Without sound',
            on: piece.mute,
            onTap: (on) => touch(on ? 'Without sound' : 'With sound', (e) => e.put('mute', on ? true : null)),
          ),
          if (many) SwitchChip('All pieces without sound', on: false, onTap: (_) => onAll?.call(true)),
        ]),
      ],
    );
  }
}

/// Music from own files.
class MusicPanel extends StatelessWidget {
  const MusicPanel({
    super.key,
    required this.music,
    required this.open,
    required this.at,
    required this.onOpen,
    required this.onAdd,
    required this.touch,
    required this.onAway,
  });
  final List<Tune> music;
  final int open;

  /// Where the line stands.
  final double at;
  final ValueChanged<int> onOpen;
  final VoidCallback onAdd;
  final void Function(String what, Tune Function(Tune) how) touch;
  final VoidCallback onAway;

  @override
  Widget build(BuildContext context) {
    final t = music.elementAtOrNull(open);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Buttons([
          for (final (i, m) in music.indexed) ToolButton(Ph.musicNotes, m.name, on: i == open, onTap: () => onOpen(i)),
          ToolButton(Ph.plus, 'Add music', onTap: onAdd),
        ]),
        if (t == null)
          const Hint('Music comes from your own files: MP3, WAV, FLAC or M4A. It begins where the line stands.')
        else ...[
          Rail(
            label: 'Volume',
            value: t.volume,
            usual: 1,
            max: 2,
            onChanged: (v) => touch('Music, volume', (e) => e.put('volume', tidy(v))),
          ),
          Rail(
            label: 'Comes softly',
            value: t.fadeIn,
            max: 8,
            says: _seconds,
            onChanged: (v) => touch('Music, begin', (e) => e.put('fade_in', tidy(v))),
          ),
          Rail(
            label: 'Goes softly',
            value: t.fadeOut,
            usual: 1,
            max: 8,
            says: _seconds,
            onChanged: (v) => touch('Music, end', (e) => e.put('fade_out', tidy(v))),
          ),
          Rail(
            label: 'Leave out at its begin',
            value: t.from,
            max: 120,
            says: clock,
            onChanged: (v) => touch('Music, part', (e) => e.put('from', (v * 10).round() / 10)),
          ),
          Buttons([
            ToolButton(
              Ph.caretLineLeft,
              'Begin here',
              onTap: () => touch('Music, begin', (e) => e.put('at', tidy(at))),
            ),
            ToolButton(
              Ph.caretLineRight,
              'End here',
              onTap: at > t.at + 0.2 ? () => touch('Music, end', (e) => e.put('long', tidy(at - e.at))) : null,
            ),
            if (t.long > 0)
              ToolButton(
                Ph.arrowsHorizontal,
                'To the end',
                onTap: () => touch('Music, end', (e) => e.put('long', null)),
              ),
            SwitchChip(
              'Again and again',
              on: t.again,
              onTap: (on) => touch('Music, again', (e) => e.put('again', on ? true : null)),
            ),
            ToolButton(Ph.trash, 'Take away', onTap: onAway),
          ]),
        ],
      ],
    );
  }
}
