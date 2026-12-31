// Lists the texts that a person reads in lib. All of them pass `YfText`, `YfWords.of` or `.t` before they are on the
// screen, so a file of a language needs a text only under its English.
//
//   dart run tool/words.dart              every text, with its file and line
//   dart run tool/words.dart keys         the keys as JSON, to begin a language with
//   dart run tool/words.dart check hi     what the file of a language lacks, and what nobody asks for any more
import 'dart:convert';
import 'dart:io';

class Text {
  Text(this.file, this.line, this.text, {required this.wrapped, required this.places, this.key = true});
  final String file;
  final int line;
  final String text;
  final bool wrapped;

  /// Has something of the code in it (`$name`).
  final bool places;
  final bool key;
}

void main(List<String> args) {
  final all = <Text>[
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path)))
      if (f.path.endsWith('.dart') && !f.path.contains('bridge') && !f.path.endsWith('core/words.dart'))
        ...textsIn(f.path, f.readAsStringSync()),
  ];
  final keys = {
    for (final t in all)
      if (t.key && !RegExp(r'^\W*(\{\}\W*)*$').hasMatch(t.text)) numbered(t.text),
  };
  switch (args) {
    case ['keys']:
      stdout.writeln(const JsonEncoder.withIndent('  ').convert({for (final k in keys.toList()..sort()) k: ''}));
    case ['check', final language]:
      final file = File('assets/words/$language.json');
      final has = (jsonDecode(file.readAsStringSync()) as Map<String, Object?>).keys.toSet();
      final lacks = keys.difference(has), old = has.difference(keys);
      for (final k in lacks) {
        stdout.writeln('lacks  $k');
      }
      for (final k in old) {
        stdout.writeln('old    $k');
      }
      stdout.writeln('$language has ${has.length - old.length} of ${keys.length}.');
      if (lacks.isNotEmpty) exitCode = 1;
    default:
      for (final t in all) {
        stdout.writeln('${t.file}:${t.line} ${t.places ? '(places) ' : ''}${t.text}');
      }
      stdout.writeln('${keys.length} different texts.');
  }
}

/// `Photo {} of {}` as a key: `Photo {1} of {2}`.
String numbered(String text) {
  var n = 0;
  return text.replaceAllMapped('{}', (_) => '{${++n}}');
}

/// The texts in one file. It reads the code letter by letter and not with a parser, which is enough here: it knows
/// comments, both quotes, raw strings, long strings, strings beside each other and `${}` inside of them.
List<Text> textsIn(String file, String code) {
  final out = <Text>[];
  var i = 0, line = 1;
  // Of the last string, for those that go on in the next one.
  int? begin, beginLine, end;
  var words = StringBuffer();
  var places = false;

  void close(int at) {
    if (begin == null) return;
    final before = code.substring(0, begin!).trimRight(), after = code.substring(end!).trimLeft();
    final text = words.toString();
    final args = RegExp(r'several\([^;]*$')
        .firstMatch(before.length > 160 ? before.substring(before.length - 160) : before);
    final wrapped =
        RegExp(r'^\.(t\b|fill\()').hasMatch(after) ||
        (args != null && '('.allMatches(args[0]!).length > ')'.allMatches(args[0]!).length);
    if (wrapped || isShown(text, before, after)) {
      // The text for one in `several` is no key. Files have all forms under the one for many.
      out.add(
        Text(file, beginLine!, text, wrapped: wrapped, places: places, key: args == null || !after.startsWith(',')),
      );
    }
    begin = null;
    words = StringBuffer();
    places = false;
  }

  while (i < code.length) {
    final c = code[i];
    if (c == '\n') line++;
    if (code.startsWith('//', i)) {
      final e = code.indexOf('\n', i);
      i = e < 0 ? code.length : e;
      continue;
    }
    if (code.startsWith('/*', i)) {
      final e = code.indexOf('*/', i);
      final to = e < 0 ? code.length : e + 2;
      line += '\n'.allMatches(code.substring(i, to)).length;
      i = to;
      continue;
    }
    if (c == "'" || c == '"') {
      final raw = i > 0 && code[i - 1] == 'r' && (i < 2 || !RegExp(r'\w').hasMatch(code[i - 2]));
      final long = code.startsWith(c * 3, i);
      final quote = long ? c * 3 : c;
      // A string right behind another one goes on with it.
      if (begin != null && code.substring(end!, i).trim().isNotEmpty) close(i);
      begin ??= i;
      beginLine = out.isEmpty || words.isEmpty ? line : beginLine;
      i += quote.length;
      while (i < code.length && !code.startsWith(quote, i)) {
        if (code[i] == '\n') line++;
        if (!raw && code[i] == r'\') {
          words.write(code[i + 1] == 'n' ? '\n' : code[i + 1]);
          i += 2;
        } else if (!raw && code[i] == r'$') {
          places = true;
          words.write('{}');
          if (code.startsWith(r'${', i)) {
            var deep = 0;
            i++;
            do {
              if (code[i] == '{') deep++;
              if (code[i] == '}') deep--;
              i++;
            } while (deep > 0 && i < code.length);
          } else {
            i++;
            while (i < code.length && RegExp(r'\w').hasMatch(code[i])) {
              i++;
            }
          }
        } else {
          words.write(code[i]);
          i++;
        }
      }
      i += quote.length;
      end = i;
      continue;
    }
    if (begin != null && c.trim().isNotEmpty) close(i);
    i++;
  }
  close(code.length);
  return out;
}

/// Whether a person reads this: a sentence or a word with a capital, and not a key, a path, a pattern or a line of the log.
bool isShown(String text, String before, String after) {
  if (!RegExp(r'\p{L}{2}', unicode: true).hasMatch(text.replaceAll('{}', ''))) return false;
  if (RegExp(r'(import|export|part|library)$').hasMatch(before)) return false;
  final tail = before.length > 60 ? before.substring(before.length - 60) : before;
  if (RegExp(
    r'(Log\.say\(|RegExp\(\s*r?|Setting(<.*>)?\((\s*.\w+.,)?|MethodChannel\(|EventChannel\(|invokeMethod<?[^(]*\(|ArgumentError[^(]*\(|StateError\(|debugLabel:|fontFamily:|Key\(|environment\[|Exception\([^,]*)$',
  ).hasMatch(tail)) {
    return false;
  }
  if (RegExp(r'YfTrouble\([^)]*,$').hasMatch(tail)) return false;
  if (RegExp(r'^[\w.]+/|^/|\.(json|jpg|png|mov|part|yfcm)$|^[a-z][A-Za-z0-9]*$|^[A-Z_0-9]+$|^#|://').hasMatch(text))
    return false;
  // `m['Some Key']`
  if (before.endsWith('[') && after.startsWith(']')) return false;
  return RegExp(r'^\W*\p{Lu}', unicode: true).hasMatch(text) || RegExp(r'\p{L} \p{L}', unicode: true).hasMatch(text);
}
