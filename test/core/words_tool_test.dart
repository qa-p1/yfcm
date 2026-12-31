import 'package:flutter_test/flutter_test.dart';

import '../../tool/words.dart';

void main() {
  test('finds what a person reads, and knows what is wrapped', () {
    final all = textsIn('a.dart', r'''
import 'dart:io'; // 'Not this one'
const s = Setting('language', 'Not this');
final a = Text('Take a photo'.t), b = Text('Not yet');
final c = '{name} is new.'.fill({'name': x['Some Key']});
final d = several(n, '{n} photo', '{n} photos');
final e = 'One and ${a.b({'x': 1})} more, '
    'and so on';
Log.say('This is for the log');
final f = 'shots/2026', g = 'ruby', h = "It's here".t;
''');
    expect(
      [for (final t in all) (t.line, t.text, t.wrapped, t.places)],
      [
        (3, 'Take a photo', true, false),
        (3, 'Not yet', false, false),
        (4, '{name} is new.', true, false),
        (5, '{n} photo', true, false),
        (5, '{n} photos', true, false),
        (6, 'One and {} more, and so on', false, true),
        (9, "It's here", true, false),
      ],
    );
  });
}
