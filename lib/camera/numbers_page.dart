import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/capture/native.dart';
import '../core/log.dart';
import '../core/shooter.dart';

/// The hidden page: what the live picture costs on this device, what its camera can do, and the last lines of the log.
/// Holding the name of the camera in the top bar for two seconds opens it. Nothing here leaves the device by itself.
class NumbersPage extends ConsumerStatefulWidget {
  const NumbersPage({super.key});

  @override
  ConsumerState<NumbersPage> createState() => _NumbersPageState();
}

class _NumbersPageState extends ConsumerState<NumbersPage> {
  late final Timer _tick;
  int _frames = 0;
  double _perSecond = 0;
  double _memory = 0;
  double _mostMemory = 0;
  final _since = Stopwatch()..start();
  List<String> _facts = const [];
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_look()));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _look() async {
    final n = ref.read(shooterProvider).live?.numbers;
    var memory = 0.0;
    try {
      memory = await NativeCapture.memory();
    } on Object {
      // This system does not say.
    }
    if (!mounted) return;
    setState(() {
      if (n != null) {
        _perSecond = (n.frames - _frames).clamp(0, 1000) * 1000 / _since.elapsedMilliseconds.clamp(1, 100000);
        _frames = n.frames;
      }
      _since
        ..reset()
        ..start();
      _memory = memory;
      if (memory > _mostMemory) _mostMemory = memory;
    });
  }

  Future<void> _ask() async {
    setState(() => _asking = true);
    var facts = const ['This system does not say.'];
    try {
      facts = await NativeCapture.facts();
    } on Object {
      // Kept as above.
    }
    if (mounted) {
      setState(() {
        _facts = facts;
        _asking = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(shooterProvider);
    final n = s.live?.numbers;
    final rows = <(String, String)>[
      if (n != null) ...[
        ('Card', n.card),
        ('Live pictures', '${_perSecond.toStringAsFixed(1)} a second'),
        ('Time for one', '${n.meanMs.toStringAsFixed(1)} ms, longest ${n.worstMs.toStringAsFixed(1)} ms'),
        ('Left out', '${n.leftOut}, failed ${n.failed}'),
      ],
      ('Feed', '${s.capture.wide} × ${s.capture.high}, turned ${s.capture.quarters}, cut ${s.capture.cut}'),
      ('Light', 'ISO ${s.capture.iso?.round() ?? '?'}, ${s.capture.shutter?.toStringAsFixed(4) ?? '?'} s'),
      ('State', '${s.capture.status.name}${s.capture.hot ? ', warm' : ''}${s.capture.dark ? ', dark' : ''}'),
      if (_memory > 0) ('Memory', '${_memory.round()} MB, most ${_mostMemory.round()} MB'),
    ];
    final p = context.yf;
    final small = YfType.numberSmall.copyWith(color: p.ink);
    return YfPage(
      title: 'Numbers',
      children: [
        YfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (name, what) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: YfText('$name: $what', style: small),
                ),
            ],
          ),
        ),
        YfQuietButton(label: _asking ? 'Asking the camera' : 'What this camera can do', onTap: _asking ? null : _ask),
        if (_facts.isNotEmpty)
          YfQuietButton(
            label: 'Copy',
            onTap: () => unawaited(Clipboard.setData(ClipboardData(text: [..._facts, '', ...Log.lines].join('\n')))),
          ),
        for (final l in [..._facts, ...Log.lines.reversed]) YfText(l, style: small),
      ],
    );
  }
}
