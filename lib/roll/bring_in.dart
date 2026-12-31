import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/errors.dart';
import '../core/files/import.dart';

/// Asks where photos come from, and brings them into the roll. The first one opens when it is the only one.
Future<void> bringIn(BuildContext context, WidgetRef ref) async {
  final places = PhotoSource.here;
  final from = places.length == 1
      ? places.single
      : await showYfSheet<PhotoSource>(
          context,
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              YfText('Bring photos and films in', style: YfType.heading.copyWith(color: context.yf.ink)),
              const SizedBox(height: 8),
              for (final s in places)
                YfRow(icon: s.icon, title: s.label, detail: s.says, onTap: () => Navigator.pop(context, s)),
              const SizedBox(height: 8),
              YfText(
                'They stay where they are. yfcm works on a copy.',
                style: YfType.caption.copyWith(color: context.yf.inkSoft),
              ),
            ],
          ),
        );
  if (from == null || !context.mounted) return;
  try {
    final files = await ref.read(pickPhotosProvider)(from, films: true);
    if (!context.mounted) return;
    if (files.isEmpty) {
      if (from == PhotoSource.clipboard) showYfToast(context, 'There is no photo in the clipboard.');
      return;
    }
    await bringFiles(context, ref, files);
  } on YfTrouble catch (e) {
    if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
  }
}

/// Shows how far it is while many are copied, and what became of them.
Future<void> bringFiles(BuildContext context, WidgetRef ref, List<File> files) async {
  final done = ValueNotifier(0);
  final way = Navigator.of(context, rootNavigator: true);
  final slow = files.length > 3;
  var open = slow;
  if (slow) {
    unawaited(
      showYfSheet<void>(context, builder: (_) => _Progress(done, files.length)).whenComplete(() => open = false),
    );
  }
  try {
    final (shots, wrong) = await ref.read(importerProvider).add(files, done: (n) => done.value = n);
    if (open) way.pop();
    if (!context.mounted) return;
    final n = shots.length;
    if (n == 0) return showYfToast(context, '${Trouble.openFailed.what} ${Trouble.openFailed.out}');
    if (n == 1 && wrong == 0) return unawaited(context.push('/roll/${shots.single.id}'));
    showYfToast(
      context,
      '$n ${n == 1 ? 'photo is' : 'photos are'} in your roll.${wrong == 0 ? '' : ' $wrong could not be opened.'}',
    );
  } on YfTrouble catch (e) {
    if (open) way.pop();
    if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
  }
}

class _Progress extends StatelessWidget {
  const _Progress(this.done, this.all);
  final ValueNotifier<int> done;
  final int all;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: done,
    builder: (context, n, _) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText('Bringing photos in', style: YfType.heading.copyWith(color: context.yf.ink)),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: n / all,
            minHeight: 6,
            color: context.yf.accent,
            backgroundColor: context.yf.line,
          ),
        ),
        const SizedBox(height: 10),
        YfText('$n of $all', style: YfType.body.copyWith(color: context.yf.inkSoft)),
      ],
    ),
  );
}
