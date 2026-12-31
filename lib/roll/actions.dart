import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/photo.dart' as rust;
import '../core/closet.dart';
import '../core/darkroom.dart';
import '../core/errors.dart';
import '../core/files/share.dart';
import '../core/originals.dart';
import '../core/shots.dart';
import '../core/words_of_time.dart';

export '../core/words_of_time.dart' show dayWords;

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

  /// Asks, and then they are gone with their originals. False when the person kept them.
  Future<bool> deleteForGood(List<Shot> shots, {String? title}) async {
    final n = shots.length;
    final yes = await askFirst(
      context,
      title: title ?? (n == 1 ? 'Delete this photo for good?' : 'Delete $n photos for good?'),
      says: 'The originals go as well. Finished photos in your photo library stay.',
      yes: 'Delete for good',
      no: 'Keep',
    );
    if (yes) await _shots.remove(shots);
    return yes;
  }

  Future<void> details(Shot shot) => showYfSheet<void>(context, builder: (_) => _Details(shot));
}

/// One question with one strong answer. Pulling the sheet away means no.
Future<bool> askFirst(
  BuildContext context, {
  required String title,
  required String says,
  required String yes,
  String no = 'Not now',
}) async =>
    await showYfSheet<bool>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(title, style: YfType.heading.copyWith(color: context.yf.ink)),
          Text(says, style: YfType.body.copyWith(color: context.yf.inkSoft)),
          YfPrimaryButton(label: yes, onTap: () => Navigator.pop(context, true)),
          YfQuietButton(label: no, onTap: () => Navigator.pop(context, false)),
        ],
      ),
    ) ??
    false;

class _Details extends ConsumerWidget {
  const _Details(this.shot);
  final Shot shot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final all = ref.watch(cameraByIdProvider), camera = all[shot.camera] ?? all[shot.camera.split('~').first];
    return FutureBuilder(
      future: rust.facts(path: shot.viewPath),
      builder: (context, got) {
        final f = got.data == null ? const <String, Object?>{} : jsonDecode(got.data!) as Map<String, Object?>;
        final shutter = (f['shutter'] as num?)?.toDouble();
        final original = File(shot.originalPath);
        final light = [
          if (f['iso'] != null) 'ISO ${f['iso']}',
          if (shutter != null && shutter > 0)
            shutter < 0.4 ? '1/${(1 / shutter).round()} s' : '${shutter.toStringAsFixed(1)} s',
          if (f['aperture'] != null) 'f/${(f['aperture']! as num).toStringAsFixed(1)}',
          if (f['focal35'] != null) '${f['focal35']} mm',
        ];
        final rows = [
          ('Taken', '${dayWords(shot.taken)}, ${two(shot.taken.hour)}:${two(shot.taken.minute)}'),
          if (camera != null) ('Camera', '${camera.name}, ${camera.year}'),
          if (light.isNotEmpty) ('Light', light.join('  ')),
          if (shot.rest['wide'] != null) ('Size', '${shot.rest['wide']} × ${shot.rest['high']}'),
          if (shot.isFlat)
            const ('Original', 'Let go. The finished picture stands for it.')
          else if (original.existsSync())
            ('Original', 'Kept as it was, ${sizeWords(original.lengthSync())}${shot.raw == null ? '' : ', with RAW'}'),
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
          ],
        );
      },
    );
  }
}
