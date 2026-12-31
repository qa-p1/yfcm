import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import 'bridge/api/live.dart';
import 'bridge/frb_generated.dart';
import 'errors.dart';
import 'log.dart';

/// Loads the Rust library and opens the graphics card, once. Everything that needs either waits for this.
final class Rust {
  Rust._();
  static Future<void>? _ready;

  /// Where the shots are. `main` puts it in. Recipes name files inside of it.
  static String? home;

  static Future<void> ready() => _ready ??= _load().onError((Object e, StackTrace s) {
    _ready = null;
    Error.throwWithStackTrace(e is YfTrouble ? e : YfTrouble(Trouble.noCard, e), s);
  });

  static Future<void>? _loaded;

  /// Only the library, for what needs no graphics card.
  static Future<void> loaded() => _loaded ??= RustLib.init(externalLibrary: _library()).onError((Object e, s) {
    _loaded = null;
    Error.throwWithStackTrace(e, s);
  });

  static Future<void> _load() async {
    await loaded();
    if (home case final h?) await setHome(path: h);
    Log.say('card', await warmUp());
  }

  static ExternalLibrary _library() {
    // Tests run without the app around them.
    final own = Platform.environment['YFCM_LIBRARY'];
    if (own != null) return ExternalLibrary.open(own);
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      final end = Platform.isMacOS ? 'dylib' : 'so';
      return ExternalLibrary.open('${Directory.current.path}/rust/target/debug/librust_lib_yfcm.$end');
    }
    if (Platform.isIOS || Platform.isMacOS) return ExternalLibrary.open('yfcm_native.framework/yfcm_native');
    if (Platform.isWindows) return ExternalLibrary.open('rust_lib_yfcm.dll');
    return ExternalLibrary.open('librust_lib_yfcm.so');
  }
}
