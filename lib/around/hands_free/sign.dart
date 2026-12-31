import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/settings.dart';
import '../../core/settings_list.dart';
import '../../core/widgets/glass.dart';
import '../../core/words.dart';
import '../allowed.dart';
import 'hands_free.dart';
import 'senses.dart';

const _icons = {Sense.smile: Ph.smiley, Sense.hand: Ph.hand, Sense.word: Ph.microphone};

/// Over the live picture while yfcm looks or listens, so that nobody forgets it.
class HandsFreeSign extends ConsumerWidget {
  const HandsFreeSign({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Under the roll or the shelf nobody expects a photo.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return const SizedBox();
    final s = ref.watch(handsFreeProvider), p = context.yf;
    if (s.on.isEmpty) return const SizedBox();
    if (s.deaf) {
      return Tap(
        label: 'Allow the microphone'.t,
        onTap: () => unawaited(ref.read(allowedProvider).open(Right.microphone)),
        child: Glass(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: YfText(
            'yfcm may not listen. Tap to allow the microphone.'.t,
            textAlign: TextAlign.center,
            style: YfType.small.copyWith(color: p.ink),
          ),
        ),
      );
    }
    final says = [
      if (s.on.contains(Sense.smile)) 'Shoots when everyone smiles.'.t,
      if (s.on.contains(Sense.hand)) 'Raise a hand for a photo in three seconds.'.t,
      if (s.on.contains(Sense.word)) '${'Say this word for a photo:'.t} ${s.word}',
    ].join(' ');
    return Semantics(
      label: YfWords.of(says),
      excludeSemantics: true,
      child: Tooltip(
        message: YfWords.say(says),
        triggerMode: TooltipTriggerMode.tap,
        child: Glass(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              for (final o in Sense.values)
                if (s.on.contains(o)) Icon(_icons[o], size: 18, color: p.ink),
            ],
          ),
        ),
      ),
    );
  }
}

bool _has(WidgetRef ref, Sense s) => ref.watch(sensesHereProvider).value?.contains(s) ?? false;

/// Rows for the page of settings, only for what the device can.
List<SettingEntry> handsFreeSettings() => [
  SettingEntry.choice(
    part: SettingPart.shooting,
    name: 'Smile',
    says: 'Shoots when everyone smiles.',
    words: 'face laugh hands free automatic',
    icon: Ph.smiley,
    setting: smileSetting,
    choices: const {true: 'On', false: 'Off'},
    here: (ref) => _has(ref, Sense.smile),
  ),
  SettingEntry.choice(
    part: SettingPart.shooting,
    name: 'Raised hand',
    says: 'Hold up an open hand for a photo in three seconds.',
    words: 'wave palm gesture hands free timer',
    icon: Ph.hand,
    setting: handSetting,
    choices: const {true: 'On', false: 'Off'},
    here: (ref) => _has(ref, Sense.hand),
  ),
  SettingEntry.page(
    part: SettingPart.shooting,
    name: 'A word',
    says: 'Say it and yfcm shoots. It is understood on this device.',
    words: 'voice speech speak listen cheese microphone hands free',
    icon: Ph.microphone,
    open: (context, _) => unawaited(showYfSheet<void>(context, builder: (_) => const WordSheet())),
    here: (ref) => _has(ref, Sense.word),
    also: const [wordOnSetting, wordSetting],
  ),
];

/// Turns the ears on and takes the word.
class WordSheet extends ConsumerStatefulWidget {
  const WordSheet({super.key});

  @override
  ConsumerState<WordSheet> createState() => _WordSheetState();
}

class _WordSheetState extends ConsumerState<WordSheet> {
  late final TextEditingController _word;

  @override
  void initState() {
    super.initState();
    _word = TextEditingController(text: ref.read(settingsProvider).pick(wordSetting));
  }

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  /// Short words are heard everywhere.
  static bool _good(String s) => s.trim().runes.length >= 3;

  @override
  Widget build(BuildContext context) {
    final p = context.yf, on = ref.watch(settingsProvider.select((s) => s.pick(wordOnSetting)));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText('A word'.t, style: YfType.heading.copyWith(color: p.ink)),
        const SizedBox(height: 6),
        YfText(
          'yfcm listens only while the camera is open and this is on. Nothing is kept and nothing leaves this device.'
              .t,
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        const SizedBox(height: 14),
        YfSwitchRow(
          icon: Ph.microphone,
          title: 'Listen for it'.t,
          value: on,
          onChanged: (v) => ref.read(settingsProvider.notifier).set(wordOnSetting, v),
        ),
        const SizedBox(height: 10),
        YfField(
          controller: _word,
          hint: 'The word'.t,
          icon: Ph.chatText,
          onChanged: (s) {
            setState(() {});
            if (_good(s)) ref.read(settingsProvider.notifier).set(wordSetting, s.trim());
          },
        ),
        if (!_good(_word.text)) ...[
          const SizedBox(height: 8),
          YfText('Take one with three letters or more.'.t, style: YfType.small.copyWith(color: p.inkSoft)),
        ],
      ],
    );
  }
}
