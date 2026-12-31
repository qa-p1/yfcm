import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../capture/capture.dart';
import '../errors.dart';
import '../many.dart';
import '../modes.dart';
import '../recipe.dart';
import '../settings.dart';
import '../shooter.dart';
import '../shots.dart';

/// What changes from one picture of a row to the next: `light` or `focus`.
const rowWhat = Setting('rowWhat', 'light');
const rowCount = Setting<num>('rowCount', 3);

/// Steps of light between two pictures.
const rowStep = Setting<num>('rowStep', 1);

/// Pictures of a row of distances, and where it begins and ends: 0 is far, 1 is near.
const focusCount = Setting<num>('focusCount', 8);
const focusFrom = Setting<num>('focusFrom', 0.9);
const focusTo = Setting<num>('focusTo', 0.1);

/// One photo out of all of them, or each on its own.
const rowJoins = Setting('rowJoins', true);

/// The pictures that a row takes. The usual one comes first, because the others are laid onto it; then from dark to bright,
/// so that the light goes one way only.
List<RowStep> stepsOf(Map<String, Object?> settings) {
  if (settings.pick(rowWhat) == 'focus') {
    final n = settings.pick(focusCount).toInt().clamp(3, 30);
    final from = settings.pick(focusFrom).toDouble(), to = settings.pick(focusTo).toDouble();
    return [for (var i = 0; i < n; i++) RowStep(focus: from + (to - from) * i / (n - 1))];
  }
  final half = settings.pick(rowCount).toInt() ~/ 2;
  final step = settings.pick(rowStep).toDouble();
  return [
    const RowStep(),
    for (var i = -half; i <= half; i++)
      if (i != 0) RowStep(ev: i * step),
  ];
}

/// Takes a row of pictures, and makes one shot of them or one of each.
Future<void> takeRow(Ref ref) {
  final settings = ref.read(settingsProvider);
  return _take(ref, stepsOf(settings), focus: settings.pick(rowWhat) == 'focus', joins: settings.pick(rowJoins));
}

/// The same picture several times, so that its noise goes away when they are joined.
Future<void> takeNight(Ref ref) => _take(ref, List.filled(6, const RowStep()), focus: false, joins: true);

Future<void> _take(Ref ref, List<RowStep> steps, {required bool focus, required bool joins}) async {
  final run = ref.read(runProvider.notifier);
  if (ref.read(runProvider).busy) return;
  final shooter = ref.read(shooterProvider.notifier);
  final many = ManyShots(ref), shots = ref.read(shotsProvider.notifier);
  final at = DateTime.now();
  final recipe = shooter.recipeNow(at: at);
  if (recipe == null) return;
  run.put(ModeRun(busy: true, want: steps.length, ends: false));
  Directory? folder;
  try {
    folder = shots.folder(at: at);
    final all = await shooter.takeMany(folder.path, steps, (have) {
      if (ref.mounted) run.put(ModeRun(busy: true, have: have, want: steps.length, ends: false));
    });
    if (all.isEmpty) throw YfTrouble(Trouble.photoFailed, 'no picture came');
    Recipe turned(Taken t) {
      final shape = recipe.rest['shape'];
      return t.quarters.isOdd && shape is num ? recipe.copyWith(rest: {...recipe.rest, 'shape': 1 / shape}) : recipe;
    }

    final cut = recipe.rest['cut'], mirror = recipe.rest['mirror'];
    if (joins) {
      final said = turned(all.first).withLayers({
        'kind': focus ? 'focus' : 'bracket',
        'pictures': [
          for (final (i, t) in all.indexed)
            if (i > 0)
              {
                'file': p.basename(t.path),
                if (!focus) 'ev': steps[i].ev - steps.first.ev,
                'cut': ?cut,
                'mirror': ?mirror,
              },
        ],
      });
      await many.keep(folder, at, said, original: p.basename(all.first.path));
      return;
    }
    // Each gets a folder of its own, so that nothing ties them together later.
    for (final (i, t) in all.indexed) {
      final own = i == 0 ? folder : shots.folder(at: at.add(Duration(milliseconds: i)));
      final name = 'original${p.extension(t.path)}';
      if (i > 0) await File(t.path).rename(p.join(own.path, name));
      await many.keep(own, at.add(Duration(milliseconds: i)), turned(t), original: i == 0 ? p.basename(t.path) : name);
    }
  } on Object {
    // Without its first picture there is no shot.
    final f = folder;
    if (f != null && !File(p.join(f.path, 'recipe.json')).existsSync()) {
      await f.delete(recursive: true).then((_) {}, onError: (Object _) {});
    }
    rethrow;
  } finally {
    if (ref.mounted) run.end();
  }
}
