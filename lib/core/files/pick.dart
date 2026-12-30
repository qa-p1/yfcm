import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'places.dart';
import 'whole.dart';

/// Lets the person choose one PNG of their own. Null when they did not. A test puts another one in.
final pickPngProvider = Provider<Future<File?> Function()>(
  (ref) => () async {
    const png = XTypeGroup(
      label: 'PNG',
      extensions: ['png'],
      mimeTypes: ['image/png'],
      uniformTypeIdentifiers: ['public.png'],
    );
    final f = await openFile(acceptedTypeGroups: const [png]);
    return f == null ? null : File(f.path);
  },
);

/// Keeps a copy of a file beside the shots, so that an old photo finds it for ever. Returns its name inside of the home of
/// yfcm, as recipes write it.
Future<String> keepFile(Places places, File from, String folder) async {
  final bytes = await from.readAsBytes();
  // The same file twice is one file: its name comes from what is in it.
  var h = 0xcbf29ce484222325;
  for (final b in bytes) {
    h = (h ^ b) * 0x100000001b3;
  }
  final name = '$folder/${h.toUnsigned(64).toRadixString(16)}${p.extension(from.path).toLowerCase()}';
  final to = File(p.join(places.data.path, name));
  if (!to.existsSync()) {
    await to.parent.create(recursive: true);
    await writeWhole(to, bytes);
  }
  return name;
}
