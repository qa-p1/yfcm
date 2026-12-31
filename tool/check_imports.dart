// Proves the rules of docs/architecture.md and AGENTS.md that a machine can see: `core` imports no other folder, feature
// folders do not import each other, no print, no network
// outside core/near, colours only in the kit and in the files that own them,
// nothing unfinished and nothing locked.
import 'dart:io';

/// The files that may name a colour: the camera page, the bodies, and the frames and stamps of a photo.
const colourFiles = {'camera/colours.dart', 'body/colours.dart', 'core/paper.dart'};
const features = {'camera', 'shelf', 'body', 'roll', 'edit', 'film', 'booth', 'steal', 'desk', 'around'};

void main() {
  final wrong = <String>[];
  final files = Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
  for (final f in files) {
    final path = f.path.replaceAll(r'\', '/').substring(4);
    if (path.startsWith('core/bridge/')) continue;
    final from = path.contains('/') ? path.split('/').first : '';
    final text = f.readAsStringSync();
    if (from.isNotEmpty && from != 'core' && !features.contains(from)) wrong.add('$path is in a folder nobody planned');
    for (final m in RegExp(r'''^(?:import|export) '([^']+)'(?: if .*)?.*;''', multiLine: true).allMatches(text)) {
      final to = m[1]!;
      if (to.startsWith('dart:') || (to.startsWith('package:') && !to.startsWith('package:yfcm/'))) continue;
      final whole = to.startsWith('package:yfcm/')
          ? to.substring('package:yfcm/'.length)
          : Uri.parse(path).resolve(to).toString();
      final folder = whole.contains('/') ? whole.split('/').first : '';
      if (from.isEmpty || folder == from || folder == 'core') continue;
      wrong.add('$path imports $whole');
    }
    final code = text.replaceAll(RegExp(r'//.*'), '');
    void no(RegExp what, String why) {
      for (final m in what.allMatches(code)) {
        wrong.add('$path:${'\n'.allMatches(code.substring(0, m.start)).length + 1} $why');
      }
    }

    no(RegExp(r'(?<![\w.])(print|debugPrint)\('), 'prints. Use lib/core/log.dart.');
    // The channel to another device of the person has sockets, and nothing in yfcm speaks to a server.
    if (!path.startsWith('core/near/')) {
      no(RegExp(r'\b(RawSocket|Socket|ServerSocket|RawDatagramSocket)\b'), 'uses the network');
    }
    no(RegExp(r'\b(HttpClient|WebSocket|HttpServer)\b'), 'speaks to a server');
    if (!colourFiles.contains(path)) {
      no(RegExp(r'\bColor\(0x|\bColors\.(?!transparent)|Color\.from(ARGB|RGBO)'), 'has a colour of its own');
    }
    no(RegExp(r'\b(premium|paywall|upsell|subscription)\b', caseSensitive: false), 'speaks of money');
    if (RegExp(r'\b(TODO|FIXME|coming soon)\b', caseSensitive: false).hasMatch(text)) {
      wrong.add('$path has something unfinished');
    }
  }
  if (wrong.isEmpty) return stdout.writeln('Imports are right.');
  wrong.forEach(stderr.writeln);
  exit(1);
}
