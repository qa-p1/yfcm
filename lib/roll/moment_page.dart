import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/film/plays.dart';
import '../core/keys.dart';
import '../core/paper.dart';
import '../core/shots.dart';
import '../core/widgets/film_view.dart';
import '../core/widgets/glass.dart';
import 'photo.dart';

/// Under a live photo: play its moment, or take another picture of it.
class MomentBar extends ConsumerWidget {
  const MomentBar(this.shot, {super.key});
  final Shot shot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(filmPlayProvider(shot.id).select((f) => f.now.on));
    final p_ = context.yf;
    Widget button(IconData icon, String words, String label, VoidCallback go) => Flexible(
      child: Tap(
        label: label,
        tip: false,
        onTap: go,
        child: Glass(
          radius: 22,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            height: 44,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Icon(icon, size: 18, color: p_.ink),
                Flexible(
                  child: YfText(
                    words,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.strong.copyWith(color: p_.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 8,
      children: [
        button(
          on ? PhFill.pause : Ph.target,
          'Live',
          on ? 'Stop the moment' : 'Play the moment',
          () => unawaited(
            on
                ? ref.read(filmPlayProvider(shot.id).notifier).stop()
                : ref.read(filmPlayProvider(shot.id).notifier).once(),
          ),
        ),
        button(
          Ph.filmStrip,
          'Other picture',
          'Choose another picture of the moment',
          () => unawaited(context.push('/moment/${shot.id}')),
        ),
      ],
    );
  }
}

/// The moment around a photo, slowly under a finger. Any picture of it can become the photo, and the first one stays.
class MomentPage extends ConsumerStatefulWidget {
  const MomentPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<MomentPage> createState() => _MomentPageState();
}

class _MomentPageState extends ConsumerState<MomentPage> {
  double? _at;
  bool _busy = false;

  FilmPlay get _play => ref.read(filmPlayProvider(widget.id).notifier);

  void _show(double seconds, double long) {
    // The very end has no picture any more.
    final to = seconds.clamp(0.0, long - 0.04);
    setState(() => _at = to);
    unawaited(_play.showAt(to));
  }

  /// Another file becomes the original of the shot. The first photo stays beside it.
  Future<void> _change(Shot shot, String name, Map<String, Object?> facts) async {
    final shots = ref.read(shotsProvider.notifier);
    final room = ref.read(darkroomProvider.notifier);
    await shots.change(
      shot.id,
      (s) => s.copyWith(
        original: name,
        saved: false,
        rest: {
          for (final e in s.rest.entries)
            if (e.key != 'first' && e.key != 'wide' && e.key != 'high') e.key: e.value,
          ...facts,
          'cooked': ((s.rest['cooked'] as num?) ?? 0) + 1,
        },
      ),
    );
    room.develop(shot.id);
    if (mounted) context.pop();
  }

  Future<void> _take(Shot shot, double at) async {
    if (_busy) return;
    setState(() => _busy = true);
    final plain = shot.rest['plain'] as String?;
    final name = 'frame-${(at * 1000).round()}.jpg';
    try {
      final film = plain == null ? shot.filmPath : p.join(shot.folder, plain);
      final to = p.join(shot.folder, name);
      if (!File(to).existsSync()) await ref.read(stillOfProvider)(film, at, to);
      await _change(shot, name, {
        'first': shot.rest['first'] ?? shot.original,
        'firstMoment': shot.rest['firstMoment'] ?? shot.moment,
        'moment': at,
      });
    } on Object catch (e) {
      final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.saveFailed, e).trouble;
      if (!mounted) return;
      setState(() => _busy = false);
      showYfToast(context, '${t.what} ${t.out}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final shot = ref.watch(shotsProvider.select((r) => r.where((s) => s.id == widget.id).firstOrNull));
    if (shot == null || shot.film == null) return const ColoredBox(color: Paper.black);
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: Builder(builder: (context) => _page(context, shot)),
    );
  }

  Widget _page(BuildContext context, Shot shot) {
    final c = context.yf;
    final now = ref.watch(filmPlayProvider(shot.id));
    final long = now.now.seconds > 0 ? now.now.seconds : shot.filmSeconds;
    final at = _at ?? shot.moment;
    final first = shot.rest['first'] as String?;
    final other = _at != null && (at - shot.moment).abs() > 0.02;
    return KeyBinds(
      autofocus: true,
      binds: {
        YfKey.nextOfBurst: (_) => _show(at + 1 / 30, long),
        YfKey.beforeOfBurst: (_) => _show(at - 1 / 30, long),
        if (other) YfKey.keepOfBurst: (_) => unawaited(_take(shot, at)),
        YfKey.backFromBurst: (_) => context.pop(),
      },
      child: Scaffold(
        backgroundColor: Paper.black,
        body: SafeArea(
          minimum: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            spacing: 12,
            children: [
              Row(
                children: [
                  GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: context.pop),
                  Expanded(
                    child: YfText(
                      'Choose the picture',
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: YfType.strong.copyWith(color: c.ink),
                    ),
                  ),
                  const SizedBox(width: 44),
                ],
              ),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: shot.ratio,
                    child: _at != null && now.player != null
                        ? now.player!.view
                        : SmallPhoto(shot, size: 720, fit: BoxFit.contain),
                  ),
                ),
              ),
              Glass(
                radius: 22,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Stack(
                  children: [
                    // The line is as wide as the page allows.
                    const SizedBox(width: double.infinity, height: 44),
                    // Where the photo is now.
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Align(
                          alignment: Alignment((shot.moment / (long <= 0 ? 1 : long)).clamp(0, 1) * 2 - 1, -0.7),
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: c.accentText, shape: BoxShape.circle),
                            child: const SizedBox.square(dimension: 6),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: FilmLine(
                        part: long <= 0 ? 0 : (at / long).clamp(0, 1),
                        says: (v) => '${(v * long).toStringAsFixed(1)} seconds',
                        onChanged: (v) => _show(v * long, long),
                      ),
                    ),
                  ],
                ),
              ),
              YfText(
                'A picture of the moment is smaller than the photo itself.',
                textAlign: TextAlign.center,
                style: YfType.caption.copyWith(color: c.inkSoft),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    YfPrimaryButton(
                      label: 'Make this the photo',
                      onTap: other && !_busy ? () => unawaited(_take(shot, at)) : null,
                    ),
                    if (first != null)
                      YfQuietButton(
                        label: 'Back to the first photo',
                        onTap: () =>
                            unawaited(_change(shot, first, {'moment': shot.rest['firstMoment'] ?? shot.moment})),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
