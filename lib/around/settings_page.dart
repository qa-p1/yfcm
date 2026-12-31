import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/keys.dart';
import '../core/settings.dart';
import '../core/settings_list.dart';
import '../core/words.dart';
import 'allowed.dart';

/// Every setting on one page, with a search over all of them.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

/// One row, and what a search looks at.
typedef _Row = ({String title, String words, Widget child});

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _wanted(_Row r) {
    final said = _search.text.toLowerCase().trim();
    final text = r.words.toLowerCase();
    return said.isEmpty || said.split(RegExp(r'\s+')).every(text.contains);
  }

  @override
  Widget build(BuildContext context) {
    final entries = [
      for (final e in ref.watch(settingEntriesProvider))
        if (e.here?.call(ref) ?? true) e,
    ];
    final rights = ref.watch(answersProvider).value ?? const {};
    final parts = <(String, String?, List<_Row>)>[
      for (final part in SettingPart.values)
        (
          part.title.t,
          null,
          [
            for (final e in entries)
              if (e.part == part) _entry(e),
            if (part == SettingPart.app) ..._own(),
          ],
        ),
      ('What yfcm may use'.t, null, [for (final MapEntry(key: r, value: a) in rights.entries) _right(r, a)]),
    ];
    final shown = [for (final (title, note, rows) in parts) (title, note, rows.where(_wanted).toList())]
        .where((p) => p.$3.isNotEmpty)
        .toList();
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'Settings'.t,
        maxWidth: 620,
        children: [
          YfField(
            controller: _search,
            hint: 'Search'.t,
            icon: Ph.magnifyingGlass,
            onPage: true,
            trailing: _search.text.isEmpty ? null : YfIconButton(icon: Ph.x, label: 'Clear'.t, onTap: _search.clear),
          ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: YfEmpty(icon: Ph.magnifyingGlass, title: 'Nothing found'.t, detail: 'Try another word.'.t),
            ),
          for (final (title, note, rows) in shown) ...[
            YfSection(title, note: note),
            YfCard.rows([for (final r in rows) r.child]),
          ],
        ],
      ),
    );
  }

  _Row _entry(SettingEntry e) {
    final settings = ref.watch(settingsProvider);
    final title = e.name.t, says = e.says?.t;
    final words = '$title ${e.name} ${says ?? ''} ${e.words} ${e.choices.values.map((c) => c.t).join(' ')}';
    final open = e.open;
    if (open != null) {
      return (
        title: title,
        words: words,
        child: YfRow(icon: e.icon, title: title, detail: says, onTap: () => open(context, ref)),
      );
    }
    final now = e.at(settings);
    if (e.isSwitch) {
      return (
        title: title,
        words: words,
        child: YfSwitchRow(
          icon: e.icon,
          title: title,
          detail: says,
          value: now == true,
          onChanged: (v) => ref.read(settingsProvider.notifier).set(e.setting!, v),
        ),
      );
    }
    return (
      title: title,
      words: words,
      child: YfRow(
        icon: e.icon,
        title: title,
        detail: says,
        trailing: _Value(e.choices[now]!.t),
        onTap: () => unawaited(_choose(e)),
      ),
    );
  }

  Future<void> _choose(SettingEntry e) => showYfSheet<void>(
    context,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        final now = e.at(ref.watch(settingsProvider));
        return _Choices(
          title: e.name.t,
          says: e.says?.t,
          choices: {for (final c in e.choices.entries) c.key: c.value.t},
          now: now,
          onChosen: (v) {
            ref.read(settingsProvider.notifier).set(e.setting!, v);
            Navigator.pop(context);
          },
        );
      },
    ),
  );

  /// What belongs to the app as a whole.
  List<_Row> _own() {
    _Row page(IconData icon, String title, String says, String words, VoidCallback onTap) => (
      title: title.t,
      words: '${title.t} $title ${says.t} $words',
      child: YfRow(icon: icon, title: title.t, detail: says.isEmpty ? null : says.t, onTap: onTap),
    );
    final have = ref.watch(languagesProvider).value ?? const {'en'};
    return [
      if (have.length > 1)
        (
          title: 'Language'.t,
          words: '${'Language'.t} language ${languages.values.join(' ')}',
          child: YfRow(
            icon: Ph.translate,
            title: 'Language'.t,
            trailing: _Value(languages[ref.setting(languageSetting)] ?? 'As the system'.t),
            onTap: () => unawaited(_language(have)),
          ),
        ),
      page(Ph.info, 'About yfcm', 'Version, source and licences.', 'open source mit github update new', () {
        unawaited(context.push('/about'));
      }),
      page(Ph.bug, 'What happened', 'The last lines of the log, to copy for a report.', 'log error fault crash', () {
        unawaited(context.push('/log'));
      }),
      page(
        Ph.arrowCounterClockwise,
        'Everything back to normal',
        'Photos, cameras you made, favourites and groups stay.',
        'reset default clear',
        () => unawaited(_back()),
      ),
    ];
  }

  Future<void> _language(Set<String> have) => showYfSheet<void>(
    context,
    builder: (context) => _Choices(
      title: 'Language'.t,
      choices: {
        '': 'As the system'.t,
        for (final l in languages.entries)
          if (have.contains(l.key)) l.key: l.value,
      },
      now: ref.read(settingsProvider).pick(languageSetting),
      onChosen: (v) {
        ref.remember(languageSetting, v as String);
        Navigator.pop(context);
      },
    ),
  );

  Future<void> _back() async {
    final yes = await showYfSheet<bool>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          YfText('Everything back to normal?'.t, style: YfType.heading.copyWith(color: context.yf.ink)),
          YfText(
            'All settings go back to how they came. Your photos, the cameras you made, favourites and groups stay.'.t,
            style: YfType.body.copyWith(color: context.yf.inkSoft),
          ),
          YfPrimaryButton(label: 'Back to normal'.t, onTap: () => Navigator.pop(context, true)),
          YfQuietButton(label: 'Leave it'.t, onTap: () => Navigator.pop(context, false)),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    ref.read(settingsProvider.notifier).forget([
      for (final e in ref.read(settingEntriesProvider)) ...[?e.setting, ...e.also],
      ...ref.read(quietSettingsProvider),
      languageSetting,
    ]);
    showYfToast(context, 'All settings are as they came.'.t);
  }

  _Row _right(Right r, Answer a) => (
    title: r.title.t,
    words: '${r.title.t} ${r.title} ${r.why.t} allow permission privacy ${a.words.t}',
    child: YfRow(
      icon: r.icon,
      title: r.title.t,
      detail: r.why.t,
      trailing: _Value(a.words.t, warn: a == Answer.no),
      onTap: () => unawaited(ref.read(allowedProvider).open(r)),
    ),
  );
}

/// What is chosen now, at the end of a row.
class _Value extends StatelessWidget {
  const _Value(this.text, {this.warn = false});
  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    // It gets a third of the row, so that a long word in large letters leaves room for the name.
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width.clamp(0, 620) * 0.34),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          Flexible(
            child: YfText(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: YfType.caption.copyWith(color: warn ? p.warn : p.inkSoft),
            ),
          ),
          Icon(Ph.caretRight, size: 16, color: p.inkFaint),
        ],
      ),
    );
  }
}

/// A sheet with a few values, one of them chosen.
class _Choices extends StatelessWidget {
  const _Choices({required this.title, this.says, required this.choices, required this.now, required this.onChosen});
  final String title;
  final String? says;
  final Map<Object, String> choices;
  final Object now;
  final ValueChanged<Object> onChosen;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText(title, style: YfType.heading.copyWith(color: p.ink)),
        if (says != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: YfText(says!, style: YfType.body.copyWith(color: p.inkSoft)),
          ),
        const SizedBox(height: 10),
        for (final c in choices.entries)
          YfPress(
            radius: YfRadii.quiet,
            selected: c.key == now,
            color: c.key == now ? p.accentSoft : null,
            onTap: () => onChosen(c.key),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: YfText(c.value, style: YfType.strong.copyWith(color: c.key == now ? p.accentText : p.ink)),
                  ),
                  SizedBox(height: 24, child: c.key == now ? Icon(Ph.check, size: 20, color: p.accentText) : null),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
