import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/errors.dart';
import '../core/files/places.dart';
import '../core/files/share.dart';
import '../core/keys.dart';
import '../core/shots.dart';
import 'backup.dart';
import 'door.dart';

/// Everything into one file, and back.
class BackupPage extends ConsumerWidget {
  const BackupPage({super.key});

  static const _zip = XTypeGroup(
    label: 'Backup of yfcm',
    extensions: ['zip'],
    mimeTypes: ['application/zip'],
    uniformTypeIdentifiers: ['public.zip-archive'],
  );

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final name = Backup.name();
    if (isDesk) {
      final to = await getSaveLocation(suggestedName: name, acceptedTypeGroups: const [_zip]);
      if (to == null) return;
      final path = to.path.toLowerCase().endsWith('.zip') ? to.path : '${to.path}.zip';
      await ref.read(backupProvider.notifier).save(path);
      return;
    }
    // A phone has no window for this. The file is made here and handed over.
    final to = p.join(ref.read(placesProvider).cache.path, name);
    if (!await ref.read(backupProvider.notifier).save(to)) return;
    try {
      await shareFiles([to]);
    } on YfTrouble catch (e) {
      if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    }
  }

  Future<void> _bring(WidgetRef ref) async {
    final f = await openFile(acceptedTypeGroups: const [_zip]);
    if (f != null) await ref.read(backupProvider.notifier).bring(File(f.path).path);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.yf;
    final s = ref.watch(backupProvider);
    final n = ref.watch(shotsProvider.select((s) => s.length));
    final busy = s.doing != BackupDoing.nothing;
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'Backup',
        maxWidth: 620,
        children: [
          YfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                YfText(
                  n == 0 ? 'Everything in one file' : 'Everything in one file: ${n == 1 ? 'one shot' : '$n shots'}',
                  style: YfType.title.copyWith(color: c.ink),
                ),
                YfText(
                  'Originals, recipes, your frames, looks and settings. It is a plain ZIP, so other programs can open it too. '
                  'After writing, yfcm reads it once more and compares all sums.',
                  style: YfType.body.copyWith(color: c.inkSoft),
                ),
                if (busy) ...[
                  Semantics(
                    liveRegion: true,
                    child: YfText(
                      s.checking ? 'Checking' : (s.doing == BackupDoing.saving ? 'Saving' : 'Bringing back'),
                      style: YfType.strong.copyWith(color: c.ink),
                    ),
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: s.part,
                      minHeight: 6,
                      color: c.accent,
                      backgroundColor: c.line,
                    ),
                  ),
                  YfQuietButton(label: 'Stop', onTap: ref.read(backupProvider.notifier).stop),
                ] else ...[
                  if (s.words != null)
                    Semantics(
                      liveRegion: true,
                      child: YfText(s.words!, style: YfType.strong.copyWith(color: s.wrong ? c.warn : c.accentText)),
                    ),
                  YfPrimaryButton(
                    label: 'Save a backup',
                    icon: Ph.archive,
                    onTap: () => unawaited(_save(context, ref)),
                  ),
                ],
              ],
            ),
          ),
          if (!busy)
            YfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  YfText('Bring one back', style: YfType.title.copyWith(color: c.ink)),
                  YfText(
                    'It adds what is missing here. Nothing is deleted, and a photo that you changed since stays as it is now.',
                    style: YfType.body.copyWith(color: c.inkSoft),
                  ),
                  YfQuietButton(label: 'Choose a backup', onTap: () => unawaited(_bring(ref))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
