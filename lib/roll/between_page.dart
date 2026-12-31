import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/errors.dart';
import '../core/keys.dart';
import '../core/near/near.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/widgets/shot_picker.dart';
import '../core/words_of_time.dart';
import 'between.dart';
import 'photo.dart';

/// Photos from one device to another one of the same person.
class BetweenPage extends ConsumerStatefulWidget {
  const BetweenPage({super.key, this.code});

  /// The code of the other device, when it was scanned already.
  final String? code;

  @override
  ConsumerState<BetweenPage> createState() => _BetweenPageState();
}

class _BetweenPageState extends ConsumerState<BetweenPage> {
  late final PhotoLine _line = ref.read(lineProvider.notifier);

  /// Scanned before the photos were chosen.
  late NearCode? _code = NearCode.read(widget.code ?? '');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _line.enter(this);
      _go();
    });
  }

  /// With photos and a code there is nothing left to ask.
  void _go() {
    final code = _code;
    if (code == null || !mounted || ref.read(lineProvider).chosen.isEmpty) return;
    _code = null;
    unawaited(_line.join(code));
  }

  @override
  void dispose() {
    final line = _line;
    Future.microtask(() => line.left(this));
    super.dispose();
  }

  Future<void> _choose() async {
    final shots = await pickShots(context, title: 'Which photos?', most: 500);
    if (shots.isEmpty || !mounted) return;
    _line.choose(shots);
    _go();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final s = ref.watch(lineProvider);
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'Between devices',
        maxWidth: 560,
        children: [
          switch (s.stage) {
            LineStage.still when s.chosen.isEmpty => _Choice(
              scanned: _code != null,
              onSend: () => unawaited(_choose()),
              onTake: () => unawaited(_line.wait()),
            ),
            LineStage.still => _Digits(
              s,
              onCode: (c) => unawaited(_line.join(c)),
              onScan: () {
                _line.scanning();
                unawaited(context.push('/scan'));
              },
              onBack: () => unawaited(_line.leave()),
            ),
            LineStage.looking => _Looking(onStop: () => unawaited(_line.leave())),
            LineStage.waiting => _Waiting(s),
            LineStage.moving => _Moving(s, onStop: () => unawaited(_line.leave())),
            LineStage.done => _Done(s, onMore: () => unawaited(_line.leave())),
          },
          if (s.trouble case final t?) _Sorry(t),
          if (s.arrived.isNotEmpty) _Arrived(s.arrived),
          YfText(
            'Closed for all others, only over your own network, and only while this page is open. '
            'Originals, looks, hearts, albums and places go along.',
            textAlign: TextAlign.center,
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.scanned, required this.onSend, required this.onTake});
  final bool scanned;
  final VoidCallback onSend;
  final VoidCallback onTake;

  @override
  Widget build(BuildContext context) => scanned
      ? YfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              YfText(
                'The code is read. Which photos shall go there?',
                style: YfType.body.copyWith(color: context.yf.ink),
              ),
              YfPrimaryButton(label: 'Choose photos', icon: Ph.images, onTap: onSend),
            ],
          ),
        )
      : YfCard.rows([
          YfRow(
            icon: Ph.downloadSimple,
            title: 'Photos come here',
            detail: 'This device shows a code for the other one.',
            onTap: onTake,
          ),
          YfRow(
            icon: Ph.paperPlaneTilt,
            title: 'Photos go from here',
            detail: 'Choose some, then type or scan the code of the other device.',
            onTap: onSend,
          ),
        ]);
}

class _Digits extends StatelessWidget {
  const _Digits(this.state, {required this.onCode, required this.onScan, required this.onBack});
  final LineState state;
  final ValueChanged<NearCode> onCode;
  final VoidCallback onScan;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final n = state.chosen.length;
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          YfText(n == 1 ? 'Send one photo' : 'Send $n photos', style: YfType.heading.copyWith(color: p.ink)),
          YfText(
            'On the other device open yfcm, Collections, Between devices, and let photos come. Then type its digits here.',
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          NearCodeField(onCode: onCode),
          YfQuietButton(label: 'Scan the code', icon: Ph.qrCode, onTap: onScan),
          YfQuietButton(label: 'Back', onTap: onBack),
        ],
      ),
    );
  }
}

class _Looking extends StatelessWidget {
  const _Looking({required this.onStop});
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) => YfCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        const SizedBox(height: 8),
        const Center(child: CircularProgressIndicator()),
        Semantics(
          liveRegion: true,
          child: YfText(
            'Looking for the other device',
            textAlign: TextAlign.center,
            style: YfType.strong.copyWith(color: context.yf.ink),
          ),
        ),
        YfQuietButton(label: 'Stop', onTap: onStop),
      ],
    ),
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.state);
  final LineState state;

  @override
  Widget build(BuildContext context) => YfCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        YfText(
          state.arrived.isEmpty
              ? 'On the other device choose photos, tap Share, then To another device. Scan this there, or type the digits.'
              : 'More can come with the same code.',
          textAlign: TextAlign.center,
          style: YfType.body.copyWith(color: context.yf.ink),
        ),
        if (state.code case final code?) Center(child: NearCodeView(code)),
      ],
    ),
  );
}

class _Moving extends StatelessWidget {
  const _Moving(this.state, {required this.onStop});
  final LineState state;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final s = state;
    final sends = s.of > 0;
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          YfText(
            sends ? 'To ${s.other}' : 'From ${s.other}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: YfType.heading.copyWith(color: p.ink),
          ),
          Semantics(
            liveRegion: true,
            child: YfText(
              sends ? '${s.at + 1} of ${s.of}' : '${counted(s.at, 'photo')} here',
              style: YfType.strong.copyWith(color: p.ink),
            ),
          ),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: sends ? (s.at + s.part) / s.of : s.part,
                minHeight: 6,
                color: p.accent,
                backgroundColor: p.line,
              ),
            ),
          ),
          YfQuietButton(label: 'Stop', onTap: onStop),
        ],
      ),
    );
  }
}

class _Done extends StatelessWidget {
  const _Done(this.state, {required this.onMore});
  final LineState state;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final s = state;
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          const SizedBox(height: 4),
          const Center(child: YfBadge(Ph.check, size: 64, filled: true)),
          Semantics(
            liveRegion: true,
            child: YfText(
              s.moved == 0 ? 'All of them were there already.' : '${counted(s.moved, 'photo')} arrived on ${s.other}.',
              textAlign: TextAlign.center,
              style: YfType.heading.copyWith(color: p.ink),
            ),
          ),
          if (s.had > 0 && s.moved > 0)
            YfText(
              '${s.had == 1 ? 'One was' : '${s.had} were'} there already.',
              textAlign: TextAlign.center,
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
          YfPrimaryButton(label: 'Done', onTap: () => context.pop()),
          YfQuietButton(label: 'Send others', onTap: onMore),
        ],
      ),
    );
  }
}

/// What came here in this visit.
class _Arrived extends ConsumerWidget {
  const _Arrived(this.ids);
  final List<String> ids;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = {for (final s in ref.watch(shotsProvider)) s.id: s};
    final shots = [for (final id in ids.reversed) ?all[id]];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        YfSection('Arrived', note: '${ids.length}'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final s in shots.take(24))
              Tap(
                label: '${s.spoken}, ${dayWords(s.taken)}',
                round: 12,
                tip: false,
                onTap: () => unawaited(context.push('/roll/${s.id}', extra: [for (final x in shots) x.id])),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox.square(dimension: 76, child: SmallPhoto(s, size: 76)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Sorry extends StatelessWidget {
  const _Sorry(this.trouble);
  final Trouble trouble;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: p.warnSoft, borderRadius: BorderRadius.circular(YfRadii.quiet)),
        child: Row(
          spacing: 12,
          children: [
            Icon(Ph.warningCircle, color: p.warn, size: 22),
            Expanded(
              child: YfText('${trouble.what} ${trouble.out}', style: YfType.body.copyWith(color: p.ink)),
            ),
          ],
        ),
      ),
    );
  }
}
