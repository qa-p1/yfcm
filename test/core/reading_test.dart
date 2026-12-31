import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/film/reading.dart';

void main() {
  const text =
      'Good evening, and welcome to our kitchen. Today we bake bread. First we need flour, water and salt. '
      'Then we wait for an hour, and while we wait we clean the table.';

  test('the text follows the voice, word by word', () {
    final r = Reading(text);
    r.hear('good');
    expect(r.at, 1);
    r.hear('good evening and');
    expect(r.at, 3);
    r.hear('good evening and welcome to our kitchen');
    expect(text.substring(0, r.place), endsWith('kitchen.'));
  });

  test('words that were heard wrong do not stop it, and own words do not move it', () {
    final r = Reading(text)..hear('good evening and welcome');
    r.hear('welcome to hour kitchen');
    expect(r.at, 7);
    r.hear('oh I forgot the camera');
    expect(r.at, 7);
    r.hear('today we');
    expect(r.at, 9);
  });

  test('a sentence that was left out is found again', () {
    final r = Reading(text)..hear('today we bake bread');
    final before = r.at;
    r.hear('then we wait for an hour');
    expect(r.at, greaterThan(before + 9));
    expect(text.substring(0, r.place), endsWith('hour,'));
  });

  test('it never goes back, and the end is the end', () {
    final r = Reading(text)..hear('then we wait for an hour and while we wait we clean the table');
    r.hear('we clean the table');
    expect(r.at, r.words.length);
    r.hear('good evening');
    expect(r.at, r.words.length);
    expect(Reading('').place, 0);
    expect(Reading('one two three').seconds(60), 3);
  });

  test('any script', () {
    final r = Reading('नमस्ते दोस्तों, आज हम रोटी बनाते हैं।')..hear('नमस्ते दोस्तों');
    expect(r.at, 2);
  });
}
