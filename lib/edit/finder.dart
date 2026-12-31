import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/bridge/api/easel.dart' as rust;
import '../core/easel.dart';
import '../core/files/places.dart';
import '../core/log.dart';
import '../core/shots.dart';

/// Finds parts of a photo by themselves and keeps them as grey pictures beside the shot. yfcm finds the sky by its colour,
/// its place and its calm. A person is found by the device, on the device, where it can do that.
class Finder {
  const Finder(this._places);
  final Places _places;

  static const _door = MethodChannel('yfcm/capture');

  /// The name of the grey picture inside of the folder of yfcm, or null when there is no such thing in the photo.
  Future<String?> find(String kind, Shot shot, Easel easel) async {
    try {
      final facts = await easel.open();
      final to = p.join(shot.folder, 'place-${kind == 'background' ? 'person' : kind}.png');
      final ok = kind == 'sky'
          ? await rust.easelSky(id: facts.id, to: to)
          : await _door.invokeMethod<bool>('findPerson', {'path': shot.originalPath, 'to': to}) ?? false;
      if (!ok || !File(to).existsSync()) return null;
      return p.posix.joinAll(p.split(p.relative(to, from: _places.data.path)));
    } on Object catch (e) {
      Log.say('find', e);
      return null;
    }
  }
}

final finderProvider = Provider<Finder>((ref) => Finder(ref.watch(placesProvider)));

/// What the device can find beside the sky: nothing on most of them, and then nothing is shown.
final foundKindsProvider = FutureProvider<List<String>>((ref) async {
  if (!Platform.isIOS && !Platform.isMacOS) return const [];
  try {
    final can = await const MethodChannel('yfcm/capture').invokeMethod<bool>('canFindPerson') ?? false;
    return can ? const ['person', 'background'] : const [];
  } on Object {
    return const [];
  }
});
