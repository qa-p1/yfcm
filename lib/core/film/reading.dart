import 'dart:math';

/// A text to be read aloud, cut into words, and where the voice is in it.
class Reading {
  Reading(String text)
    : words = [for (final m in RegExp(r'\S+').allMatches(text)) (from: m.start, to: m.end, heard: _plain(m.group(0)!))];

  /// Where each word stands in the text, and how it sounds.
  final List<({int from, int to, String heard})> words;

  /// The next word that is expected.
  int at = 0;

  static final _signs = RegExp(r"[^\p{L}\p{N}\p{M}]", unicode: true);
  static String _plain(String w) => w.toLowerCase().replaceAll(_signs, '');

  /// How alike two words are, from 0 to 1. What is heard often lacks an ending.
  static double _alike(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0;
    if (a == b) return 1;
    var row = [for (var i = 0; i <= b.length; i++) i];
    for (var i = 1; i <= a.length; i++) {
      final next = [i];
      for (var j = 1; j <= b.length; j++) {
        next.add([row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)].reduce(min));
      }
      row = next;
    }
    return 1 - row.last / max(a.length, b.length);
  }

  /// The system heard these words, the newest last. Somebody who leaves a sentence out is found again a little further on,
  /// and somebody who says something of their own stays where they are.
  void hear(String said) {
    final last = [
      for (final w in said.split(RegExp(r'\s+')))
        if (_plain(w).isNotEmpty) _plain(w),
    ];
    if (last.isEmpty || at >= words.length) return;
    final tail = last.sublist(max(0, last.length - 4));
    var best = 0.0, to = at;
    // From two words back to forty ahead. A jump far ahead needs more words that fit.
    for (var end = max(0, at - 2); end < min(words.length, at + 40); end++) {
      var fit = 0.0;
      for (var k = 0; k < tail.length; k++) {
        final i = end - k;
        if (i < 0) break;
        fit += _alike(words[i].heard, tail[tail.length - 1 - k]) > 0.65 ? 1 : 0;
      }
      final far = max(0, end - at);
      final need = far < 3 ? 1.0 : (far < 10 ? 2.0 : 3.0);
      final how = fit - far * 0.02;
      if (fit >= min(need, tail.length.toDouble() + (far < 3 ? 0 : 1)) && how > best) {
        best = how;
        to = end + 1;
      }
    }
    if (best > 0 && to > at) at = to;
  }

  /// The place in the text up to which it was read.
  int get place => words.isEmpty ? 0 : (at == 0 ? 0 : words[at - 1].to);

  /// Seconds for all of it at so many words in a minute.
  double seconds(num pace) => pace <= 0 ? 0 : words.length / pace * 60;
}
