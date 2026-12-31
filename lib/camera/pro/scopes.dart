import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/bridge/api/scope.dart' as rust;
import '../../core/pro/by_hand.dart';
import '../../core/pro/scope.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';
import 'wheels.dart';

/// Where the loupe stands for a place that is looked at: in the upper middle, beside a chart, and away from a place that is
/// up there itself.
({(double, double) at, double round}) loupeFor((double, double) of, double ratio, {bool chart = false}) {
  final round = ratio > 1 ? 0.13 : 0.2;
  final x = chart ? round + 0.06 : 0.5, y = (round + 0.03) * ratio;
  final hidden = of.$2 < y * 2.1 && (of.$1 - x).abs() < round * 1.2;
  if (!hidden) return (at: (x, y), round: round);
  return (at: chart ? (1 - round - 0.03, y * 2.6) : (of.$1 < 0.5 ? 1 - round - 0.03 : round + 0.03, y), round: round);
}

/// What the engine draws over the live picture now. The loupe and the colour of sharp edges come with the wheel for the
/// focus.
final marksProvider = Provider<rust.MarksShape?>((ref) {
  final (:blown, :drowned, :bands, :edges, :always, :loupe, :chart) = ref.watch(
    settingsProvider.select(
      (s) => (
        blown: s.pick(blownSetting),
        drowned: s.pick(drownedSetting),
        bands: s.pick(bandsSetting),
        edges: s.pick(edgesSetting).toInt(),
        always: s.pick(edgesAlways),
        loupe: s.pick(loupeSetting),
        chart: s.pick(chartSetting) != 'off',
      ),
    ),
  );
  final focus =
      ref.watch(openWheelProvider) == WheelKind.focus &&
      ref.watch(settingsProvider.select((s) => s.pick(wheelsSetting)));
  final (at, ratio) = ref.watch(shooterProvider.select((s) => (s.at ?? (0.5, 0.5), s.ratio)));
  final shows = focus && loupe;
  final colour = focus || always ? edges : 0;
  if (!blown && !drowned && !bands && colour == 0 && !shows) return null;
  final l = loupeFor(at, ratio, chart: chart);
  return rust.MarksShape(
    blown: blown,
    drowned: drowned,
    bands: bands,
    edges: colour,
    fine: 0.45,
    loupe: !shows
        ? null
        : rust.LoupeShape(ofX: at.$1, ofY: at.$2, atX: l.at.$1, atY: l.at.$2, round: l.round, times: 4),
  );
});

/// Tells the engine about its marks. Tests listen here.
final markProvider = Provider<void Function(int live, rust.MarksShape? marks)>(
  (ref) =>
      (id, marks) => rust.liveMarks(id: id, marks: marks),
);

/// Everything of the scopes that lies on the live picture.
class ScopeLayer extends ConsumerStatefulWidget {
  const ScopeLayer({super.key});

  @override
  ConsumerState<ScopeLayer> createState() => _ScopeLayerState();
}

class _ScopeLayerState extends ConsumerState<ScopeLayer> {
  int? _live;
  rust.MarksShape? _told;

  void _tell(int? live, rust.MarksShape? marks) {
    if (live == null || (live == _live && marks == _told)) return;
    // Nothing was drawn and nothing is wanted.
    if (_live == null && marks == null) return;
    _live = live;
    _told = marks;
    ref.read(markProvider)(live, marks);
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(shooterProvider.select((s) => s.live?.id));
    final marks = ref.watch(marksProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tell(live, marks);
    });
    final chart = ref.setting(chartSetting);
    final runs = ref.watch(shooterProvider.select((s) => s.capture.runs));
    if (!runs) return const SizedBox();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          children: [
            if (marks?.loupe case final l?) Positioned.fill(child: CustomPaint(painter: _LoupeRim(l))),
            if (marks?.bands ?? false) const Positioned(left: 10, bottom: 90, child: _Bands()),
            if (chart != 'off')
              Positioned(
                right: 10,
                top: 10,
                width: min(156, box.maxWidth * 0.46),
                child: _Chart(kind: chart),
              ),
          ],
        ),
      ),
    );
  }
}

/// The ring of the loupe, and a small cross where it looks.
class _LoupeRim extends CustomPainter {
  const _LoupeRim(this.l);
  final rust.LoupeShape l;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(l.atX * size.width, l.atY * size.height), r = l.round * size.width;
    final of = Offset(l.ofX * size.width, l.ofY * size.height);
    final line = Paint()
      ..color = CameraColours.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas
      ..drawCircle(
        c,
        r,
        Paint()
          ..color = CameraColours.shade
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawCircle(c, r, line);
    if ((of - c).distance < r) return;
    for (final by in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
      canvas
        ..drawLine(
          of + by * 5,
          of + by * 13,
          Paint()
            ..color = CameraColours.shade
            ..strokeWidth = 4,
        )
        ..drawLine(of + by * 5, of + by * 13, line);
    }
  }

  @override
  bool shouldRepaint(_LoupeRim old) => old.l != l;
}

/// What the steps of light mean.
class _Bands extends StatelessWidget {
  const _Bands();

  @override
  Widget build(BuildContext context) => Semantics(
    label: YfWords.of(
      'Steps of light, from black at 0 to white at 100. 38 to 48 is middle grey, 48 to 60 is light skin.',
    ),
    child: Glass(
      radius: 12,
      padding: const EdgeInsets.all(6),
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (from, colour) in CameraColours.bands.reversed)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 14, height: 15, color: colour),
                  const SizedBox(width: 5),
                  YfText(
                    switch (from) {
                      0 => 'black',
                      38 => '38 grey',
                      48 => '48 skin',
                      98 => 'white',
                      _ => '$from',
                    },
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                    style: YfType.small.copyWith(fontSize: 10, height: 1.1, color: CameraColours.ink),
                  ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

String _part(double v) => v < 0.0005
    ? '0%'
    : v < 0.01
    ? '<1%'
    : '${(v * 100).round()}%';

class _Chart extends ConsumerWidget {
  const _Chart({required this.kind});
  final String kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(scopeProvider);
    final high = kind == 'colours' ? 84.0 : 64.0;
    final words = TextStyle(
      fontSize: MediaQuery.textScalerOf(context).scale(10).clamp(10, 13),
      height: 1.2,
      color: CameraColours.ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget end(String name, double part) {
      final much = part > 0.005;
      return YfText(
        '$name ${_part(part)}',
        textScaler: TextScaler.noScaling,
        style: words.copyWith(
          color: much ? CameraColours.lamp : CameraColours.inkSoft,
          fontWeight: much ? FontWeight.w700 : null,
        ),
      );
    }

    return Semantics(
      label: YfWords.of(switch (kind) {
        'wave' => 'Waveform',
        'colours' => 'Colour histogram',
        _ => 'Histogram',
      }),
      value: YfWords.of(now == null ? '' : '${_part(now.drowned)} black, ${_part(now.blown)} white'),
      excludeSemantics: true,
      child: Glass(
        radius: 14,
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: high,
              child: now == null
                  ? null
                  : CustomPaint(
                      painter: switch (kind) {
                        'wave' => WavePainter(now.wave),
                        'colours' => HistogramPainter([now.red, now.green, now.blue]),
                        _ => HistogramPainter([now.bright]),
                      },
                    ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: FittedBox(fit: BoxFit.scaleDown, child: end('black', now?.drowned ?? 0)),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: FittedBox(fit: BoxFit.scaleDown, child: end('white', now?.blown ?? 0)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Counts of light from black on the left to white on the right. Three of them stand under each other, each with its
/// letter, so that nobody has to tell their colours apart.
class HistogramPainter extends CustomPainter {
  const HistogramPainter(this.rows);
  final List<Uint32List> rows;

  /// How high each of 64 columns is, 0 to 1. One very common value must not press the others flat.
  static List<double> heights(Uint32List counts) {
    final all = [
      for (var i = 0; i < 64; i++) counts[i * 4] + counts[i * 4 + 1] + counts[i * 4 + 2] + counts[i * 4 + 3],
    ];
    final sorted = [...all]..sort();
    final top = max(sorted[59], 1) * 1.15;
    return [for (final v in all) sqrt((v / top).clamp(0.0, 1.0))];
  }

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 3.0;
    final high = (size.height - gap * (rows.length - 1)) / rows.length;
    final line = Paint()
      ..color = CameraColours.ink.withValues(alpha: 0.18)
      ..strokeWidth = 0.7;
    for (final (i, counts) in rows.indexed) {
      final top = i * (high + gap), low = top + high;
      for (var k = 0; k <= 4; k++) {
        canvas.drawLine(Offset(size.width * k / 4, top), Offset(size.width * k / 4, low), line);
      }
      final path = Path()..moveTo(0, low);
      final h = heights(counts);
      for (final (x, v) in h.indexed) {
        path
          ..lineTo(size.width * x / 64, low - v * high)
          ..lineTo(size.width * (x + 1) / 64, low - v * high);
      }
      path
        ..lineTo(size.width, low)
        ..close();
      final colour = rows.length == 1 ? CameraColours.ink : CameraColours.parts[i];
      canvas.drawPath(path, Paint()..color = colour.withValues(alpha: 0.88));
      if (rows.length == 1) continue;
      final p = TextPainter(
        text: TextSpan(
          text: const ['R', 'G', 'B'][i],
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: CameraColours.ink,
            shadows: [Shadow(color: CameraColours.ground, blurRadius: 3)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      p
        ..paint(canvas, Offset(2, top + 1))
        ..dispose();
    }
  }

  @override
  bool shouldRepaint(HistogramPainter old) => !identical(old.rows.first, rows.first);
}

/// How light the picture is from left to right: black below, white above.
class WavePainter extends CustomPainter {
  const WavePainter(this.counts);
  final Uint32List counts;

  static const across = 128;
  static const levels = 64;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = Size(size.width / across, size.height / levels);
    for (var k = 0; k <= 4; k++) {
      final y = size.height * k / 4;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()
          ..color = CameraColours.ink.withValues(alpha: 0.18)
          ..strokeWidth = 0.7,
      );
    }
    // Five strengths are enough for an eye, and quick to draw.
    final groups = List.generate(5, (_) => <double>[]);
    var most = 1;
    for (final v in counts) {
      if (v > most) most = v;
    }
    final top = log(most + 1);
    for (var i = 0; i < counts.length; i++) {
      if (counts[i] == 0) continue;
      final s = (log(counts[i] + 1) / top * 5).ceil().clamp(1, 5) - 1;
      groups[s]
        ..add((i % across + 0.5) * cell.width)
        ..add(size.height - (i ~/ across + 0.5) * cell.height);
    }
    for (final (i, g) in groups.indexed) {
      if (g.isEmpty) continue;
      canvas.drawRawPoints(
        PointMode.points,
        Float32List.fromList(g),
        Paint()
          ..color = CameraColours.ink.withValues(alpha: 0.18 + i * 0.19)
          ..strokeWidth = max(cell.width, cell.height) * 1.05,
      );
    }
  }

  @override
  bool shouldRepaint(WavePainter old) => !identical(old.counts, counts);
}

/// The scopes in the controls.
class ScopesPanel extends ConsumerWidget {
  const ScopesPanel({super.key});

  static const _charts = {'off': 'None', 'bright': 'Light', 'colours': 'Colours', 'wave': 'Waveform'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf, chart = ref.setting(chartSetting);
    Widget row(IconData icon, String title, String says, Setting<bool> s) => YfSwitchRow(
      icon: icon,
      title: title,
      detail: says,
      value: ref.setting(s),
      onChanged: (on) => ref.remember(s, on),
    );
    final focus = ref.watch(shooterProvider.select((s) => s.can.focus));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText('Chart on the picture', style: YfType.caption.copyWith(color: p.inkSoft)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final c in _charts.entries)
              ChoicePill(label: c.value, on: chart == c.key, onTap: () => ref.remember(chartSetting, c.key)),
          ],
        ),
        const SizedBox(height: 8),
        row(Ph.sun, 'Stripes on lost white', 'They lean to the right.', blownSetting),
        row(Ph.moon, 'Stripes on lost black', 'They lean to the left.', drownedSetting),
        row(Ph.stackSimple, 'Steps of light', 'The picture in ten steps, each lighter than the last.', bandsSetting),
        row(
          Ph.magnifyingGlass,
          'Colour on sharp edges',
          focus ? 'Also when the focus is automatic.' : 'Shows what is in focus.',
          edgesAlways,
        ),
      ],
    );
  }
}

/// One of several choices in a panel of the controls.
class ChoicePill extends StatelessWidget {
  const ChoicePill({super.key, required this.label, required this.on, required this.onTap, this.says});
  final String label;

  /// For screen readers, when the label alone says too little.
  final String? says;
  final bool on;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Tap(
      label: says ?? label,
      selected: on,
      round: 14,
      tip: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: pace(context, 160),
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: on ? p.accent : p.ink.withValues(alpha: 0.08),
        ),
        child: YfText(
          label,
          style: YfType.strong.copyWith(
            color: onTap == null
                ? p.inkFaint
                : on
                ? p.onAccent
                : p.ink,
          ),
        ),
      ),
    );
  }
}
