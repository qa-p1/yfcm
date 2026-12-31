import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/seen.dart';
import '../core/shots.dart';

/// One photo, ready to be compared.
@immutable
class _Sign {
  const _Sign(this.at, this.a, this.b, this.fields, this.minutes);
  final int at;
  final int a;
  final int b;
  final Uint8List fields;
  final int minutes;
}

int _ones(int v) {
  var n = 0;
  for (var i = 0; i < 4; i++) {
    var x = (v >>> (i * 16)) & 0xFFFF;
    x = x - ((x >> 1) & 0x5555);
    x = (x & 0x3333) + ((x >> 2) & 0x3333);
    x = (x + (x >> 4)) & 0x0F0F;
    n += (x + (x >> 8)) & 0x1F;
  }
  return n;
}

int _bits(_Sign x, _Sign y) => _ones(x.a ^ y.a) + _ones(x.b ^ y.b);

double _colours(_Sign x, _Sign y) {
  if (x.fields.length != y.fields.length || x.fields.isEmpty) return 255;
  var sum = 0;
  for (var i = 0; i < x.fields.length; i++) {
    sum += (x.fields[i] - y.fields[i]).abs();
  }
  return sum / x.fields.length;
}

/// Photos of one thing: the same file twice, or taken shortly after each other with hardly a change. Each group has the one
/// to keep first: with a heart, else the sharpest. Groups come in the order of the roll.
List<List<Shot>> doubles(List<Shot> shots, Map<String, Seen> seen) {
  final all = <_Sign>[];
  for (final (i, s) in shots.indexed) {
    final e = seen[s.id];
    // An empty picture looks like every other empty one.
    if (e == null || e.sign.length != 32 || s.isFilm || e.spread < 0.02) continue;
    int part(int from) => int.parse(e.sign.substring(from, from + 8), radix: 16);
    all.add(
      _Sign(
        i,
        part(0) << 32 | part(8),
        part(16) << 32 | part(24),
        base64Decode(e.fields),
        s.taken.millisecondsSinceEpoch ~/ 60000,
      ),
    );
  }
  final group = {for (final s in all) s.at: s.at};
  int top(int i) => group[i] == i ? i : group[i] = top(group[i]!);
  void join(_Sign x, _Sign y) => group[top(x.at)] = top(y.at);

  // The same picture, whenever it was: with at most seven bits of difference one of eight parts is the same in both, so
  // only photos with such a part are compared.
  final parts = <int, List<_Sign>>{};
  for (final s in all) {
    for (var k = 0; k < 8; k++) {
      final bits = ((k < 4 ? s.a : s.b) >>> (k % 4 * 16)) & 0xFFFF;
      final same = parts[k << 16 | bits] ??= [];
      // A flat part is the same in thousands of photos and says nothing.
      if (same.length < 200) {
        for (final o in same) {
          if (_bits(s, o) <= 7 && _colours(s, o) < 10) join(s, o);
        }
      }
      same.add(s);
    }
  }
  // Nearly the same picture, a moment later.
  final byTime = [...all]..sort((a, b) => a.minutes.compareTo(b.minutes));
  for (var i = 0; i < byTime.length; i++) {
    for (var j = i + 1; j < byTime.length && j < i + 40 && byTime[j].minutes - byTime[i].minutes <= 3; j++) {
      if (_bits(byTime[i], byTime[j]) <= 16 && _colours(byTime[i], byTime[j]) < 16) join(byTime[i], byTime[j]);
    }
  }
  final groups = <int, List<Shot>>{};
  for (final s in all) {
    (groups[top(s.at)] ??= []).add(shots[s.at]);
  }
  double soft(Shot s) => switch (seen[s.id]!.edge) {
    0 => 99,
    final e => e,
  };
  return [
    for (final g in groups.values)
      if (g.length > 1)
        g..sort((a, b) {
          if (a.heart != b.heart) return a.heart ? -1 : 1;
          return soft(a).compareTo(soft(b));
        }),
  ];
}

/// Photos in which nothing is sharp. One with a heart is meant that way.
List<Shot> blurred(List<Shot> shots, Map<String, Seen> seen, double limit) => [
  for (final s in shots)
    if (!s.heart && !s.isFilm && s.rest['page'] == null && (seen[s.id]?.edge ?? 0) > limit) s,
];
