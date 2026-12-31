import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/photo.dart' as rust;
import '../core/darkroom.dart';
import '../core/edits.dart';
import '../core/errors.dart';
import '../core/noted.dart';
import '../core/recipe.dart';
import '../core/rust.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';

/// Shutter, aperture, sensitivity and focal length as words.
List<String> lightWords(Map<String, Object?> facts) {
  final shutter = (facts['shutter'] as num?)?.toDouble();
  return [
    if (facts['iso'] != null) 'ISO ${facts['iso']}',
    if (shutter != null && shutter > 0)
      shutter < 0.4 ? '1/${(1 / shutter).round()} s' : '${shutter.toStringAsFixed(1)} s',
    if (facts['aperture'] != null) 'f/${(facts['aperture']! as num).toStringAsFixed(1)}',
    if (facts['focal35'] != null) '${facts['focal35']} mm',
  ];
}

/// What stands in the file of a photo, to read and to change. The original keeps its own, so everything can be put back.
class DataPage extends ConsumerStatefulWidget {
  const DataPage(this.id, {super.key});
  final String id;

  @override
  ConsumerState<DataPage> createState() => _DataPageState();
}

class _DataPageState extends ConsumerState<DataPage> {
  final _fields = {for (final f in Fact.values) f: TextEditingController()};
  Map<String, Object?> _facts = const {};
  Recipe? _recipe;
  Trouble? _trouble;
  bool _noLight = false, _always = false, _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Shot? get _shot => ref.read(shotsProvider.notifier).now(widget.id);

  Future<void> _open() async {
    final shot = _shot;
    if (shot == null) return setState(() => _trouble = Trouble.openFailed);
    try {
      await Rust.ready();
      final said = await rust.facts(path: shot.originalPath);
      final recipe = await shot.recipe();
      if (!mounted) return;
      final own = recipe.rest['data'] as Map<String, Object?>?;
      _facts = said == null ? const {} : jsonDecode(said) as Map<String, Object?>;
      for (final MapEntry(key: f, value: words) in wordsOf(_facts, own).entries) {
        _fields[f]!.text = words;
      }
      setState(() {
        _recipe = recipe;
        _noLight = own?['no_light'] == true;
        _always = signed(ref.read(settingsProvider)) != null;
      });
    } on Object catch (e) {
      if (mounted) setState(() => _trouble = YfTrouble(Trouble.openFailed, e).trouble);
    }
  }

  Map<Fact, String> get _words => {for (final MapEntry(key: f, value: c) in _fields.entries) f: c.text};

  Future<void> _save() async {
    final shot = _shot, recipe = _recipe;
    if (shot == null || recipe == null || _busy) return;
    setState(() => _busy = true);
    unawaited(HapticFeedback.mediumImpact());
    try {
      if (_always || signed(ref.read(settingsProvider)) != null) {
        ref
          ..remember(artistLine, _always ? _fields[Fact.artist]!.text.trim() : '')
          ..remember(copyrightLine, _always ? _fields[Fact.copyright]!.text.trim() : '');
      }
      final to = recipe.withRest('data', notedOf(_facts, _words, noLight: _noLight));
      if (to.write() != recipe.write()) {
        final room = ref.read(darkroomProvider.notifier);
        await ref.read(shotsProvider.notifier).cook(shot, to);
        room.develop(shot.id);
      }
      if (!mounted) return;
      showYfToast(context, 'Saved. The original keeps its own data.');
      context.pop();
    } on Object catch (e) {
      final t = e is YfTrouble ? e.trouble : YfTrouble(Trouble.saveFailed, e).trouble;
      if (!mounted) return;
      showYfToast(context, '${t.what} ${t.out}');
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final was = wordsOf(_facts, null), wrong = wrongFacts(_words);
    final light = lightWords(_facts);
    final t = _trouble;
    Widget field(Fact f) {
      final text = _fields[f]!.text, changed = text.trim() != was[f]!.trim();
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 6),
                child: YfText(f.label, style: YfType.caption.copyWith(color: p.inkSoft)),
              ),
            ),
            Semantics(
              label: YfWords.of(f.label),
              child: YfField(
                controller: _fields[f],
                hint: f.hint,
                onPage: true,
                lines: f == Fact.note ? 2 : 1,
                keyboard: f == Fact.taken ? TextInputType.datetime : null,
                onChanged: (_) => setState(() {}),
                trailing: !changed && text.isEmpty
                    ? null
                    : YfIconButton(
                        icon: changed ? Ph.arrowCounterClockwise : Ph.x,
                        label: changed ? '${f.label} as the camera wrote it' : 'Take out: ${f.label.toLowerCase()}',
                        onTap: () => setState(() => _fields[f]!.text = changed ? was[f]! : ''),
                      ),
              ),
            ),
            if (wrong.contains(f))
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 6),
                child: Semantics(
                  liveRegion: true,
                  child: YfText(
                    f == Fact.taken ? 'Write it like 2026-12-31 08:05.' : 'Write it like 22.7196, 75.8577.',
                    style: YfType.caption.copyWith(color: p.warn),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: YfSize.pageMax),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: context.pop),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: YfText('Data of the photo', style: YfType.heading.copyWith(color: p.ink)),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: t != null
                      ? Center(
                          child: YfText(
                            '${t.what} ${t.out}',
                            textAlign: TextAlign.center,
                            style: YfType.body.copyWith(color: p.ink),
                          ),
                        )
                      : _recipe == null
                      ? const SizedBox()
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 16),
                          children: [
                            field(Fact.artist),
                            field(Fact.copyright),
                            const SizedBox(height: 8),
                            YfSwitchRow(
                              icon: Ph.signature,
                              title: 'Into every new photo',
                              detail: 'Name and copyright',
                              value: _always,
                              onChanged: (on) => setState(() => _always = on),
                            ),
                            for (final f in Fact.values)
                              if (f != Fact.artist && f != Fact.copyright) field(f),
                            if (light.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              YfSwitchRow(
                                icon: Ph.eyeSlash,
                                title: 'Leave out exposure',
                                detail: light.join('  '),
                                value: _noLight,
                                onChanged: (on) => setState(() => _noLight = on),
                              ),
                            ],
                          ],
                        ),
                ),
                if (_recipe != null) ...[
                  const SizedBox(height: 12),
                  YfPrimaryButton(label: 'Save', busy: _busy, onTap: wrong.isEmpty ? () => unawaited(_save()) : null),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
