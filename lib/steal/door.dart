import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/files/import.dart';
import '../core/links.dart';
import 'receive.dart';

/// Stands around the whole app and takes what other apps hand over with "open in" or a link: photos, looks and links.
class HandedDoor extends ConsumerStatefulWidget {
  const HandedDoor({super.key, required this.router, required this.onPhotos, required this.child});
  final GoRouter router;

  /// Brings photos into the roll.
  final Future<void> Function(BuildContext context, WidgetRef ref, List<String> paths) onPhotos;
  final Widget child;

  @override
  ConsumerState<HandedDoor> createState() => _HandedDoorState();
}

class _HandedDoorState extends ConsumerState<HandedDoor> {
  Future<void> _take(List<String> all) async {
    // At the start the pages come a moment later.
    for (var i = 0; i < 40 && widget.router.routerDelegate.navigatorKey.currentContext == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    final context = widget.router.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final links = [
      for (final a in all)
        if (a.startsWith('yfcm:')) a,
    ];
    final files = [
      for (final a in all)
        if (!a.startsWith('yfcm:')) a,
    ];
    final looks = [
      for (final f in files)
        if (lookEndings.contains(p.extension(f).toLowerCase().replaceFirst('.', ''))) f,
    ];
    final photos = [
      for (final f in files)
        if (!looks.contains(f)) f,
    ];
    // Photos behind a link that wants them belong to it, and nobody has to say what to do with them.
    if (all.length > 1 && (YfLink.read(all.first)?.takesFiles ?? false)) {
      await ref.read(followLinkProvider)(widget.router, all.first, files: files);
      return;
    }
    for (final l in links) {
      if (await ref.read(followLinkProvider)(widget.router, l)) continue;
      final o = await ref.read(receiverProvider).fromText(l);
      if (!context.mounted) return;
      o == null ? showYfToast(context, 'This link holds no camera of yfcm.') : await receiveCamera(context, o);
      if (!context.mounted) return;
    }
    if (looks.isNotEmpty) await receiveFiles(context, looks);
    if (photos.isEmpty || !context.mounted) return;
    final what = await showYfSheet<String>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          YfText(
            photos.length == 1 ? 'A photo for yfcm' : '${photos.length} photos for yfcm',
            style: YfType.heading.copyWith(color: context.yf.ink),
          ),
          const SizedBox(height: 8),
          YfRow(
            icon: Ph.images,
            title: 'Bring into the roll',
            detail: 'To edit and develop with any camera',
            onTap: () => Navigator.pop(context, 'roll'),
          ),
          YfRow(
            icon: Ph.eyedropper,
            title: 'Steal the look',
            detail: 'And shoot with it live',
            onTap: () => Navigator.pop(context, 'steal'),
          ),
        ],
      ),
    );
    if (what == null || !context.mounted) return;
    if (what == 'steal') return unawaited(widget.router.push(stealPath(photos)));
    await widget.onPhotos(context, ref, photos);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(handedInProvider, (_, now) {
      if (now.value case final all? when all.isNotEmpty) unawaited(_take(all));
    });
    return widget.child;
  }
}

/// The page that steals, with photos that are there already.
String stealPath(List<String> photos) =>
    Uri(path: '/steal', queryParameters: {'from': photos.take(6).toList()}).toString();

/// Opens the page that steals with one picture. For the slot of a part of the screen.
Future<void> stealFrom(BuildContext context, String path) => context.push(stealPath([path]));

/// Takes a camera out of a link. For the slot of links.
Future<bool> openLookLink(BuildContext context, String link) async {
  final ref = ProviderScope.containerOf(context, listen: false);
  final o = await ref.read(receiverProvider).fromText(link);
  if (o == null || !context.mounted) return false;
  await receiveCamera(context, o);
  return true;
}

/// Opens a file that brings looks along. For the slot of files that are no photos.
Future<void> openLook(BuildContext context, String path) => receiveFiles(context, [path]);
