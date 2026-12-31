import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../edits.dart';
import '../errors.dart';
import '../look/pieces.dart';
import '../recipe.dart';
import '../shots.dart';

/// Asks which parts of the work are copied. True when something was.
Future<bool> showCopy(BuildContext context, WidgetRef ref, Recipe recipe) async {
  final filled = recipe.filled;
  var parts = {
    for (final e in filled)
      if (!e.own) e,
  };
  final yes = await showYfSheet<bool>(
    context,
    builder: (_) => StatefulBuilder(
      builder: (context, set) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: YfText('Copy settings', style: YfType.heading.copyWith(color: context.yf.ink)),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in EditPart.values)
                if (filled.contains(e))
                  SwitchChip(
                    e.label,
                    on: parts.contains(e),
                    onTap: (on) => set(() => parts = on ? {...parts, e} : ({...parts}..remove(e))),
                  ),
            ],
          ),
          const SizedBox(height: 16),
          YfPrimaryButton(label: 'Copy', onTap: parts.isEmpty ? null : () => Navigator.pop(context, true)),
        ],
      ),
    ),
  );
  if (yes == true) ref.read(editCopyProvider.notifier).take(recipe, parts);
  return yes ?? false;
}

/// Puts the copied settings onto photos and says so, with a way back.
Future<void> pasteOnto(BuildContext context, WidgetRef ref, List<Shot> shots) async {
  final copy = ref.read(editCopyProvider.notifier);
  unawaited(HapticFeedback.selectionClick());
  try {
    final was = await copy.paste(shots);
    if (!context.mounted || was.isEmpty) return;
    showYfToast(
      context,
      was.length == 1 ? 'Settings pasted.' : 'Settings pasted onto ${was.length} photos.',
      action: 'Undo',
      onAction: () => unawaited(copy.putBack(was)),
    );
  } on Object catch (e) {
    final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.saveFailed, e).trouble;
    if (context.mounted) showYfToast(context, '${t.what} ${t.out}');
  }
}
