import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/photo.dart' as rust;
import '../core/closet.dart';
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/files/share.dart';
import '../core/shots.dart';
import 'data_page.dart';

/// What can be done with one shot or with many. The buttons of the roll and of the grid call these.
class RollActions {
  RollActions(this.context, this.ref);
  final BuildContext context;
  final WidgetRef ref;

  Shots get _shots => ref.read(shotsProvider.notifier);

  Future<void> share(List<Shot> shots) async {
    try {
      final room = ref.read(darkroomProvider.notifier);
      final files = [for (final s in shots) (await room.finished(s)).path];
      await shareFiles(files);
    } on Object catch (e) {
      final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.shareFailed, e).trouble;
      if (context.mounted) showYfToast(context, '${t.what} ${t.out}');
    }
  }

  Future<void> heart(List<Shot> shots) async {
    // Many get what the first does not have.
    final on = !shots.every((s) => s.heart);
    unawaited(HapticFeedback.selectionClick());
    for (final s in shots) {
      await _shots.change(s.id, (x) => x.copyWith(heart: on));
    }
  }

  /// Into the bin, where it stays for 30 days.
  Future<void> delete(List<Shot> shots) async {
    final now = DateTime.now();
    for (final s in shots) {
      await _shots.change(s.id, (x) => x.copyWith(gone: () => now));
    }
    if (!context.mounted) return;
    final keep = _shots;
    showYfToast(
      context,
      shots.length == 1 ? 'Moved to the bin.' : '${shots.length} photos moved to the bin.',
      action: 'Undo',
      onAction: () {
        for (final s in shots) {
          unawaited(keep.change(s.id, (x) => x.copyWith(gone: () => null)));
        }
      },
    );
  }

  Future<void> details(Shot shot) => showYfSheet<void>(context, builder: (_) => _Details(shot));
}

String _size(int bytes) =>
    bytes > 1 << 20 ? '${(bytes / (1 << 20)).toStringAsFixed(1)} MB' : '${(bytes / 1024).round()} KB';

String dayWords(DateTime t, {DateTime? now}) {
  const months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', //
    'August', 'September', 'October', 'November', 'December',
  ];
  final n = now ?? DateTime.now();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  return '${t.day} ${months[t.month - 1]}${t.year == n.year ? '' : ' ${t.year}'}';
}

class _Details extends ConsumerWidget {
  const _Details(this.shot);
  final Shot shot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final all = ref.watch(cameraByIdProvider), camera = all[shot.camera] ?? all[shot.camera.split('~').first];
    String two(int n) => '$n'.padLeft(2, '0');
    return FutureBuilder(
      future: rust.facts(path: shot.viewPath),
      builder: (context, got) {
        final f = got.data == null ? const <String, Object?>{} : jsonDecode(got.data!) as Map<String, Object?>;
        final original = File(shot.originalPath);
        final light = lightWords(f);
        final rows = [
          ('Taken', '${dayWords(shot.taken)}, ${two(shot.taken.hour)}:${two(shot.taken.minute)}'),
          if (camera != null) ('Camera', '${camera.name}, ${camera.year}'),
          if (light.isNotEmpty) ('Light', light.join('  ')),
          if (shot.rest['wide'] != null) ('Size', '${shot.rest['wide']} × ${shot.rest['high']}'),
          if (original.existsSync())
            (
              'Original',
              'Kept as it was, ${_size(original.lengthSync())}${shot.raw != null
                  ? ', with RAW'
                  : shot.original.endsWith('.dng')
                  ? ', RAW'
                  : ''}',
            ),
        ];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Details', style: YfType.heading.copyWith(color: p.ink)),
            const SizedBox(height: 12),
            for (final (name, what) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: MergeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 88,
                        child: Text(name, style: YfType.body.copyWith(color: p.inkSoft)),
                      ),
                      Expanded(
                        child: Text(what, style: YfType.strong.copyWith(color: p.ink)),
                      ),
                    ],
                  ),
                ),
              ),
            if (!shot.isFilm) ...[
              const SizedBox(height: 8),
              YfRow(
                icon: Ph.pencilSimple,
                title: 'Change the data',
                detail: 'Name, copyright, place, time',
                onTap: () {
                  final router = GoRouter.of(context);
                  Navigator.pop(context);
                  unawaited(router.push('/data/${shot.id}'));
                },
              ),
            ],
          ],
        );
      },
    );
  }
}
