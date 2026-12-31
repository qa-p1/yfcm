import 'settings.dart';

/// The data of a file that a person can change. The names are those of the part `data` of a recipe.
enum Fact {
  taken('Taken', 'Year-month-day hour:minute'),
  artist('Name', 'Who took it'),
  copyright('Copyright', 'For example © 2026 and a name'),
  note('Note', 'A few words about it'),
  place('Place', 'Degrees north, degrees east'),
  make('Camera maker', 'None'),
  model('Camera', 'None'),
  lens('Lens', 'None');

  const Fact(this.label, this.hint);
  final String label;
  final String hint;
}

/// Goes into every new photo. Empty writes nothing.
const artistLine = Setting('artistLine', '');
const copyrightLine = Setting('copyrightLine', '');

/// What every new recipe gets as its part `data`.
Map<String, dynamic>? signed(Map<String, Object?> settings) {
  final artist = settings.pick(artistLine).trim(), copyright = settings.pick(copyrightLine).trim();
  if (artist.isEmpty && copyright.isEmpty) return null;
  return {if (artist.isNotEmpty) 'artist': artist, if (copyright.isNotEmpty) 'copyright': copyright};
}

String _words(Fact f, Object? value) => switch (value) {
  final List<Object?> l when l.length == 2 => l.map((n) => (n! as num).toStringAsFixed(5)).join(', '),
  final String s when f == Fact.taken && s.length >= 10 =>
    '${s.substring(0, 10).replaceAll(':', '-')}${s.substring(10)}',
  final String s => s,
  _ => '',
};

/// The words in the fields: what the person said, or else what the camera wrote.
Map<Fact, String> wordsOf(Map<String, Object?> facts, Map<String, Object?>? own) => {
  for (final f in Fact.values) f: _words(f, own?[f.name] ?? facts[f.name]),
};

/// `2026:12:30 20:15:00` as files want it, or null when it is no time.
String? readTaken(String words) {
  final m = RegExp(r'^(\d{4})[-:./](\d{1,2})[-:./](\d{1,2})[ T]+(\d{1,2}):(\d{2})(?::(\d{2}))?$')
      .firstMatch(words.trim());
  if (m == null) return null;
  final [y, mo, d, h, mi, s] = [for (var i = 1; i <= 6; i++) int.parse(m[i] ?? '0')];
  final t = DateTime.utc(y, mo, d, h, mi, s);
  if (t.month != mo || t.day != d || h > 23 || mi > 59 || s > 59) return null;
  String two(int n) => '$n'.padLeft(2, '0');
  return '$y:${two(mo)}:${two(d)} ${two(h)}:${two(mi)}:${two(s)}';
}

/// Degrees north and east, or null when it is no place.
List<double>? readPlace(String words) {
  final n = [
    for (final w in words.trim().split(RegExp(r'[,;\s]+')))
      if (w.isNotEmpty) double.tryParse(w),
  ];
  if (n case [final double north, final double east] when north.abs() <= 90 && east.abs() <= 180) return [north, east];
  return null;
}

/// The fields that nobody can read.
Set<Fact> wrongFacts(Map<Fact, String> words) => {
  if ((words[Fact.taken] ?? '').trim().isNotEmpty && readTaken(words[Fact.taken]!) == null) Fact.taken,
  if ((words[Fact.place] ?? '').trim().isNotEmpty && readPlace(words[Fact.place]!) == null) Fact.place,
};

/// The part `data` of the recipe: only what differs from the file. Null when nothing does.
Map<String, dynamic>? notedOf(Map<String, Object?> facts, Map<Fact, String> words, {required bool noLight}) {
  final was = wordsOf(facts, null);
  final out = <String, dynamic>{
    for (final f in Fact.values)
      if ((words[f] ?? was[f]!).trim() != was[f]!.trim())
        f.name: switch ((f, words[f]!.trim())) {
          (Fact.place, '') => <double>[],
          (Fact.place, final w) => readPlace(w),
          (Fact.taken, final w) when w.isNotEmpty => readTaken(w),
          (_, final w) => w,
        },
    if (noLight) 'no_light': true,
  };
  return out.isEmpty ? null : out;
}
