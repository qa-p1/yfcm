import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/darkroom.dart';
import '../core/edits.dart';
import '../core/errors.dart';
import '../core/export.dart';
import '../core/files/share.dart';
import '../core/look/extras.dart';
import '../core/look/pieces.dart';
import '../core/own_cameras.dart';
import '../core/recipe.dart';
import '../core/shots.dart';
import '../core/widgets/rail.dart';
import 'work.dart';

Widget _title(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Text(text, style: YfType.heading.copyWith(color: context.yf.ink)),
);

/// Every step of the work, the newest on top. A tap goes there.
Future<void> showHistory(BuildContext context, String id) => showYfSheet<void>(
  context,
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final s = ref.watch(workProvider(id));
      if (s == null) return const SizedBox();
      final p = context.yf;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _title(context, 'History'),
          for (var i = s.steps.length - 1; i >= 0; i--)
            YfRow(
              icon: i == s.at ? PhFill.checkCircle : (i > s.at ? Ph.arrowUUpRight : Ph.circle),
              title: s.steps[i].what,
              detail: i == s.at ? 'The photo as it is now' : (i > s.at ? 'Taken back' : null),
              trailing: const SizedBox(),
              onTap: () => ref.read(workProvider(id).notifier).goTo(i),
            ),
          const SizedBox(height: 8),
          Text(
            'The history stays with the photo. The original is never changed.',
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
        ],
      );
    },
  ),
);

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
          _title(context, 'Copy settings'),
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

/// Keeps the look of a photo as a camera of one's own. Hands back its name.
Future<String?> showKeep(BuildContext context, WidgetRef ref, Recipe recipe) async {
  final all = ref.read(camerasProvider).value ?? const <Camera>[];
  final from = all.where((c) => c.id == recipe.camera).firstOrNull;
  final name = TextEditingController(text: from == null ? 'My camera' : 'My ${from.name}');
  final yes = await showYfSheet<bool>(
    context,
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, 'Keep as a camera'),
        Text(
          'You can shoot with it live. Crop, places, healing and words belong to this photo and stay here.',
          style: YfType.body.copyWith(color: context.yf.inkSoft),
        ),
        const SizedBox(height: 12),
        YfField(controller: name, hint: 'Its name', autofocus: true, onSubmitted: (_) => Navigator.pop(context, true)),
        const SizedBox(height: 16),
        YfPrimaryButton(label: 'Keep', onTap: () => Navigator.pop(context, true)),
      ],
    ),
  );
  final said = name.text.trim();
  name.dispose();
  if (yes != true) return null;
  await ref
      .read(ownCamerasProvider.notifier)
      .add(cameraOf(recipe, name: said.isEmpty ? 'My camera' : said, from: from));
  return said;
}

/// An own camera out of the recipe of a shot: everything that is no place in one picture.
Map<String, Object?> cameraOf(Recipe r, {required String name, Camera? from}) {
  final edit = {
    for (final e in r.edit.entries)
      if (!const {'local', 'crop', 'heal', 'lamp'}.contains(e.key)) e.key: e.value,
  };
  final stamp = r.rest['stamp'], frame = r.rest['frame'];
  return {
    'name': name,
    'note': from == null ? 'Made from a photo.' : 'Made from ${from.name}.',
    'body': from?.body.write() ?? Own.usualBody,
    'p': r.p,
    'strength': r.strength,
    'flash': r.rest['flash'] is String ? r.rest['flash'] : from?.flash,
    'aspect': ?from?.aspect,
    for (final k in const ['look', 'table', 'glass', 'texture']) k: ?r.rest[k],
    if (edit.isNotEmpty) 'edit': edit,
    // Each shot gets its own day.
    if (stamp is Part) 'stamp': stamp.with_('date', null).with_('line', null),
    if (frame is Part && frame['kind'] != 'none')
      'frame': {
        for (final e in frame.entries)
          if (!const {'words', 'strokes', 'stickers', 'date', 'note', 'data', 'others'}.contains(e.key)) e.key: e.value,
      },
  };
}

const _sizes = {0: 'All pixels', 4096: '4096', 2048: '2048', 1080: '1080'};

/// Shapes that other apps show, and how they are called there: by what they are for, not by whose they are.
const _shapes = {
  0.0: 'As it is',
  1.0: 'Square',
  0.8: 'Post 4:5',
  0.75: '3:4',
  0.5625: 'Story 9:16',
  16 / 9: 'Wide 16:9',
};

/// Gives a photo away: kind, size, colours, data, shape, before and after.
Future<void> showExport(BuildContext context, Shot shot, Recipe recipe, Recipe before) =>
    showYfSheet<void>(context, builder: (_) => _Export(shot, recipe, before));

class _Export extends ConsumerStatefulWidget {
  const _Export(this.shot, this.recipe, this.before);
  final Shot shot;
  final Recipe recipe;
  final Recipe before;

  @override
  ConsumerState<_Export> createState() => _ExportState();
}

class _ExportState extends ConsumerState<_Export> {
  var _w = const ExportWish();
  bool _busy = false;

  Future<void> _go(Future<void> Function(File) then, String said) async {
    setState(() => _busy = true);
    try {
      await then(await ref.read(exporterProvider).make(widget.shot, widget.recipe, _w, before: widget.before));
      if (!mounted) return;
      if (said.isNotEmpty) showYfToast(context, said);
      Navigator.pop(context);
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    void put(ExportWish w) => setState(() => _w = w);
    final raw = rawOf(widget.shot) != null;
    final heif = ref.watch(canHeifProvider).value ?? false;
    final made = _w.kind != ExportKind.dng;
    final phone = Platform.isIOS || Platform.isAndroid;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(context, 'Export'),
        Chips<ExportKind>(
          label: 'File',
          values: {
            for (final k in ExportKind.values)
              if ((k != ExportKind.dng || raw) && (k != ExportKind.heif || heif)) k: k.label,
          },
          selected: _w.kind,
          onTap: (k) => put(_w.copyWith(kind: k)),
        ),
        if (made) ...[
          Named(
            label: 'Longest side',
            child: Chips<int>(
              label: 'Longest side',
              values: _sizes,
              selected: _w.longest,
              onTap: (v) => put(_w.copyWith(longest: v)),
            ),
          ),
          if (_w.kind == ExportKind.jpeg || _w.kind == ExportKind.heif)
            Rail(
              label: 'Quality',
              value: _w.quality.toDouble(),
              usual: 95,
              min: 40,
              max: 100,
              says: (v) => '${v.round()}',
              onChanged: (v) => put(_w.copyWith(quality: v.round())),
            ),
          Named(
            label: 'Shape, nothing is cut off',
            child: Chips<double>(
              label: 'Shape',
              values: _shapes,
              selected: _w.shape,
              onTap: (v) => put(_w.copyWith(shape: v)),
            ),
          ),
          if (_w.shape > 0) ...[
            Named(
              label: 'Around it',
              child: Chips<String>(
                label: 'Around it',
                values: const {'blur': 'Blurred photo', '#ffffff': 'White', '#000000': 'Black', '#f3ead6': 'Cream'},
                selected: _w.around,
                onTap: (v) => put(_w.copyWith(around: v)),
              ),
            ),
            Rail(
              label: 'Border',
              value: _w.rim,
              max: 0.15,
              says: (v) => '${(v * 100).round()}',
              onChanged: (v) => put(_w.copyWith(rim: v)),
            ),
          ],
          Named(
            label: 'Before and after',
            child: Chips<Pair>(
              label: 'Before and after',
              values: const {
                Pair.none: 'After only',
                Pair.beside: 'Side by side',
                Pair.under: 'One above the other',
                Pair.half: 'Half and half',
              },
              selected: _w.pair,
              onTap: (v) => put(_w.copyWith(pair: v)),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SwitchChip(
                'Colours for wide screens',
                on: _w.wideColours,
                onTap: (v) => put(_w.copyWith(wideColours: v)),
              ),
              SwitchChip(
                'Camera data',
                on: _w.data,
                onTap: (v) => put(_w.copyWith(data: v)),
              ),
              SwitchChip(
                'Place',
                on: _w.place,
                onTap: (v) => put(_w.copyWith(place: v)),
              ),
            ],
          ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'The file as the camera wrote it, without the look.',
              style: YfType.body.copyWith(color: context.yf.inkSoft),
            ),
          ),
        const SizedBox(height: 18),
        YfPrimaryButton(
          label: phone ? 'Share' : 'Save',
          icon: phone ? Ph.export : Ph.downloadSimple,
          busy: _busy,
          onTap: () => phone ? _go((f) => shareFiles([f.path]), '') : _save(),
        ),
        const SizedBox(height: 8),
        YfQuietButton(
          label: phone ? 'Save to photos' : 'Save and show the folder',
          onTap: _busy ? null : (phone ? _save : _saveAndShow),
        ),
      ],
    );
  }

  String get _name => 'yfcm-${widget.shot.id}.${_w.kind.ending}';
  Future<void> _save() => _go(
    (f) => ref.read(handOverProvider)(f, _name),
    Platform.isIOS || Platform.isAndroid ? 'Saved to your photos.' : 'Saved to your pictures.',
  );
  Future<void> _saveAndShow() => _go((f) async {
    await ref.read(handOverProvider)(f, _name);
    await shareFiles([f.path]);
  }, '');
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
