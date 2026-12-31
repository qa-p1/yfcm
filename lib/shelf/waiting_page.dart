import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/darkroom.dart';
import '../core/shots.dart';
import '../core/waiting.dart';
import '../core/widgets/glass.dart';

/// Photos that wait to be shown: how full the roll is, or when they come. Every wait can be ended here.
class WaitingPage extends ConsumerStatefulWidget {
  const WaitingPage({super.key});

  @override
  ConsumerState<WaitingPage> createState() => _WaitingPageState();
}

class _WaitingPageState extends ConsumerState<WaitingPage> {
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 20), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _now(List<Shot> which) async {
    unawaited(HapticFeedback.heavyImpact());
    final shots = ref.read(shotsProvider.notifier), room = ref.read(darkroomProvider.notifier);
    final first = which.first.id;
    await developNow(shots, which);
    which.map((s) => s.id).forEach(room.finish);
    if (mounted) context.pushReplacement('/roll/$first');
  }

  @override
  Widget build(BuildContext context) {
    final waits = ref.watch(waitsProvider), all = ref.watch(shotsProvider);
    final mine = [
      for (final s in all)
        if (waits.contains(s.id)) s,
    ];
    final others = ref.watch(rollProvider).firstOrNull;
    final now = DateTime.now();
    final films = <String, Wait>{
      for (final s in mine)
        if (Wait.read(s) case final w? when w.film != null) w.film!: w,
    };
    final times = <DateTime, int>{};
    for (final s in mine) {
      if (Wait.read(s)?.until case final u? when u.isAfter(now)) {
        final minute = DateTime(u.year, u.month, u.day, u.hour, u.minute);
        times[minute] = (times[minute] ?? 0) + 1;
      }
    }
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: Builder(
        builder: (context) {
          final p = context.yf;
          return Scaffold(
            backgroundColor: p.bg,
            body: BackdropGroup(
              child: SafeArea(
                minimum: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: GlassButton(
                            icon: Ph.caretLeft,
                            label: 'Back to the camera',
                            size: 44,
                            onTap: context.pop,
                          ),
                        ),
                        Expanded(
                          child: Center(
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: mine.isEmpty
                                    ? [YfText('Everything is developed.', style: YfType.display.copyWith(color: p.ink))]
                                    : [
                                        for (final f in films.entries)
                                          if (onFilm(all, f.key) < f.value.of)
                                            _Film(on: onFilm(all, f.key), of: f.value.of),
                                        for (final t
                                            in (times.entries.toList()..sort((a, b) => a.key.compareTo(b.key))).take(4))
                                          Padding(
                                            padding: const EdgeInsets.only(bottom: 14),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                YfText(
                                                  t.value == 1 ? 'One photo comes' : '${t.value} photos come',
                                                  style: YfType.title.copyWith(color: p.inkSoft),
                                                ),
                                                YfText(
                                                  dueWords(t.key, now),
                                                  style: YfType.display.copyWith(color: p.ink),
                                                ),
                                              ],
                                            ),
                                          ),
                                        const SizedBox(height: 10),
                                        YfText(
                                          'Each photo is safe on this device already. Only the showing waits.',
                                          style: YfType.body.copyWith(color: p.inkSoft),
                                        ),
                                      ],
                              ),
                            ),
                          ),
                        ),
                        if (mine.isNotEmpty)
                          YfPrimaryButton(
                            label: 'Develop now',
                            trailing: '${mine.length}',
                            onTap: () => unawaited(_now(mine)),
                          ),
                        if (others != null) ...[
                          const SizedBox(height: 10),
                          YfQuietButton(
                            label: 'See the other photos',
                            onPage: true,
                            onTap: () => context.pushReplacement('/roll/${others.id}'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A roll of film: each shot is a frame that has seen light.
class _Film extends StatelessWidget {
  const _Film({required this.on, required this.of});
  final int on;
  final int of;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Semantics(
      label: YfWords.of('Roll of film, $on of $of'),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              YfText('$on', style: YfType.big.copyWith(color: p.ink)),
              const SizedBox(width: 8),
              YfText('of $of', style: YfType.heading.copyWith(color: p.inkSoft)),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, box) {
              const rows = 12;
              final n = (of / rows).ceil(), one = box.maxWidth / 6;
              return CustomPaint(
                size: Size(box.maxWidth, (one * 0.94 + 8) * n * 2 - 8),
                painter: _Strip(on: on, of: of, film: p.raised, light: p.accent, dark: p.bg, line: p.line),
              );
            },
          ),
          const SizedBox(height: 18),
        ],
      ),
    );
  }
}

class _Strip extends CustomPainter {
  const _Strip({
    required this.on,
    required this.of,
    required this.film,
    required this.light,
    required this.dark,
    required this.line,
  });
  final int on;
  final int of;
  final Color film;
  final Color light;
  final Color dark;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    const across = 6;
    final one = size.width / across, high = one * 0.94;
    for (var row = 0; row * across < of; row++) {
      final top = row * (high + 8);
      canvas.drawRRect(
        RRect.fromLTRBR(0, top, size.width, top + high, const Radius.circular(4)),
        Paint()..color = film,
      );
      // Eight holes for each picture, as film has them.
      final hole = Paint()..color = dark;
      final pitch = one / 8;
      for (var i = 0; i < across * 8; i++) {
        for (final y in [top + high * 0.04, top + high * 0.87]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(i * pitch + pitch * 0.25, y, pitch * 0.5, high * 0.09),
              Radius.circular(pitch * 0.12),
            ),
            hole,
          );
        }
      }
      for (var i = 0; i < across; i++) {
        final n = row * across + i;
        final r = RRect.fromRectAndRadius(
          Rect.fromLTWH(i * one + one * 0.05, top + high * 0.18, one * 0.9, high * 0.64),
          const Radius.circular(2),
        );
        if (n < on) {
          // What is on it cannot be seen yet, only that there was light, each time in another place.
          final d = Random(n);
          canvas.drawRRect(
            r,
            Paint()
              ..shader = RadialGradient(
                center: Alignment(d.nextDouble() * 1.4 - 0.7, d.nextDouble() * 1.4 - 0.7),
                radius: 0.7 + d.nextDouble() * 0.6,
                colors: [light.withValues(alpha: 0.85), light.withValues(alpha: 0.28)],
              ).createShader(r.outerRect),
          );
        } else {
          canvas
            ..drawRRect(r, Paint()..color = dark.withValues(alpha: 0.5))
            ..drawRRect(
              r,
              Paint()
                ..color = line
                ..style = PaintingStyle.stroke
                ..strokeWidth = 0.8,
            );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Strip old) => old.on != on || old.of != of;
}
