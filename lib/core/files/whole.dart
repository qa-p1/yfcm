import 'dart:io';

/// A file is there whole or not at all: another name first, then onto the disk, then the right name.
Future<void> writeWhole(File to, List<int> bytes) async {
  await to.parent.create(recursive: true);
  final part = File('${to.path}.part');
  await part.writeAsBytes(bytes, flush: true);
  await part.rename(to.path);
}

/// The same for a copy of a file, without holding all of it in memory.
Future<void> copyWhole(File from, File to) async {
  await to.parent.create(recursive: true);
  final part = await from.copy('${to.path}.part');
  final f = await part.open(mode: FileMode.append);
  await f.flush();
  await f.close();
  await part.rename(to.path);
}

/// True when the reason is that the disk is full.
bool isFull(Object e) => e is FileSystemException && const {28, 39, 112}.contains(e.osError?.errorCode);
