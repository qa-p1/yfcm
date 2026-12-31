import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/closet.dart';
import '../core/place.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/words_of_time.dart';

/// How the roll is put in order.
enum SortBy {
  day('Day'),
  camera('Camera'),
  look('Look'),
  place('Place'),
  heart('Heart');

  const SortBy(this.words);
  final String words;
}

const sortSetting = Setting('sort', 'day');

/// The kinds of cameras, for the order by look.
const lookNames = {
  'compact': 'Compact cameras',
  'phone': 'Phones',
  'film': 'Film',
  'disposable': 'One use',
  'toy': 'Toy cameras',
  'instant': 'Instant',
  'mono': 'Black and white',
  'medium': 'Large film',
  'special': 'Special',
  'video': 'Video',
  'found': 'Found',
  'own': 'Your own cameras',
};

/// Photos under one heading.
@immutable
class Group {
  const Group(this.name, this.shots);
  final String name;
  final List<Shot> shots;
}

/// Puts photos under their headings. They stay in their order, and the headings follow the newest photo of each.
List<Group> sorted(
  List<Shot> shots,
  SortBy by, {
  String Function(String camera)? cameraName,
  String? Function(String camera)? kindOf,
  String Function(Spot at)? placeName,
  DateTime? now,
}) {
  final out = <String, List<Shot>>{};
  for (final s in shots) {
    final name = switch (by) {
      SortBy.day => dayWords(s.taken, now: now),
      SortBy.camera => s.camera == 'none' ? 'Without a camera' : cameraName?.call(s.camera) ?? s.camera,
      SortBy.look => lookNames[kindOf?.call(s.camera)] ?? 'As they were',
      SortBy.place => switch (s.spot) {
        final at? => placeName?.call(at) ?? at.words,
        null => 'Without a place',
      },
      SortBy.heart => s.heart ? 'With a heart' : 'The others',
    };
    (out[name] ??= []).add(s);
  }
  // What has no place or no heart comes last, however new it is.
  final last = switch (by) {
    SortBy.place => 'Without a place',
    SortBy.heart => 'The others',
    _ => null,
  };
  return [
    for (final e in out.entries)
      if (e.key != last) Group(e.key, e.value),
    if (out[last] case final rest?) Group(last!, rest),
  ];
}

/// The order that is on. By place only while places are on.
final sortProvider = Provider<SortBy>((ref) {
  final by = SortBy.values.asNameMap()[ref.watch(settingsProvider.select((s) => s.pick(sortSetting)))] ?? SortBy.day;
  return by == SortBy.place && !ref.watch(settingsProvider.select((s) => s.pick(placeSetting))) ? SortBy.day : by;
});

/// The kind of a camera by its id, also for a version of one.
final kindOfProvider = Provider<String? Function(String)>((ref) {
  final all = ref.watch(cameraByIdProvider);
  return (id) => (all[id] ?? all[id.split('~').first])?.group;
});
