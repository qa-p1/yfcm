import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/keys.dart';
import '../core/log.dart';
import '../core/words.dart';
import 'outside.dart';

/// The number in `pubspec.yaml`. A test compares the two.
const version = '1.0.0';

/// What yfcm is, where its source is, and whose work it stands on.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const source = 'https://github.com/qa-p1/yfcm';

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'About yfcm'.t,
        maxWidth: 620,
        children: [
          YfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const YfWordmark('yfcm'),
                    YfText(
                      'Version {number}'.fill({'number': version}),
                      style: YfType.caption.copyWith(color: p.inkSoft),
                    ),
                  ],
                ),
                YfText(
                  'A camera with 88 looks from other times. Free, open, and yours.'.t,
                  style: YfType.body.copyWith(color: p.ink),
                ),
                YfText(
                  'No account, no ads, no counting. Photos stay on this device, and yfcm never goes online by itself.'
                      .t,
                  style: YfType.body.copyWith(color: p.inkSoft),
                ),
              ],
            ),
          ),
          YfCard.rows([
            YfRow(
              icon: Ph.arrowSquareOut,
              title: 'New versions'.t,
              detail: 'Opens the page of yfcm in your browser'.t,
              onTap: () => unawaited(openOutside(context, '$source/releases')),
            ),
            YfRow(
              icon: Ph.code,
              title: 'Source'.t,
              detail: 'Under the MIT licence, in your browser'.t,
              onTap: () => unawaited(openOutside(context, source)),
            ),
            YfRow(
              icon: Ph.certificate,
              title: 'Licences'.t,
              detail: 'Of everything that others made for yfcm'.t,
              onTap: () => unawaited(context.push('/licences')),
            ),
          ]),
        ],
      ),
    );
  }
}

/// One text and all that it stands for.
@immutable
class Licence {
  const Licence(this.names, this.text);
  final List<String> names;
  final String text;
}

/// Those of the Dart packages, which Flutter collects, and of the Rust crates and fonts, which `tool/licences.py` does.
final licencesProvider = FutureProvider<List<Licence>>((ref) async {
  final all = <String, Set<String>>{};
  await for (final l in LicenseRegistry.licenses) {
    (all[l.paragraphs.map((p) => p.text.trim()).join('\n\n')] ??= {}).addAll(l.packages);
  }
  final ours = jsonDecode(await rootBundle.loadString('assets/licences.json')) as List<Object?>;
  for (final e in ours.cast<Map<String, Object?>>()) {
    (all[e['text']! as String] ??= {}).addAll((e['names']! as List<Object?>).cast<String>());
  }
  return [
    for (final e in all.entries)
      Licence(e.value.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())), e.key),
  ]..sort((a, b) => a.names.first.toLowerCase().compareTo(b.names.first.toLowerCase()));
});

class LicencesPage extends ConsumerStatefulWidget {
  const LicencesPage({super.key});

  @override
  ConsumerState<LicencesPage> createState() => _LicencesPageState();
}

class _LicencesPageState extends ConsumerState<LicencesPage> {
  Licence? _open;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final all = ref.watch(licencesProvider).value;
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'Licences'.t,
        maxWidth: 720,
        itemGap: 6,
        itemCount: all?.length ?? 0,
        itemBuilder: (context, i) {
          final l = all![i], open = identical(l, _open);
          return YfCard(
            radius: YfRadii.quiet,
            onTap: () => setState(() => _open = open ? null : l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: YfText(
                        l.names.join(', '),
                        maxLines: open ? null : 2,
                        overflow: open ? null : TextOverflow.ellipsis,
                        style: YfType.strong.copyWith(color: p.ink),
                      ),
                    ),
                    Icon(open ? Ph.caretUp : Ph.caretDown, size: 16, color: p.inkFaint),
                  ],
                ),
                if (open) YfText(l.text, style: YfType.caption.copyWith(color: p.inkSoft)),
              ],
            ),
          );
        },
        children: [
          if (all == null)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    );
  }
}

/// The last lines of what happened, for somebody who wants to report a fault. They leave the device only by hand.
class LogPage extends StatefulWidget {
  const LogPage({super.key});

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  final _lines = Log.lines;

  String get _all => ['yfcm $version, ${defaultTargetPlatform.name}', ..._lines].join('\n');

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'What happened'.t,
        maxWidth: 820,
        bottom: _lines.isEmpty
            ? null
            : YfPrimaryButton(
                label: 'Copy'.t,
                icon: Ph.copy,
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: _all));
                  if (context.mounted) showYfToast(context, 'It is copied.'.t);
                },
              ),
        children: [
          YfText(
            'Lines since this start of yfcm. Nobody sees them unless you send them. They can hold names of files.'.t,
            style: YfType.body.copyWith(color: p.inkSoft),
          ),
          if (_lines.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: YfEmpty(
                icon: Ph.checkCircle,
                title: 'Nothing to tell'.t,
                detail: 'Everything went well since the start.'.t,
              ),
            )
          else
            YfCard(
              child: YfText(
                _lines.join('\n'),
                style: YfType.caption.copyWith(color: p.ink, fontFamily: 'monospace', height: 1.5),
              ),
            ),
        ],
      ),
    );
  }
}
