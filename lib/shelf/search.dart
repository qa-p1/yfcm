import '../core/cameras.dart';

/// The groups of the file, in the order of the shelf.
const kinds = <String, String>{
  'compact': 'Compact',
  'phone': 'Phone',
  'film': 'Film',
  'disposable': 'One use',
  'toy': 'Toy', //
  'instant': 'Instant',
  'mono': 'Black and white',
  'medium': 'Large film',
  'special': 'Special',
  'video': 'Video',
  'found': 'Found', 'own': 'Your own',
};

/// What people call a group and what the file does not say.
const _more = <String, String>{
  'compact': 'digicam digital camera pocket',
  'phone': 'mobile telephone digital',
  'film': 'analogue analog 35 mm negative',
  'disposable': 'single throwaway analogue film',
  'toy': 'plastic analogue film',
  'instant': 'print paper analogue film',
  'mono': 'monochrome bw b&w analogue film grey',
  'medium': 'medium format analogue film',
  'special': 'strange fun',
  'video': 'movie film moving camcorder',
};

/// Words that say the same, so that each is found by the others.
const _same = [
  {'food', 'eat', 'meal', 'dinner', 'restaurant', 'table', 'cafe', 'coffee'},
  {'night', 'dark', 'evening', 'concert'},
  {'portrait', 'people', 'skin', 'face', 'selfie'},
  {'sea', 'beach', 'ocean', 'water', 'holiday'},
  {'nature', 'landscape', 'outside', 'mountains', 'forest', 'trees'},
  {'party', 'friends', 'club'},
  {'street', 'city', 'urban', 'town'},
  {'soft', 'dreamy', 'gentle', 'romantic'},
  {'warm', 'golden', 'sunny'},
  {'cool', 'cold'},
  {'strong', 'vivid', 'loud', 'colourful', 'colorful', 'bold'},
  {'old', 'antique', 'vintage'},
  {'violet', 'purple', 'lilac'},
  {'grey', 'gray'},
  {'colour', 'color'},
  {'silver', 'chrome'},
];

String _plain(String s) => s.toLowerCase().replaceAll('é', 'e');
List<String> _words(String s) => [
  for (final w in _plain(s).split(RegExp(r'[^a-z0-9&]+')))
    if (w.isNotEmpty) w,
];

class _Entry {
  _Entry(Camera c)
    : name = _words(c.name),
      words = {..._words(c.words), ..._words(kinds[c.group] ?? ''), ..._words(_more[c.group] ?? '')},
      note = _words('${c.note} ${c.body.special} ${c.body.material}').toSet(),
      year = c.year;
  final List<String> name;
  final Set<String> words;
  final Set<String> note;
  final int year;

  /// How well one word fits: 0 is not at all.
  int fits(String w, Set<String> alike) {
    if (name.any((n) => n == w)) return 100;
    if (name.any((n) => n.startsWith(w))) return 80;
    final years = _years(w);
    if (years != null) return year >= years.$1 && year <= years.$2 ? 60 : 0;
    if (words.contains(w)) return 50;
    if (alike.any(words.contains)) return 40;
    if (w.length > 1 && words.any((x) => x.startsWith(w))) return 30;
    if (note.contains(w)) return 20;
    if (w.length > 2 && note.any((x) => x.startsWith(w))) return 10;
    return 0;
  }

  /// `1986`, `198`, `80s` and `1980s`.
  static (int, int)? _years(String w) {
    final m = RegExp(r'^(\d{2}|\d{4})s$').firstMatch(w);
    if (m != null) {
      var d = int.parse(m[1]!);
      if (d < 100) d += d < 30 ? 2000 : 1900;
      return (d, d + 9);
    }
    if (!RegExp(r'^(1[89]|20)\d{0,2}$').hasMatch(w)) return null;
    final low = int.parse(w.padRight(4, '0')), high = int.parse(w.padRight(4, '9'));
    return (low, high);
  }
}

final _entries = Expando<_Entry>();

/// The cameras that fit what was typed, the best ones first. Each word has to fit in some way.
List<Camera> search(List<Camera> all, String typed) {
  final asked = [
    for (final w in _words(typed))
      if (!const {'and', 'the', 'a', 'of', 'with', 'for'}.contains(w)) w,
  ];
  if (asked.isEmpty) return all;
  final found = <(Camera, int, int)>[];
  for (final (i, c) in all.indexed) {
    final e = _entries[c] ??= _Entry(c);
    var sum = 0;
    for (final w in asked) {
      final alike = {
        for (final s in _same)
          if (s.contains(w)) ...s,
      };
      final f = e.fits(w, alike);
      if (f == 0) {
        sum = -1;
        break;
      }
      sum += f;
    }
    if (sum >= 0) found.add((c, sum, i));
  }
  found.sort((a, b) => a.$2 == b.$2 ? a.$3.compareTo(b.$3) : b.$2.compareTo(a.$2));
  return [for (final f in found) f.$1];
}
