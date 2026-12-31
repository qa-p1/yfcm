import 'package:flutter/foundation.dart';

import '../core/moving.dart';
import '../core/seen.dart';
import '../core/shots.dart';
import '../core/words_of_time.dart';
import 'sorting.dart';

/// Everything about one photo that somebody may type.
@immutable
class Findable {
  const Findable(this.shot, this.words, this.names);

  /// Single words, small.
  final Set<String> words;

  /// Names of more than one word, small: albums, places.
  final List<String> names;
  final Shot shot;
}

const _days = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

/// Words that mean the same here, so that each finds the others.
const _same = [
  {'face', 'faces', 'people', 'person', 'portrait', 'selfie'},
  {'film', 'films', 'video', 'videos', 'movie'},
  {'grey', 'gray', 'silver'},
  {'violet', 'purple'},
  {'teal', 'turquoise', 'cyan'},
  {'pink', 'rose'},
  {'dark', 'night'},
  {'bright', 'light', 'sunny'},
  {'heart', 'hearts', 'favourite', 'favourites', 'favorite', 'favorites', 'liked'},
  {'dog', 'puppy'},
  {'cat', 'kitten'},
  {'food', 'meal', 'dish'},
  {'sea', 'ocean', 'beach', 'coast'},
  {'mountain', 'mountains', 'hill'},
  {'tree', 'trees', 'forest', 'wood'},
  {'car', 'cars', 'vehicle'},
  {'flower', 'flowers', 'blossom'},
  {'house', 'building', 'architecture'},
  {'water', 'lake', 'river'},
];

const _empty = {
  'a',
  'an',
  'and',
  'at',
  'from',
  'in',
  'of',
  'on',
  'the',
  'with',
  'my',
  'photo',
  'photos',
  'picture',
  'pictures',
};

List<String> wordsOf(String s) => [
  for (final w in s.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
    if (w.isNotEmpty) w,
];

/// Collects what is known of a photo. `town` is the name of its place.
Findable findable(Shot s, {Seen? seen, String? cameraName, String? kind, String? town, DateTime? now}) {
  final t = s.taken, n = now ?? DateTime.now();
  final ago = DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  final grey = seen?.grey ?? kind == 'mono';
  return Findable(
    s,
    {
      '${t.year}',
      '${t.day}',
      monthNames[t.month - 1].toLowerCase(),
      _days[t.weekday - 1],
      if (t.weekday > 5) 'weekend',
      if (ago == 0) 'today',
      if (ago == 1) 'yesterday',
      if (t.hour >= 5 && t.hour < 11) 'morning',
      if (t.hour >= 17 && t.hour < 22) 'evening',
      if (t.hour >= 21 || t.hour < 5) 'night',
      ...wordsOf(cameraName ?? s.camera),
      ...wordsOf(lookNames[kind] ?? ''),
      if (s.heart) 'heart',
      if (s.isFilm) 'film',
      if (s.isPage) ...{'page', 'collage'},
      if ((s.ratio - 1).abs() < 0.03) 'square',
      if (s.ratio < 0.97) ...{'tall', 'upright'},
      if (s.ratio > 1.03) 'wide',
      if (s.ratio > 2 || s.ratio < 0.5) 'panorama',
      if (grey) ...{'black', 'white', 'monochrome'},
      if (seen != null) ...{
        if (!grey)
          // A colour counts when it takes a good part, or when it is loud: a red coat on a grey street is a red photo.
          for (final MapEntry(:key, :value) in seen.colours.entries)
            if (value >= (const {'grey', 'black', 'white', 'brown'}.contains(key) ? 0.3 : 0.08)) key,
        if (seen.dark) 'dark',
        if (seen.bright) 'bright',
        if (seen.sky >= 0.18) 'sky',
        if ((seen.faces ?? 0) > 0) 'face',
        if ((seen.faces ?? 0) > 2) 'group',
        for (final w in seen.words) ...wordsOf(w),
      },
      ...wordsOf(town ?? ''),
      for (final a in s.albums) ...wordsOf(a),
    },
    [for (final a in s.albums) a.toLowerCase(), ?town?.toLowerCase()],
  );
}

/// The photos that fit all the words. A word may be typed only in part. A number is a year or a day, never a piece of one.
List<Shot> found(List<Findable> all, String typed) {
  final whole = typed.trim().toLowerCase();
  final asked = [
    for (final w in wordsOf(typed))
      if (!_empty.contains(w)) w,
  ];
  if (asked.isEmpty) return const [];
  final each = [
    for (final w in asked)
      (
        w,
        {
          for (final s in _same)
            if (s.contains(w)) ...s,
        },
        int.tryParse(w) != null,
      ),
  ];
  return [
    for (final f in all)
      if (f.names.contains(whole) ||
          each.every(
            (e) =>
                f.words.contains(e.$1) ||
                e.$2.any(f.words.contains) ||
                (!e.$3 && e.$1.length > 1 && f.words.any((w) => w.startsWith(e.$1))),
          ))
        f.shot,
  ];
}

/// What can be asked for with one tap: the words that are true for some of the photos, with how many, in the order of use.
List<(String, int)> offers(List<Findable> all) {
  final many = <String, int>{};
  for (final f in all) {
    for (final w in f.words) {
      many[w] = (many[w] ?? 0) + 1;
    }
  }
  const good = [
    'heart', 'face', 'sky', 'night', 'morning', 'evening', 'weekend', 'dark', 'bright', 'film', 'panorama', //
    'red', 'orange', 'yellow', 'green', 'teal', 'blue', 'violet', 'pink', 'brown',
  ];
  return [
    for (final w in good)
      if ((many[w] ?? 0) > 0 && many[w]! < all.length) (w, many[w]!),
  ];
}
