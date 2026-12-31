import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/shots.dart';
import '../core/slots.dart';

/// What can become of photos: they go to another app as they are, or something is made of them first. Without anything to
/// make, `share` happens at once.
Future<void> openMake(
  BuildContext context,
  WidgetRef ref,
  List<Shot> shots, {
  required String title,
  required Future<void> Function() share,
}) async {
  final tools = [
    for (final t in ref.read(shotToolsProvider))
      if (t.can(shots)) t,
  ];
  if (tools.isEmpty) return share();
  final chosen = await showYfSheet<Future<void> Function()>(
    context,
    builder: (sheet) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: YfType.heading.copyWith(color: sheet.yf.ink)),
        const SizedBox(height: 14),
        YfPrimaryButton(
          label: shots.length == 1 ? 'Send the photo' : 'Send ${shots.length} photos',
          icon: Ph.export,
          onTap: () => Navigator.pop(sheet, share),
        ),
        const SizedBox(height: 8),
        for (final t in tools)
          YfRow(
            icon: t.icon,
            title: t.name,
            detail: t.says,
            onTap: () => Navigator.pop(sheet, () => t.run(context, ref, shots)),
          ),
      ],
    ),
  );
  if (chosen != null && context.mounted) await chosen();
}
