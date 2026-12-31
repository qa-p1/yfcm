import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';

/// Whether this is a computer: files, a mouse, a window.
final isDesk = Platform.isLinux || Platform.isWindows || Platform.isMacOS;

/// What the desktop says.
sealed class DeskEvent {
  const DeskEvent();
}

/// Files or folders were dropped onto the window, or opened with yfcm.
class DeskFiles extends DeskEvent {
  const DeskFiles(this.paths);
  final List<String> paths;
}

/// Something is held over the window, or not any more.
class DeskDrag extends DeskEvent {
  const DeskDrag(this.over);
  final bool over;
}

/// A webcam came or went.
class DeskCameras extends DeskEvent {
  const DeskCameras();
}

/// The code of each system behind `yfcm/desk`, in `native/`.
class DeskDoor {
  static const _door = MethodChannel('yfcm/desk');

  late final Stream<DeskEvent> events = const EventChannel('yfcm/desk/events')
      .receiveBroadcastStream()
      .map(_read)
      .where((e) => e != null)
      .cast<DeskEvent>();

  static DeskEvent? _read(Object? said) {
    final m = said! as Map<Object?, Object?>;
    if (m['files'] case final List<Object?> f) return DeskFiles(f.cast<String>());
    if (m['drag'] case final bool over) return DeskDrag(over);
    if (m.containsKey('cameras')) return const DeskCameras();
    return null;
  }

  Future<T?> _ask<T>(String what, [Object? with_]) async {
    try {
      return await _door.invokeMethod<T>(what, with_);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      Log.say(what, e);
      return null;
    }
  }

  /// Files that were opened with yfcm before anybody listened.
  Future<List<String>> waiting() async => (await _ask<List<Object?>>('waiting'))?.cast<String>() ?? const [];

  /// The window takes the whole screen, or gives it back.
  Future<void> full() => _ask<void>('full');

  /// Whether the system lets a person choose a part of the screen.
  Future<bool> canRegion() async => await _ask<bool>('canRegion') ?? false;

  /// A part of the screen that the person chooses, as a picture. Null when they did not.
  Future<String?> region() => _ask<String>('region');

  /// Asks the Mac to let yfcm into a folder after the next start too. Returns what [enter] needs, or null where nobody asks.
  Future<String?> remember(String folder) => _ask<String>('remember', folder);
  Future<bool> enter(String mark) async => await _ask<bool>('enter', mark) ?? false;

  /// Shows a file in the Finder.
  Future<void> show(String path) => _ask<void>('show', path);
}

final deskDoorProvider = Provider((ref) => DeskDoor());

/// Files that stood behind the name of the program. `main` puts them in.
final startFilesProvider = Provider<List<String>>((ref) => const []);

final canRegionProvider = FutureProvider((ref) => ref.watch(deskDoorProvider).canRegion());
