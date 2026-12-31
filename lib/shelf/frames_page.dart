import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/live.dart';
import '../core/log.dart';
import '../core/look/extras.dart';
import '../core/look/frame_editor.dart';
import '../core/looks.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/widgets/glass.dart';

/// All frames, each around the live picture. The second page of the shelf: slivers for the sheet that it stands in.
class FramesPage extends ConsumerWidget {
  const FramesPage({super.key, this.scroll});

  /// The one of the sheet, so that pulling the list pulls the sheet.
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final c = ref.watch(chosenProvider);
    final live = ref.watch(shooterProvider.select((s) => s.live));
    final ratio = ref.watch(shooterProvider.select((s) => s.ratio));
    if (c == null) return const SizedBox();
    final all = Extras.of(ref.watch(settingsProvider));
    final now = all.on(c, Extra.frame);
    void put(Part? to) {
      HapticFeedback.selectionClick();
      final next = framed(now, to);
      final nothing = next.isEmpty;
      ref.remember(
        extrasSetting,
        all.put(Extra.frame, nothing ? (Usual.of(c, Extra.frame) == null ? null : Extra.without) : next).own,
      );
    }

    // Without a camera there is a calm card in place of the picture.
    Widget picture(BuildContext context) => live != null
        ? LiveView(live)
        : DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [p.accentSoft, p.accent.withValues(alpha: 0.7)],
              ),
            ),
          );
    final groups = <String>{for (final f in frameChoices) f.group};
    final columns = SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 150,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      mainAxisExtent: 156 + MediaQuery.textScalerOf(context).scale(18),
    );
    return CustomScrollView(
      controller: scroll,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverGrid(
            gridDelegate: columns,
            delegate: SliverChildListDelegate([
              FrameSample(
                name: 'No frame',
                part: null,
                selected: (now?['kind'] ?? 'none') == 'none',
                ratio: ratio,
                picture: picture,
                width: double.infinity,
                onTap: () => put(null),
              ),
              if (Usual.of(c, Extra.frame) case final its?)
                FrameSample(
                  name: 'Like ${c.name}',
                  part: its,
                  selected: !all.says(Extra.frame),
                  ratio: c.shape ?? ratio,
                  picture: picture,
                  own: ratio,
                  width: double.infinity,
                  onTap: () => ref.remember(extrasSetting, all.put(Extra.frame, null).own),
                ),
              Tap(
                label: 'A PNG of your own as a frame',
                round: 16,
                tip: false,
                selected: now?['kind'] == 'own',
                onTap: () => unawaited(_own(ref, now, all)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Ph.filePng, size: 34, color: p.ink),
                    const SizedBox(height: 8),
                    YfText('Your own', style: YfType.strong.copyWith(color: p.ink)),
                    YfText('A PNG with a hole', style: YfType.small.copyWith(color: p.inkSoft)),
                  ],
                ),
              ),
            ]),
          ),
        ),
        for (final g in groups) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            sliver: SliverToBoxAdapter(
              child: Semantics(
                header: true,
                child: YfText(g, style: YfType.title.copyWith(color: p.ink)),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid(
              gridDelegate: columns,
              delegate: SliverChildListDelegate([
                for (final f in frameChoices)
                  if (f.group == g)
                    FrameSample(
                      name: f.name,
                      part: f.part,
                      selected: all.says(Extra.frame) && sameFrame(now, f.part),
                      ratio: frameShapes[f.part['kind']] ?? ratio,
                      picture: picture,
                      own: ratio,
                      width: double.infinity,
                      onTap: () => put(f.part),
                    ),
              ]),
            ),
          ),
        ],
        SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
      ],
    );
  }

  Future<void> _own(WidgetRef ref, Part? now, Extras all) async {
    try {
      final f = await ownFrame(ref);
      if (f != null) ref.remember(extrasSetting, all.put(Extra.frame, framed(now, f)).own);
    } on Object catch (e) {
      Log.say('own frame', e);
    }
  }
}
