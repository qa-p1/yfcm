import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/place.dart' show placeSetting;
import '../core/originals.dart';
import '../core/settings_list.dart';
import 'word.dart';

List<SettingEntry> rollSettings() => [
  SettingEntry.page(
    part: SettingPart.photos,
    name: 'Room',
    says: 'What takes how much, and which originals stay.',
    words: 'storage space size originals free clean',
    icon: Ph.chartDonut,
    open: (context, _) => unawaited(context.push('/room')),
    also: const [originalsSetting],
  ),
  SettingEntry.page(
    part: SettingPart.photos,
    name: 'Places',
    says: 'Whether photos remember where they were taken, and the map.',
    words: 'location gps map position',
    icon: Ph.mapTrifold,
    open: (context, _) => unawaited(context.push('/places')),
    also: const [placeSetting],
  ),
  SettingEntry.page(
    part: SettingPart.photos,
    name: 'Private album',
    says: 'Locked with your code, or your face or finger.',
    words: 'secret lock hide password',
    icon: Ph.lockKey,
    open: (context, _) => unawaited(context.push('/private')),
  ),
  SettingEntry.page(
    part: SettingPart.devices,
    name: 'Between devices',
    says: 'Photos with their looks to your computer or phone, over your own network.',
    words: 'send transfer wifi computer airdrop',
    icon: Ph.devices,
    open: (context, _) => unawaited(context.push('/near')),
  ),
  const SettingEntry.choice(
    part: SettingPart.games,
    name: 'Word of the day',
    says: 'One word for a photo each day. It stands in the roll and never sends a message.',
    words: 'challenge prompt idea',
    icon: Ph.textAa,
    setting: wordSetting,
    choices: {true: 'On', false: 'Off'},
  ),
];
