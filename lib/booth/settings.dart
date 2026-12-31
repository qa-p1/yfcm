import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/settings_list.dart';
import 'booth_run.dart';
import 'print_page.dart';

List<SettingEntry> boothSettings() => [
  SettingEntry.page(
    part: SettingPart.games,
    name: 'Photo booth',
    says: 'Strips of photos, with their size, paper and words.',
    words: 'party strip printer collage',
    icon: Ph.rows,
    open: (context, _) => unawaited(context.push('/booth')),
    also: const [
      boothSize,
      boothSeconds,
      boothPaper,
      boothPattern,
      boothWords,
      boothMoves,
      printPaper,
      printCuts,
      printFill,
    ],
  ),
];
