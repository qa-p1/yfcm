import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../errors.dart';
import '../log.dart';
import '../rust.dart';
import 'channel.dart';
import 'code.dart';

/// The device that shows the code and waits. It listens only while its page is open, so close it with the page.
class NearHost {
  NearHost._(this._sockets, this._at, this.purpose, this.name) {
    code = ValueNotifier(_fresh());
    for (final s in _sockets) {
      s.listen(_came, onError: (Object e) => Log.say('near', e));
    }
  }

  /// `purpose` is one small word, like `photos` or `remote`. Only devices that want the same come together.
  static Future<NearHost> open({required String purpose, required String name, List<InternetAddress>? only}) async {
    await Rust.loaded();
    final at = only ?? await myAddresses();
    for (var i = 0; i < NearCode.ports; i++) {
      final sockets = <ServerSocket>[];
      try {
        // One for each address and not one for all, so nothing listens on a network that is not local.
        for (final a in at) {
          sockets.add(await ServerSocket.bind(a, NearCode.firstPort + i));
        }
        return NearHost._(sockets, at, purpose, name);
      } on SocketException catch (e) {
        Log.say('port', e);
        for (final s in sockets) {
          await s.close();
        }
      }
    }
    throw YfTrouble(Trouble.nearFailed, 'all ports are taken');
  }

  final List<ServerSocket> _sockets;
  final List<InternetAddress> _at;
  final String purpose;

  /// How this device calls itself to the other one.
  final String name;

  /// What to show. It changes after [tries] wrong tries.
  late final ValueNotifier<NearCode> code;

  static const tries = 5;
  int _wrong = 0;
  int _talking = 0;
  bool _closed = false;

  static final _dice = Random.secure();
  static String _digits(int n) => [for (var i = 0; i < n; i++) _dice.nextInt(10)].join();
  final _again = _digits(48);

  final _guests = StreamController<NearChannel>.broadcast();

  /// Devices that gave the right code, each with its channel. The one who listens closes them.
  Stream<NearChannel> get guests => _guests.stream;

  NearCode _fresh() => NearCode(digits: _digits(6), at: _at, port: _sockets.first.port, purpose: purpose);

  /// Another code. Those who are in stay in.
  void renew() {
    if (_closed) return;
    _wrong = 0;
    code.value = _fresh();
  }

  Future<void> _came(Socket s) async {
    // Six at once are plenty, and a stranger cannot fill the memory.
    if (_closed || _talking >= 6 || !isNear(s.remoteAddress)) return s.destroy();
    _talking++;
    final late = Timer(const Duration(seconds: 8), s.destroy);
    try {
      final c = await NearChannel.host(
        s,
        name: name,
        purpose: purpose,
        again: _again,
        secret: (which) => _closed ? null : (which == NearSecret.code ? code.value.digits : _again),
        spent: (which, {required good}) {
          if (which != NearSecret.code) return;
          if (good) {
            _wrong = 0;
          } else if (++_wrong >= tries) {
            renew();
          }
        },
      );
      if (c == null) return;
      if (_closed || !_guests.hasListener) return await c.close();
      _guests.add(c);
    } finally {
      late.cancel();
      _talking--;
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final s in _sockets) {
      await s.close();
    }
    await _guests.close();
  }
}
