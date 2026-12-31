import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/errors.dart';
import '../../core/keys.dart';
import '../../core/near/near.dart';
import '../../core/widgets/glass.dart';
import '../../core/words.dart';
import 'host.dart';
import 'viewer.dart';
import 'viewer_page.dart';

/// Two devices of one person: one is the camera, the other one its remote.
class RemotePage extends ConsumerStatefulWidget {
  const RemotePage({super.key, this.code});

  /// A code that was scanned already, with the camera of the system or on another page.
  final String? code;

  @override
  ConsumerState<RemotePage> createState() => _RemotePageState();
}

class _RemotePageState extends ConsumerState<RemotePage> {
  bool _types = false;
  late final RemoteViewer _viewer = ref.read(remoteViewerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _viewer;
    final code = NearCode.read(widget.code ?? '');
    if (code == null) return;
    _types = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_viewer.join(code)));
  }

  @override
  void dispose() {
    // A remote needs its page. A camera goes on without it.
    Future.microtask(_viewer.leave);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewer = ref.watch(remoteViewerProvider.select((s) => s.status));
    if (viewer == ViewerStatus.there || viewer == ViewerStatus.again) return const ViewerPage();
    final host = ref.watch(remoteHostProvider);
    final looking = viewer == ViewerStatus.looking;
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'Remote'.t,
        maxWidth: 560,
        children: [
          if (host.on)
            _Camera(host)
          else if (_types || looking)
            _Digits(looking: looking, onBack: () => setState(() => _types = false))
          else ...[
            YfText(
              'One device takes the photos, the other one shows the picture and shoots. Both need yfcm and the same Wi-Fi. Nothing goes to the internet.'
                  .t,
              style: YfType.body.copyWith(color: context.yf.inkSoft),
            ),
            YfCard.rows([
              YfRow(
                icon: Ph.camera,
                title: 'This is the camera'.t,
                detail: 'It shows a code for the other device.'.t,
                onTap: () => unawaited(ref.read(remoteHostProvider.notifier).open()),
              ),
              YfRow(
                icon: Ph.deviceMobileCamera,
                title: 'This is the remote'.t,
                detail: 'It shows the picture of the other device.'.t,
                onTap: () => setState(() => _types = true),
              ),
            ]),
            if (host.trouble case final t?) _Sorry(t),
          ],
        ],
      ),
    );
  }
}

/// While this device is the camera.
class _Camera extends ConsumerWidget {
  const _Camera(this.state);
  final HostState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final code = state.code;
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          if (code != null) ...[
            YfText(
              'Open Remote on the other device, then scan this or type the digits.'.t,
              textAlign: TextAlign.center,
              style: YfType.body.copyWith(color: p.ink),
            ),
            Center(child: NearCodeView(code)),
          ] else
            Semantics(
              liveRegion: true,
              child: Column(
                spacing: 12,
                children: [
                  const YfBadge(Ph.check, size: 64, filled: true),
                  YfText(
                    '{name} is connected.'.fill({'name': state.guest ?? ''}),
                    textAlign: TextAlign.center,
                    style: YfType.heading.copyWith(color: p.ink),
                  ),
                ],
              ),
            ),
          YfPrimaryButton(label: 'To the camera'.t, icon: Ph.camera, onTap: () => context.go('/')),
          YfQuietButton(label: 'Stop'.t, onTap: () => unawaited(ref.read(remoteHostProvider.notifier).close())),
          if (code != null)
            YfText(
              'It goes on waiting while you set up the picture.'.t,
              textAlign: TextAlign.center,
              style: YfType.caption.copyWith(color: p.inkSoft),
            ),
        ],
      ),
    );
  }
}

/// While this device looks for the camera.
class _Digits extends ConsumerWidget {
  const _Digits({required this.looking, required this.onBack});
  final bool looking;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final trouble = ref.watch(remoteViewerProvider.select((s) => s.trouble));
    final viewer = ref.read(remoteViewerProvider.notifier);
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          if (looking)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  spacing: 16,
                  children: [
                    const CircularProgressIndicator(),
                    YfText('Looking for the other device'.t, style: YfType.strong.copyWith(color: p.ink)),
                  ],
                ),
              ),
            )
          else ...[
            YfText(
              'Type the digits that the other device shows.'.t,
              textAlign: TextAlign.center,
              style: YfType.body.copyWith(color: p.ink),
            ),
            NearCodeField(onCode: (c) => unawaited(viewer.join(c))),
            if (trouble != null) _Sorry(trouble),
            YfQuietButton(label: 'Scan the code'.t, icon: Ph.qrCode, onTap: () => unawaited(context.push('/scan'))),
          ],
          YfQuietButton(
            label: (looking ? 'Stop' : 'Back').t,
            onTap: () {
              unawaited(viewer.leave());
              if (!looking) onBack();
            },
          ),
        ],
      ),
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
              child: YfText('${trouble.what.t} ${trouble.out.t}', style: YfType.body.copyWith(color: p.ink)),
            ),
          ],
        ),
      ),
    );
  }
}

/// On the page of the camera: this device is the camera of a remote, or waits for one.
class RemoteSign extends ConsumerWidget {
  const RemoteSign({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(remoteHostProvider);
    if (!s.on) return const SizedBox.shrink();
    final p = context.yf;
    final words = s.guest == null ? 'Waits for the remote'.t : 'Remote: {name}'.fill({'name': s.guest});
    return Glass(
      radius: 22,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 14),
          Icon(Ph.broadcast, size: 18, color: s.guest == null ? p.inkSoft : p.accentText),
          const SizedBox(width: 8),
          Flexible(
            child: Tap(
              label: words,
              tip: false,
              onTap: () => unawaited(context.push('/remote')),
              child: YfText(
                words,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: YfType.strong.copyWith(fontSize: 14, color: p.ink),
              ),
            ),
          ),
          Tap(
            label: 'End the remote'.t,
            onTap: () => unawaited(ref.read(remoteHostProvider.notifier).close()),
            child: Icon(Ph.x, size: 18, color: p.inkSoft),
          ),
        ],
      ),
    );
  }
}
