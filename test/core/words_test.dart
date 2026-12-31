import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yfcm/core/words.dart';

/// Word files that are only there for a test.
class _Files extends CachingAssetBundle {
  _Files(this.files);
  final Map<String, Object> files;

  @override
  Future<ByteData> load(String key) async {
    final f = files[key];
    if (f == null) throw FlutterError('no $key');
    return ByteData.sublistView(utf8.encode(jsonEncode(f)));
  }
}

final _files = _Files({
  'assets/words/hi.json': {
    'Take a photo': 'फ़ोटो लें',
    'Photo {1} of {2}': '{2} में से फ़ोटो {1}',
    'Photo {1}': 'फ़ोटो {1}',
    '{name} is among your cameras.': '{name} आपके कैमरों में है।',
    '{n} photos': {'one': '{n} फ़ोटो', 'other': '{n} फ़ोटो'},
  },
  'assets/words/ar.json': {
    '{n} photos': {
      'zero': 'لا صور',
      'one': 'صورة واحدة',
      'two': 'صورتان',
      'few': '{n} صور',
      'many': '{n} صورة',
      'other': '{n} صورة',
    },
  },
  'assets/words/ru.json': {
    '{n} photos': {'one': '{n} снимок', 'few': '{n} снимка', 'many': '{n} снимков', 'other': '{n} снимка'},
  },
});

Future<void> _speak(String language) async => Words.now = await Words.read(language, from: _files);

void main() {
  tearDown(() => Words.now = Words.english);

  String photos(int n) => several(n, '{n} photo', '{n} photos');

  test('a text with something in it is found by its shape, and the longest shape wins', () async {
    await _speak('hi');
    expect('Photo 3 of 12'.t, '12 में से फ़ोटो 3');
    expect('Photo 3'.t, 'फ़ोटो 3');
    expect('Ruby 3'.t, 'Ruby 3');
    expect('12 photos'.t, '12 फ़ोटो');
    await _speak('ar');
    expect('2 photos'.t, 'صورتان');
    Words.now = Words.english;
    expect('Photo 3 of 12'.t, 'Photo 3 of 12');
  });

  test('English is its own key and needs no file', () {
    expect('Take a photo'.t, 'Take a photo');
    expect('{name} is among your cameras.'.fill({'name': 'Ruby'}), 'Ruby is among your cameras.');
    expect([photos(0), photos(1), photos(2), photos(1200)], ['0 photos', '1 photo', '2 photos', '1,200 photos']);
  });

  test('another language comes from its file, and what is missing stays English', () async {
    await _speak('hi');
    expect('Take a photo'.t, 'फ़ोटो लें');
    expect('{name} is among your cameras.'.fill({'name': 'Ruby'}), 'Ruby आपके कैमरों में है।');
    expect('Not in the file'.t, 'Not in the file');
    expect(Words.now.leftwards, isFalse);
  });

  test('forms of a number are those of the language', () async {
    await _speak('ru');
    expect([1, 3, 5, 21, 22, 11].map(photos), [
      '1 снимок',
      '3 снимка',
      '5 снимков',
      '21 снимок',
      '22 снимка',
      '11 снимков',
    ]);
    await _speak('ar');
    expect(photos(2), 'صورتان');
    expect(photos(0), 'لا صور');
    expect(Words.now.leftwards, isTrue);
  });

  test('a file that is broken or not there leaves English', () async {
    expect((await Words.read('xx', from: _files)).language, 'en');
  });

  test('the system says which language, and the person has the last word', () {
    const have = {'en', 'hi', 'pt'};
    expect(Words.choose('', const [Locale('hi', 'IN'), Locale('en')], have), 'hi');
    expect(Words.choose('', const [Locale('sv'), Locale('pt', 'BR')], have), 'pt');
    expect(Words.choose('', const [Locale('sv')], have), 'en');
    expect(Words.choose('hi', const [Locale('en')], have), 'hi');
    // The file of a language that was chosen once is gone.
    expect(Words.choose('ta', const [Locale('hi')], have), 'hi');
  });

  test('numbers and days', () async {
    expect(numberSaid(1234.5), '1,234.5');
    expect(daySaid(DateTime(2026, 12, 31)), 'December 31, 2026');
  });

  testWidgets('words change on every page while the app runs', (t) async {
    final page = StatefulBuilder(builder: (_, _) => const _Page());
    await t.pumpWidget(MaterialApp(home: page));
    expect(find.text('Take a photo'), findsOneWidget);
    await t.runAsync(() => _speak('hi'));
    rebuildAll(t.element(find.byType(MaterialApp)));
    await t.pump();
    expect(find.text('फ़ोटो लें'), findsOneWidget);
  });

  test('every file fits: known keys of a number, the same places to fill, and nothing left empty', () {
    for (final f in Directory('assets/words').listSync().whereType<File>()) {
      expect(wrongIn(jsonDecode(f.readAsStringSync()) as Map<String, Object?>), isEmpty, reason: f.path);
    }
    expect(
      wrongIn({
        '{n} photos': {'other': 'photos'},
        'a {b}': 'a',
        'c': '',
      }),
      hasLength(3),
    );
  });
}

/// Never built again by itself, because it is constant.
class _Page extends StatelessWidget {
  const _Page();
  @override
  Widget build(BuildContext context) => Text('Take a photo'.t);
}
