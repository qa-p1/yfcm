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
import '../core/errors.dart';
import '../core/give.dart';
import '../core/originals.dart';
import '../core/place.dart';
import '../core/seen.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/words_of_time.dart';
import 'data_page.dart';

export '../core/words_of_time.dart' show dayWords;

/// What can be done with one shot or with many. The buttons of the roll and of the grid call these.
class RollActions {
  RollActions(this.context, this.ref);
  final BuildContext context;
  final WidgetRef ref;

  Shots get _shots => ref.read(shotsProvider.notifier);

  /// At once, as the last ones were sent. The original and the place never go by habit.
  Future<void> share(List<Shot> shots) async {
    try {
      final files = await ref
          .read(photoGiverProvider)
          .files(shots, GiveWish.read(ref.read(settingsProvider).pick(giveSetting)));
      await ref.read(sharerProvider)([for (final f in files) f.path]);
    } on Object catch (e) {
      if (context.mounted) sayTrouble(context, e, or: Trouble.shareFailed);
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

/// Says in a sentence what went wrong.
void sayTrouble(BuildContext context, Object e, {required Trouble or}) {
  final t = e is YfTrouble ? e.trouble : YfTrouble(or, e).trouble;
  showYfToast(context, '${t.what} ${t.out}');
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
          YfText(title, style: YfType.heading.copyWith(color: context.yf.ink)),
          YfText(says, style: YfType.body.copyWith(color: context.yf.inkSoft)),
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
    final spot = ref.watch(spotOfProvider)(shot);
    final place = spot == null ? null : ref.watch(worldProvider).value?.nameOf(spot) ?? spot.words;
    final all = ref.watch(cameraByIdProvider), camera = all[shot.camera] ?? all[shot.camera.split('~').first];
    return FutureBuilder(
      future: rust.facts(path: shot.viewPath),
      builder: (context, got) {
        final f = got.data == null ? const <String, Object?>{} : jsonDecode(got.data!) as Map<String, Object?>;
        final original = File(shot.originalPath);
        final light = lightWords(f);
        final rows = [
          ('Taken', '${dayWords(shot.taken)}, ${two(shot.taken.hour)}:${two(shot.taken.minute)}'),
          if (camera != null) ('Camera', '${camera.name}, ${camera.year}'),
          if (place != null) ('Place', place),
          if (light.isNotEmpty) ('Light', light.join('  ')),
          if (shot.rest['wide'] != null) ('Size', '${shot.rest['wide']} × ${shot.rest['high']}'),
          if (shot.isFlat)
            const ('Original', 'Let go. The finished picture stands for it.')
          else if (original.existsSync())
            (
              'Original',
              'Kept as it was, ${sizeWords(original.lengthSync())}${shot.raw != null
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
            YfText('Details', style: YfType.heading.copyWith(color: p.ink)),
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
                        child: YfText(name, style: YfType.body.copyWith(color: p.inkSoft)),
                      ),
                      Expanded(
                        child: YfText(what, style: YfType.strong.copyWith(color: p.ink)),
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
