import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/darkroom.dart';
import '../../core/errand.dart';
import '../../core/errors.dart';
import '../../core/log.dart';
import '../../core/paper.dart';
import '../../core/shots.dart';
import '../../core/words.dart';

/// The code of the system for these errands: `OutsideActivity.kt`.
const errandDoor = MethodChannel('yfcm/around');

/// Stands around the pages of an errand. Another app gets to see its photo as soon as it was taken.
class ErrandGuard extends ConsumerWidget {
  const ErrandGuard({super.key, required this.router, required this.child});
  final GoRouter router;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(errandProvider) == Errand.photo) {
      ref.listen(shotsProvider.select((s) => s.length), (before, now) {
        if (now <= (before ?? 0)) return;
        while (router.canPop()) {
          router.pop();
        }
        unawaited(router.push('/since'));
      });
    }
    return child;
  }
}

/// Always dark, like the page of the camera that it belongs to.
class _Dark extends StatelessWidget {
  const _Dark({required this.builder});
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => Theme(
    data: yfTheme(YfBrand.yfcm.dark),
    child: AnnotatedRegion(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Paper.black,
        body: SafeArea(child: Builder(builder: builder)),
      ),
    ),
  );
}

/// The photos of this errand and no others.
class SincePage extends ConsumerStatefulWidget {
  const SincePage({super.key});

  @override
  ConsumerState<SincePage> createState() => _SincePageState();
}

class _SincePageState extends ConsumerState<SincePage> {
  final _pages = PageController();
  var _at = 0;
  var _busy = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Gives the finished photo to the app that asked. The system closes yfcm after that.
  Future<void> _answer(Shot s) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await ref.read(darkroomProvider.notifier).finished(s);
      await errandDoor.invokeMethod<void>('answer', file.path);
    } on Object catch (e) {
      Log.say('answer', e);
      if (!mounted) return;
      showYfToast(context, (e is YfTrouble ? e.trouble : Trouble.saveFailed).what);
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Dark(
    builder: (context) {
      final p = context.yf, photo = ref.watch(errandProvider) == Errand.photo;
      final shots = ref.watch(rollProvider);
      final now = shots.elementAtOrNull(_at.clamp(0, shots.isEmpty ? 0 : shots.length - 1));
      return Column(
        children: [
          SizedBox(
            height: 56,
            child: Row(
              children: [
                const SizedBox(width: 6),
                YfIconButton(icon: Ph.arrowLeft, label: 'Back to the camera'.t, onTap: context.pop, iconColor: p.ink),
                Expanded(
                  child: YfText(
                    photo
                        ? 'For the other app'.t
                        : several(shots.length, 'One photo since you came here', '{n} photos since you came here'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.small.copyWith(color: p.inkSoft),
                  ),
                ),
                YfIconButton(
                  icon: Ph.trash,
                  label: 'Delete'.t,
                  iconColor: p.ink,
                  onTap: now == null
                      ? null
                      : () => unawaited(
                          ref.read(shotsProvider.notifier).change(now.id, (s) => s.copyWith(gone: DateTime.now)),
                        ),
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
          Expanded(
            child: shots.isEmpty
                ? Center(
                    child: YfText('No photos yet'.t, style: YfType.body.copyWith(color: p.inkSoft)),
                  )
                : PageView.builder(
                    controller: _pages,
                    itemCount: shots.length,
                    onPageChanged: (i) => setState(() => _at = i),
                    itemBuilder: (_, i) => _Photo(shots[i]),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: photo
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      YfPrimaryButton(
                        label: 'Use this photo'.t,
                        busy: _busy,
                        onTap: now == null || _busy ? null : () => unawaited(_answer(now)),
                      ),
                      const SizedBox(height: 8),
                      YfQuietButton(label: 'Another one'.t, onTap: _busy ? null : context.pop),
                    ],
                  )
                : YfQuietButton(label: 'Unlock for all photos'.t, icon: Ph.lock, onTap: () => unawaited(unlock())),
          ),
        ],
      );
    },
  );
}

class _Photo extends StatelessWidget {
  const _Photo(this.shot);
  final Shot shot;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: YfWords.of('Photo with {name}'.fill({'name': shot.camera})),
    child: shot.seen == 0
        ? Center(child: CircularProgressIndicator(color: context.yf.inkSoft))
        : InteractiveViewer(
            maxScale: 6,
            child: Center(
              child: Image.file(
                File(shot.viewPath),
                key: ValueKey('${shot.id}-${shot.seen}'),
                fit: BoxFit.contain,
                // Quicker than the whole photo, and sharp enough to look at.
                cacheWidth: (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context) * 1.5).round(),
                gaplessPlayback: true,
                excludeFromSemantics: true,
                frameBuilder: (context, child, frame, atOnce) => atOnce || frame != null
                    ? child
                    : Center(child: CircularProgressIndicator(color: context.yf.inkSoft)),
                errorBuilder: (_, _, _) => const SizedBox(),
              ),
            ),
          ),
  );
}

/// Asks for the face, the finger or the code. After that the system opens yfcm as usual.
Future<void> unlock() async {
  try {
    await errandDoor.invokeMethod<void>('unlock');
  } on Object catch (e) {
    Log.say('unlock', e);
  }
}

/// What an errand does not open.
class ClosedPage extends ConsumerStatefulWidget {
  const ClosedPage({super.key});

  @override
  ConsumerState<ClosedPage> createState() => _ClosedPageState();
}

class _ClosedPageState extends ConsumerState<ClosedPage> {
  late final bool _locked = ref.read(errandProvider) == Errand.locked;

  @override
  void initState() {
    super.initState();
    if (_locked) unawaited(unlock());
  }

  @override
  Widget build(BuildContext context) => _Dark(
    builder: (context) => Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_locked ? Ph.lock : Ph.camera, size: 40, color: context.yf.inkSoft),
              const SizedBox(height: 16),
              YfText(
                _locked ? 'Unlock your phone for this'.t : 'Another app is waiting for a photo'.t,
                textAlign: TextAlign.center,
                style: YfType.heading.copyWith(color: context.yf.ink),
              ),
              const SizedBox(height: 8),
              YfText(
                _locked
                    ? 'While it is locked, only the camera and the photos you take now are here.'.t
                    : 'Open yfcm itself for everything else.'.t,
                textAlign: TextAlign.center,
                style: YfType.body.copyWith(color: context.yf.inkSoft),
              ),
              const SizedBox(height: 24),
              if (_locked) ...[
                YfPrimaryButton(label: 'Unlock'.t, onTap: () => unawaited(unlock())),
                const SizedBox(height: 8),
              ],
              YfQuietButton(
                label: 'Back to the camera'.t,
                onTap: () => context.canPop() ? context.pop() : context.go('/'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
