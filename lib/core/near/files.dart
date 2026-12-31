import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../errors.dart';
import '../files/whole.dart';
import 'channel.dart';

const _part = 256 << 10;

/// Sends a file: a message `file` with `name`, `size` and what `about` adds, then its parts. `onSent` hears how many
/// bytes are out. Send one file after the other, and nothing else between.
Future<void> sendFile(
  NearChannel to,
  File file, {
  Map<String, Object?> about = const {},
  void Function(int bytes)? onSent,
}) async {
  final f = await file.open();
  try {
    final size = await f.length();
    await to.send({...about, 'kind': 'file', 'name': p.basename(file.path), 'size': size});
    for (var at = 0; at < size;) {
      final bytes = await f.read(_part);
      if (bytes.isEmpty) throw YfTrouble(Trouble.openFailed, 'it became shorter');
      await to.send(const {'kind': 'part'}, bytes: bytes);
      at += bytes.length;
      onSent?.call(at);
    }
  } finally {
    await f.close();
  }
}

/// Takes the file whose message `file` is the current one of `from`, and puts it to `to`, whole or not at all. The name
/// in the message is only a word of the other device: choose the path yourself. `most` is what fits.
Future<void> takeFile(
  StreamIterator<NearMessage> from,
  File to, {
  int most = 8 << 30,
  void Function(int bytes)? onGot,
}) async {
  final size = (from.current.head['size'] as num?)?.toInt() ?? -1;
  if (size < 0 || size > most) throw YfTrouble(Trouble.nearFailed, 'a file of $size bytes');
  await to.parent.create(recursive: true);
  final part = File('${to.path}.part');
  final f = await part.open(mode: FileMode.write);
  var done = false;
  try {
    for (var got = 0; got < size;) {
      if (!await from.moveNext()) throw YfTrouble(Trouble.nearGone);
      final Uint8List bytes = from.current.bytes;
      if (from.current.kind != 'part' || bytes.isEmpty || got + bytes.length > size) {
        throw YfTrouble(Trouble.nearFailed, 'no part');
      }
      await f.writeFrom(bytes);
      got += bytes.length;
      onGot?.call(got);
    }
    await f.flush();
    done = true;
  } on FileSystemException catch (e) {
    throw YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.saveFailed, e);
  } finally {
    await f.close();
    if (!done) await part.delete().then((_) {}, onError: (Object _) {});
  }
  await part.rename(to.path);
}
