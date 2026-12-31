import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/capture/capture.dart';
import '../core/closet.dart';
import '../core/errors.dart';
import '../core/files/bring.dart';
import '../core/links.dart';
import '../core/log.dart';
import '../core/looks.dart';
import '../core/modes.dart';
import '../core/near/code.dart';
import '../core/settings.dart';
import '../core/shooter.dart';
import '../core/slots.dart';
import '../core/words.dart';

/// Follows the links of yfcm, from wherever they come. For the slot.
FollowLink followLink(Ref ref) => (router, said, {files = const []}) async {
  // A phone that stands at a party is locked to the booth. Nobody gets around that with a link.
  if (ref.read(partyProvider)) return true;
  final link = YfLink.read(said);
  if (link == null) return false;
  Log.say('link', link.to.name);

  String page() => router.routerDelegate.currentConfiguration.isEmpty
      ? '/'
      : router.routerDelegate.currentConfiguration.last.matchedLocation;
  void home() {
    while (router.canPop()) {
      router.pop();
    }
    if (page() != '/') router.go('/');
  }

  /// The camera page stays below, so that the way back is the same as ever.
  void open(String to) {
    if (page() == Uri.parse(to).path) return;
    if (page() != '/') home();
    unawaited(router.push(to));
  }

  Future<void> camera(String id) async {
    await ref.read(camerasProvider.future);
    if (ref.read(settingsProvider).pick(foundSetting).isNotEmpty) await ref.read(secretCamerasProvider.future);
    final c = ref.read(cameraByIdProvider)[id];
    if (c != null) {
      ref.read(chosenProvider.notifier).use(c);
    } else {
      _say(router, 'This link is for a camera that is not here.'.t);
    }
  }

  switch (link.to) {
    case LinkTo.camera:
      home();
      if (link.id.isNotEmpty) await camera(link.id);
    case LinkTo.shoot:
      home();
      if (link.words['camera'] case final id?) await camera(id);
      if (num.tryParse(link.words['timer'] ?? '') case final s? when const {0, 2, 3, 5, 10}.contains(s)) {
        ref.read(settingsProvider.notifier).set(timerSetting, s);
      }
      if (ref.read(modeProvider).id != photoMode.id) ref.read(modeProvider.notifier).use(photoMode);
      if (await _running(ref)) ref.read(shooterProvider.notifier).press();
    case LinkTo.film:
      home();
      final film = ref.read(modesHereProvider).where((m) => const {'video', 'film'}.contains(m.id)).firstOrNull;
      if (film == null) {
        _say(router, 'This device takes no films.'.t);
      } else {
        ref.read(modeProvider.notifier).use(film);
      }
    case LinkTo.roll:
      open(link.id.isEmpty ? '/roll' : '/roll/${Uri.encodeComponent(link.id)}');
    case LinkTo.steal:
      open(Uri(path: '/steal', queryParameters: files.isEmpty ? null : {'from': files.take(6).toList()}).toString());
    case LinkTo.develop:
      // From a shortcut: into the roll with that camera, and there it is.
      if (files.isEmpty) {
        open('/roll');
      } else if (await _bring(ref, router, files, link.words['camera'] ?? '') case final id?) {
        open('/roll/${Uri.encodeComponent(id)}');
      }
    case LinkTo.kept:
      // Taken while the phone was locked, by the small camera there.
      if (files.isNotEmpty) await _bring(ref, router, files, link.words['camera'] ?? '');
    case LinkTo.booth:
      open('/booth');
    case LinkTo.settings:
      open('/settings');
    case LinkTo.remote:
      open('/remote');
    case LinkTo.near:
      final code = NearCode.read(link.whole), to = ref.read(nearPagesProvider)[code?.purpose];
      if (to == null) return false;
      open(Uri(path: to, queryParameters: {'code': link.whole}).toString());
  }
  return true;
};

/// Brings photos into the roll with a camera, or with the one in use when that one is not here. The id of the last one.
Future<String?> _bring(Ref ref, GoRouter router, List<String> files, String camera) async {
  await ref.read(camerasProvider.future);
  final as = ref.read(cameraByIdProvider)[camera];
  String? last;
  Object? wrong;
  for (final f in files) {
    try {
      last = (await ref.read(bringProvider).photo(f, as: as)).id;
    } on Object catch (e) {
      Log.say('link', e);
      wrong = e;
    }
  }
  if (wrong != null) _say(router, (wrong is YfTrouble ? wrong.trouble : Trouble.openFailed).what);
  return last;
}

/// Waits until the live picture runs, at most as long as a slow start takes.
Future<bool> _running(Ref ref) async {
  final done = Completer<bool>();
  final sub = ref.listen(shooterProvider.select((s) => s.capture.status), (_, now) {
    if (now == CaptureStatus.running && !done.isCompleted) done.complete(true);
  });
  if (ref.read(shooterProvider).capture.runs && !done.isCompleted) done.complete(true);
  try {
    return await done.future.timeout(const Duration(seconds: 10), onTimeout: () => false);
  } finally {
    sub.close();
  }
}

void _say(GoRouter router, String what) {
  final context = router.routerDelegate.navigatorKey.currentContext;
  if (context != null && context.mounted) showYfToast(context, what);
}
