import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/errors.dart';
import '../core/log.dart';
import '../core/looks.dart';
import '../core/own_cameras.dart';
import '../core/settings.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'give.dart';
import 'receive.dart';

/// Lets the person choose files or a folder with looks. A test puts another one in.
typedef PickLooks = Future<List<String>> Function({required bool folder});
final pickLooksProvider = Provider<PickLooks>(
  (ref) => ({required folder}) async {
    if (folder) return [?await getDirectoryPath()];
    const kinds = XTypeGroup(
      label: 'Looks',
      extensions: lookEndings,
      // Nobody but yfcm knows these endings, so phones would show them grey.
      mimeTypes: ['*/*'],
      uniformTypeIdentifiers: ['public.data'],
    );
    return [
      for (final f in await openFiles(acceptedTypeGroups: const [kinds])) f.path,
    ];
  },
);

/// The cameras that the person stole, built or got. The third page of the shelf: slivers for the sheet that it stands in.
class YoursPage extends ConsumerWidget {
  const YoursPage({super.key, this.scroll});

  /// The one of the sheet, so that pulling the list pulls the sheet.
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(ownCamerasProvider);
    final p = context.yf;
    final chosen = ref.watch(chosenProvider)?.id;
    final words = MediaQuery.textScalerOf(context);
    return CustomScrollView(
      controller: scroll,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                YfPrimaryButton(
                  label: 'Steal a look from photos',
                  icon: Ph.eyedropper,
                  onTap: () => unawaited(context.push('/steal')),
                ),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: YfQuietButton(
                        label: 'Build one',
                        icon: Ph.wrench,
                        onPage: true,
                        onTap: () => unawaited(context.push('/build')),
                      ),
                    ),
                    Expanded(
                      child: YfQuietButton(
                        label: 'Bring in',
                        icon: Ph.downloadSimple,
                        onPage: true,
                        onTap: () => unawaited(_bring(context, ref)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (all.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.all(20),
              child: YfEmpty(
                icon: Ph.camera,
                title: 'Your own cameras',
                detail: 'Take the look of a photo you love, and it stands here as a camera, live like all others.',
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 200,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                mainAxisExtent: 122 + words.scale(38),
              ),
              itemCount: all.length,
              itemBuilder: (_, i) {
                final o = all[i], c = o.camera, on = o.id == chosen;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: Tap(
                        label: '${c.name}, ${c.note}',
                        selected: on,
                        round: 18,
                        tip: false,
                        onTap: () => ref.read(chosenProvider.notifier).use(c),
                        onHold: () => unawaited(_open(context, ref, o)),
                        child: AnimatedContainer(
                          duration: pace(context, 160),
                          padding: const EdgeInsets.fromLTRB(10, 12, 10, 8),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: on ? p.accent : p.line, width: on ? 2 : 1),
                          ),
                          child: Column(
                            children: [
                              Expanded(child: Center(child: ref.watch(bodyPictureProvider)(c, 112))),
                              const SizedBox(height: 6),
                              Text(
                                c.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: YfType.strong.copyWith(color: on ? p.accentText : p.ink),
                              ),
                              YfText(
                                on ? 'In use' : c.note,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: YfType.small.copyWith(color: p.inkSoft),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 2,
                      top: 2,
                      child: Tap(
                        label: 'More for ${c.name}',
                        onTap: () => unawaited(_open(context, ref, o)),
                        child: Icon(Ph.dotsThree, size: 22, color: p.inkSoft),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }

  Future<void> _bring(BuildContext context, WidgetRef ref) async {
    final now = ref.read(chosenProvider);
    final what = await showYfSheet<String>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          YfText('Bring a camera in', style: YfType.heading.copyWith(color: context.yf.ink)),
          const SizedBox(height: 8),
          for (final (icon, title, detail, word) in [
            (Ph.qrCode, 'Scan a code', 'From another phone, or a photo of it', 'scan'),
            (Ph.clipboardText, 'Paste a link', 'Copied from a message', 'paste'),
            (Ph.fileArrowDown, 'Open files', 'Cameras, .cube tables, or a ZIP full of them', 'files'),
            if (!Platform.isIOS && !Platform.isAndroid)
              (Ph.folderOpen, 'Open a folder', 'All .cube tables in it', 'folder'),
            if (now != null) (Ph.export, 'Colours of ${now.name} as .cube', 'For films and other programs', 'table'),
          ])
            YfRow(icon: icon, title: title, detail: detail, onTap: () => Navigator.pop(context, word)),
        ],
      ),
    );
    if (what == null || !context.mounted) return;
    switch (what) {
      case 'scan':
        await context.push('/scan');
      case 'paste':
        final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
        final o = await ref.read(receiverProvider).fromText(text);
        if (!context.mounted) return;
        o == null
            ? showYfToast(context, 'There is no camera of yfcm in the clipboard.')
            : await receiveCamera(context, o);
      case 'table':
        await giveTable(context, ref, now!);
      default:
        try {
          final paths = await ref.read(pickLooksProvider)(folder: what == 'folder');
          if (paths.isNotEmpty && context.mounted) await receiveFiles(context, paths);
        } on Object catch (e) {
          Log.say('looks', e);
          if (context.mounted) showYfToast(context, '${Trouble.openFailed.what} ${Trouble.openFailed.out}');
        }
    }
  }

  Future<void> _open(BuildContext context, WidgetRef ref, Own o) async {
    final hearts = ref.read(settingsProvider).pick(favourites);
    final loved = hearts.contains(o.id);
    final c = o.camera;
    final what = await showYfSheet<String>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: ref.read(bodyPictureProvider)(c, 176)),
          const SizedBox(height: 10),
          Text(
            c.name,
            textAlign: TextAlign.center,
            style: YfType.heading.copyWith(color: context.yf.ink),
          ),
          YfText(
            c.note,
            textAlign: TextAlign.center,
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
          const SizedBox(height: 12),
          for (final (icon, title, word) in [
            (Ph.wrench, 'Change it', 'change'),
            (loved ? PhFill.heart : Ph.heart, loved ? 'Take the heart away' : 'Give it a heart', 'heart'),
            (Ph.qrCode, 'Hand it on', 'give'),
            (Ph.fileArrowUp, 'Colours as a .cube table', 'table'),
            (Ph.copy, 'Make a copy', 'copy'),
            (Ph.trash, 'Delete', 'delete'),
          ])
            YfRow(icon: icon, title: title, onTap: () => Navigator.pop(context, word)),
        ],
      ),
    );
    if (what == null || !context.mounted) return;
    final cameras = ref.read(ownCamerasProvider.notifier);
    try {
      switch (what) {
        case 'change':
          await context.push('/build?own=${o.id}');
        case 'heart':
          ref.remember(favourites, loved ? ([...hearts]..remove(o.id)) : [...hearts, o.id]);
        case 'give':
          await giveCamera(context, o);
        case 'table':
          await giveTable(context, ref, c);
        case 'copy':
          await cameras.add({...o.json, 'name': '${c.name} 2'});
        case 'delete':
          await cameras.remove(o);
          if (context.mounted) {
            showYfToast(
              context,
              '${c.name} is gone. Its photos keep their look.',
              action: 'Undo',
              onAction: () => unawaited(cameras.bringBack(o)),
            );
          }
      }
    } on YfTrouble catch (e) {
      if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    }
  }
}
