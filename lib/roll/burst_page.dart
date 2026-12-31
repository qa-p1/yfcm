import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/burst.dart';
import '../core/bridge/api/photo.dart' as rust;
import '../core/darkroom.dart';
import '../core/files/places.dart';
import '../core/keys.dart';
import '../core/log.dart';
import '../core/paper.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';

/// One photo of a burst with the look of the shot, made when somebody looks at it.
final burstViewProvider = FutureProvider.autoDispose.family<File?, (String, String)>((ref, key) async {
  final (id, name) = key;
  final shot = ref.read(shotsProvider).where((s) => s.id == id).firstOrNull;
  if (shot == null) return null;
  final to = File(
    p.join(ref.read(placesProvider).cache.path, 'burst', '$id-${shot.camera}-${p.basenameWithoutExtension(name)}.jpg'),
  );
  if (to.existsSync()) return to;
  // Somebody who runs through all of them wants none of those on the way.
  await Future<void>.delayed(const Duration(milliseconds: 120));
  if (!ref.mounted) return null;
  try {
    await to.parent.create(recursive: true);
    final one = shot.copyWith(original: name);
    await rust.develop(d: developOf(one, await shot.recipe(), longest: 1200), to: '${to.path}.part', quality: 88);
    return await File('${to.path}.part').rename(to.path);
  } on Object catch (e) {
    Log.say('burst', e);
    return null;
  }
});

/// Says on a photo of the roll that there are more of the same moment, and opens them.
class BurstBadge extends StatelessWidget {
  const BurstBadge(this.shot, {super.key});
  final Shot shot;

  @override
  Widget build(BuildContext context) => Tap(
    label: 'Choose out of ${shot.burst.length} photos',
    tip: false,
    onTap: () => unawaited(context.push('/burst/${shot.id}')),
    child: Glass(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SizedBox(
        height: 44,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Icon(Ph.stack, size: 18, color: context.yf.ink),
            Flexible(
              child: YfText(
                '${shot.burst.length} photos of this moment',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: YfType.strong.copyWith(color: context.yf.ink),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// All photos of a burst: one is large, the others stand in a row below it, and those that are chosen become photos of
/// their own.
class BurstPage extends ConsumerStatefulWidget {
  const BurstPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<BurstPage> createState() => _BurstPageState();
}

class _BurstPageState extends ConsumerState<BurstPage> {
  late final PageController _pages;
  late final ScrollController _row;
  late int _at;
  final _chosen = <String>{};
  bool _busy = false;

  static const _cell = 48.0;

  @override
  void initState() {
    super.initState();
    final s = _shot;
    final first = s == null || s.best.isEmpty ? 0 : s.burst.indexOf(s.best.first);
    _at = first < 0 ? 0 : first;
    _pages = PageController(initialPage: _at);
    _row = ScrollController(initialScrollOffset: _at * _cell);
  }

  @override
  void dispose() {
    _pages.dispose();
    _row.dispose();
    super.dispose();
  }

  Shot? get _shot => ref.read(shotsProvider).where((s) => s.id == widget.id).firstOrNull;

  void _go(int to, int count) {
    if (to < 0 || to >= count) return;
    unawaited(_pages.animateToPage(to, duration: pace(context, 200), curve: YfMotion.curve));
  }

  void _seen(int i) {
    setState(() => _at = i);
    unawaited(_row.animateTo(i * _cell, duration: pace(context, 200), curve: YfMotion.curve));
  }

  void _toggle(String name) {
    unawaited(HapticFeedback.selectionClick());
    setState(() => _chosen.contains(name) ? _chosen.remove(name) : _chosen.add(name));
  }

  Future<void> _keep(Shot shot) async {
    if (_chosen.isEmpty || _busy) return;
    final n = _chosen.length;
    final rest = await showYfSheet<bool>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: YfSpace.m,
        children: [
          YfText('Keep the others too?', style: YfType.title.copyWith(color: context.yf.ink)),
          YfText(
            'The other ${shot.burst.length - n} go into the bin for 30 days when you keep only these.',
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
          YfPrimaryButton(
            label: n == 1 ? 'Keep only this one' : 'Keep only these $n',
            onTap: () => Navigator.pop(context, false),
          ),
          YfQuietButton(label: 'Keep all', onTap: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (rest == null || !mounted) return;
    setState(() => _busy = true);
    final names = [
      for (final b in shot.burst)
        if (_chosen.contains(b)) b,
    ];
    final made = await ref.read(burstProvider.notifier).keep(shot, names, rest: rest);
    if (!mounted) return;
    // The roll shows what was kept, and not a photo that lies in the bin now.
    context.pop();
    if (made.isNotEmpty) context.pushReplacement('/roll/${made.first.id}');
  }

  @override
  Widget build(BuildContext context) {
    final shot = ref.watch(shotsProvider.select((r) => r.where((s) => s.id == widget.id).firstOrNull));
    if (shot == null || shot.burst.isEmpty) return const ColoredBox(color: Paper.black);
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: Builder(builder: (context) => _page(context, shot)),
    );
  }

  Widget _page(BuildContext context, Shot shot) {
    final p_ = context.yf;
    final names = shot.burst, now = names[_at.clamp(0, names.length - 1)];
    final on = _chosen.contains(now);
    return KeyBinds(
      autofocus: true,
      binds: {
        YfKey.nextOfBurst: (_) => _go(_at + 1, names.length),
        YfKey.beforeOfBurst: (_) => _go(_at - 1, names.length),
        YfKey.chooseOfBurst: (_) => _toggle(now),
        YfKey.keepOfBurst: (_) => unawaited(_keep(shot)),
        YfKey.backFromBurst: (_) => context.pop(),
      },
      child: Scaffold(
        backgroundColor: Paper.black,
        body: SafeArea(
          minimum: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            spacing: 12,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: context.pop),
                    Expanded(
                      child: Column(
                        children: [
                          YfText(
                            '${_at + 1} of ${names.length}',
                            maxLines: 1,
                            style: YfType.strong.copyWith(color: p_.ink),
                          ),
                          YfText(
                            shot.best.contains(now) ? 'Suggested' : 'Choose the ones to keep',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: YfType.caption.copyWith(color: shot.best.contains(now) ? p_.accentText : p_.inkSoft),
                          ),
                        ],
                      ),
                    ),
                    GlassButton(
                      icon: on ? PhFill.checkCircle : Ph.circle,
                      label: on ? 'Do not keep this one' : 'Keep this one',
                      size: 44,
                      on: on,
                      onTap: () => _toggle(now),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pages,
                  onPageChanged: _seen,
                  itemCount: names.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Semantics(
                      label: YfWords.of('Photo ${i + 1}'),
                      selected: _chosen.contains(names[i]),
                      onTap: () => _toggle(names[i]),
                      child: GestureDetector(
                        onTap: () => _toggle(names[i]),
                        child: Center(
                          child: AspectRatio(aspectRatio: shot.ratio, child: _One(shot, names[i])),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 66,
                child: LayoutBuilder(
                  builder: (context, box) => ListView.builder(
                    controller: _row,
                    scrollDirection: Axis.horizontal,
                    itemExtent: _cell,
                    padding: EdgeInsets.symmetric(horizontal: box.maxWidth / 2 - _cell / 2),
                    itemCount: names.length,
                    itemBuilder: (_, i) => _Small(
                      file: File(p.join(shot.folder, names[i])),
                      label: 'Photo ${i + 1}${shot.best.contains(names[i]) ? ', suggested' : ''}',
                      now: i == _at,
                      best: shot.best.contains(names[i]),
                      chosen: _chosen.contains(names[i]),
                      onTap: () => _pages.jumpToPage(i),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: YfPrimaryButton(
                    label: switch (_chosen.length) {
                      0 => 'Choose photos',
                      1 => 'Keep one photo',
                      final n => 'Keep $n photos',
                    },
                    onTap: _chosen.isEmpty || _busy ? null : () => unawaited(_keep(shot)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A photo with its look. Until that is made, it is seen as the camera took it.
class _One extends ConsumerWidget {
  const _One(this.shot, this.name);
  final Shot shot;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final made = ref.watch(burstViewProvider((shot.id, name))).value;
    final wide = (720 * MediaQuery.devicePixelRatioOf(context) / 2).round();
    return AnimatedSwitcher(
      duration: pace(context, 160),
      child: Image.file(
        made ?? File(p.join(shot.folder, name)),
        key: ValueKey(made?.path ?? name),
        cacheWidth: wide,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => Center(child: Icon(Ph.imageBroken, color: context.yf.inkFaint)),
      ),
    );
  }
}

class _Small extends StatelessWidget {
  const _Small({
    required this.file,
    required this.label,
    required this.now,
    required this.best,
    required this.chosen,
    required this.onTap,
  });
  final File file;
  final String label;
  final bool now;
  final bool best;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Semantics(
      button: true,
      selected: chosen,
      label: YfWords.of(label),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            Expanded(
              child: AnimatedPadding(
                duration: pace(context, 160),
                padding: EdgeInsets.symmetric(horizontal: now ? 1 : 3, vertical: now ? 0 : 5),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7),
                    border: chosen ? Border.all(color: p.accent, width: 2.5) : null,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: Image.file(
                      file,
                      cacheWidth: 120,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      errorBuilder: (_, _, _) => ColoredBox(color: p.raised),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 5),
            // A point under those that are suggested, as under the best of a row.
            SizedBox(
              height: 6,
              child: best
                  ? DecoratedBox(
                      decoration: BoxDecoration(color: p.accentText, shape: BoxShape.circle),
                      child: const SizedBox.square(dimension: 6),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
