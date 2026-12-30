import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Where yfcm keeps its things.
class Places {
  const Places({required this.data, required this.cache, this.pictures});

  /// Shots, own cameras and settings. Part of a backup of the device.
  final Directory data;
  final Directory cache;

  /// The folder for finished photos on a computer. Phones have their photo library.
  final Directory? pictures;

  Directory get shots => Directory(p.join(data.path, 'shots'));
  File file(String name) => File(p.join(data.path, name));

  static const _door = MethodChannel('yfcm/capture');

  static Future<Places> find() async {
    final env = Platform.environment;
    final own = env['YFCM_HOME'];
    if (own != null) return _made(own, p.join(own, 'cache'), p.join(own, 'pictures'));
    if (Platform.isLinux) {
      final home = env['HOME'] ?? '/tmp';
      return _made(
        p.join(env['XDG_DATA_HOME'] ?? p.join(home, '.local', 'share'), 'yfcm'),
        p.join(env['XDG_CACHE_HOME'] ?? p.join(home, '.cache'), 'yfcm'),
        p.join(env['XDG_PICTURES_DIR'] ?? p.join(home, 'Pictures'), 'yfcm'),
      );
    }
    if (Platform.isWindows) {
      final local = env['LOCALAPPDATA'] ?? r'C:\yfcm';
      return _made(
        p.join(local, 'yfcm'),
        p.join(local, 'yfcm', 'cache'),
        p.join(env['USERPROFILE'] ?? local, 'Pictures', 'yfcm'),
      );
    }
    final said = await _door.invokeMapMethod<String, String>('places') ?? const {};
    return _made(said['data']!, said['cache']!, said['pictures']);
  }

  static Future<Places> _made(String data, String cache, String? pictures) async {
    await Directory(data).create(recursive: true);
    await Directory(cache).create(recursive: true);
    return Places(
      data: Directory(data),
      cache: Directory(cache),
      pictures: pictures == null ? null : Directory(pictures),
    );
  }
}

/// Found once, before the first page. `main` puts it in.
final placesProvider = Provider<Places>((ref) => throw StateError('main puts the places in'));
