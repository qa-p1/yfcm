import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/own.dart' as rust;
import '../core/errors.dart';
import '../core/log.dart';
import '../core/looks.dart';
import '../core/own_cameras.dart';
import '../core/rust.dart';
import '../core/slots.dart';
import 'body_choice.dart';

/// Endings of files that bring looks along.
const lookEndings = ['yfcm', 'cube', 'zip'];

/// Brings cameras and tables in: from files, folders, links and codes.
class Receiver {
  Receiver(this._ref);
  final Ref _ref;

  OwnCameras get _all => _ref.read(ownCamerasProvider.notifier);

  /// A camera out of any text with a link in it, not kept yet. Null when there is none.
  Future<Own?> fromText(String text) async {
    if (!text.contains('yfcm:')) return null;
    try {
      await Rust.ready();
      return _read(await rust.ownUnpack(data: utf8.encode(text)));
    } on Object catch (e) {
      Log.say('link', e);
      return null;
    }
  }

  Future<Own?> fromPhoto(File f) async {
    try {
      await Rust.ready();
      final json = await rust.ownFromPhoto(path: f.path);
      return json == null ? null : _read(json);
    } on Object catch (e) {
      Log.say('code', e);
      return null;
    }
  }

  static Own _read(String json) => Own('own-new', jsonDecode(json) as Map<String, Object?>);

  /// Cameras of yfcm, tables, folders and ZIP files with tables. Hands back what is new and how many could not be read.
  Future<(List<Own>, int)> files(List<String> paths) async {
    await Rust.ready();
    final out = <Own>[];
    var wrong = 0;
    final tables = <String>[];
    for (final path in paths) {
      if (!path.toLowerCase().endsWith('.yfcm')) {
        tables.add(path);
        continue;
      }
      try {
        out.add(await _all.add(_read(await rust.ownUnpack(data: await File(path).readAsBytes())).json));
      } on YfTrouble {
        rethrow;
      } on Object catch (e) {
        Log.say('look', e);
        wrong++;
      }
    }
    if (tables.isNotEmpty) {
      final (cubes, bad) = await rust.cubesIn(paths: tables);
      wrong += bad;
      final had = {for (final o in _ref.read(ownCamerasProvider)) o.json['table']};
      final shapes = _ref.read(bodyPartsProvider).shapes;
      for (final c in cubes) {
        // The same table twice is one camera.
        if (!had.add(c.file)) continue;
        out.add(
          await _all.add({
            'name': c.name.length > 40 ? c.name.substring(0, 40).trim() : c.name,
            'note': 'A colour table with ${c.size} steps.',
            'body': bodyFor([_tint(c.file)], shapes),
            'p': <String, Object?>{},
            'table': c.file,
          }),
        );
      }
    }
    return (out, wrong);
  }

  /// Many tables look less alike when each has a colour of its own.
  static String _tint(String file) {
    final h = file.codeUnits.fold(17, (a, b) => (a * 31 + b) & 0xFFFFFF);
    String two(int v) => (60 + v % 150).toRadixString(16).padLeft(2, '0');
    return '#${two(h)}${two(h >> 8)}${two(h >> 16)}';
  }
}

final receiverProvider = Provider<Receiver>(Receiver.new);

/// Brings files in and says what came of it.
Future<void> receiveFiles(BuildContext context, List<String> paths) async {
  final ref = ProviderScope.containerOf(context, listen: false);
  try {
    final (got, wrong) = await ref.read(receiverProvider).files(paths);
    if (!context.mounted) return;
    final bad = wrong == 0 ? '' : ' $wrong could not be read.';
    if (got.isEmpty) {
      return showYfToast(context, wrong == 0 ? 'There is nothing new in it.' : 'This is no look that yfcm can read.');
    }
    if (got.length == 1) {
      final o = got.single;
      return showYfToast(
        context,
        '${o.camera.name} is among your cameras.$bad',
        action: 'Use it',
        onAction: () => ref.read(chosenProvider.notifier).useId(o.id),
      );
    }
    showYfToast(context, '${got.length} cameras are new.$bad');
  } on YfTrouble catch (e) {
    if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
  } on Object catch (e) {
    Log.say('receive', e);
    if (context.mounted) showYfToast(context, '${Trouble.openFailed.what} ${Trouble.openFailed.out}');
  }
}

/// Shows a camera that came from somebody, and asks before it is kept. True when it was.
Future<bool> receiveCamera(BuildContext context, Own o) async {
  final ref = ProviderScope.containerOf(context, listen: false);
  unawaited(HapticFeedback.mediumImpact());
  final use = await showYfSheet<bool>(
    context,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        final c = o.camera, p = context.yf;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: ref.watch(bodyPictureProvider)(c, 180)),
            const SizedBox(height: 12),
            Text(
              c.name,
              textAlign: TextAlign.center,
              style: YfType.heading.copyWith(color: p.ink),
            ),
            const SizedBox(height: 4),
            YfText(
              c.note,
              textAlign: TextAlign.center,
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
            const SizedBox(height: 18),
            YfPrimaryButton(label: 'Keep it and shoot', icon: Ph.camera, onTap: () => Navigator.pop(context, true)),
            const SizedBox(height: 8),
            YfQuietButton(label: 'Only keep it', onTap: () => Navigator.pop(context, false)),
          ],
        );
      },
    ),
  );
  if (use == null) return false;
  try {
    final kept = await ref.read(ownCamerasProvider.notifier).add(o.json);
    if (use) ref.read(chosenProvider.notifier).useId(kept.id);
    if (context.mounted) showYfToast(context, '${kept.camera.name} is among your cameras.');
    return true;
  } on YfTrouble catch (e) {
    if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    return false;
  }
}
