import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/noted.dart';

void main() {
  const facts = {
    'taken': '2026:12:30 20:15:00',
    'make': 'Acme',
    'model': 'One',
    'place': [22.71961, 75.85773],
    'iso': 100,
  };

  test('nothing changed leaves nothing in the recipe', () {
    expect(notedOf(facts, wordsOf(facts, null), noLight: false), null);
  });

  test('only what differs is kept, and an empty word takes the one of the camera out', () {
    final said = notedOf(facts, {
      ...wordsOf(facts, null),
      Fact.artist: ' Somebody ',
      Fact.model: '',
      Fact.taken: '2026-12-31 08:05',
      Fact.place: '',
      Fact.note: '',
    }, noLight: true);
    expect(said, {
      'artist': 'Somebody',
      'model': '',
      'taken': '2026:12:31 08:05:00',
      'place': <double>[],
      'no_light': true,
    });
    // And it reads back as it was written.
    final words = wordsOf(facts, said);
    expect(words[Fact.artist], 'Somebody');
    expect(words[Fact.model], '');
    expect(words[Fact.taken], '2026-12-31 08:05:00');
    expect(words[Fact.place], '');
    expect(words[Fact.make], 'Acme');
    expect(notedOf(facts, words, noLight: true), said);
  });

  test('times and places are read as people write them', () {
    expect(readTaken('2026-12-31 08:05:09'), '2026:12:31 08:05:09');
    expect(readTaken('2026:12:31 8:05'), '2026:12:31 08:05:00');
    expect(readTaken('2026-02-30 08:05'), null);
    expect(readTaken('yesterday'), null);
    expect(readPlace('22.7196, 75.8577'), [22.7196, 75.8577]);
    expect(readPlace('-33.9 18.4'), [-33.9, 18.4]);
    expect(readPlace('91, 0'), null);
    expect(readPlace('here'), null);
  });

  test('what cannot be read is said and not written', () {
    expect(wrongFacts({Fact.taken: 'soon', Fact.place: '1,2'}), {Fact.taken});
    expect(wrongFacts({Fact.taken: '', Fact.place: 'x'}), {Fact.place});
  });

  test('a name for every new photo', () {
    expect(signed(const {}), null);
    expect(signed(const {'artistLine': 'Me', 'copyrightLine': ' '}), {'artist': 'Me'});
  });
}
