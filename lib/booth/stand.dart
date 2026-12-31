import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../core/settings.dart';

/// The lock of a party: a number of four digits, not as it was typed, and until when. It outlives the app, so that nobody
/// gets past it by closing yfcm. It ends by itself, so that a forgotten number costs one evening at most.
const partyLock = Setting<Map<String, Object?>>('partyLock', {});
const _hours = 12;

@immutable
class Party {
  const Party(this.until, this._code);
  final DateTime until;
  final int _code;

  static Party? of(Map<String, Object?> settings, {DateTime? now}) {
    final j = settings.pick(partyLock);
    final until = DateTime.tryParse('${j['until']}'), code = j['code'];
    if (until == null || code is! int) return null;
    return (now ?? DateTime.now()).isBefore(until) ? Party(until, code) : null;
  }

  static int _mix(String digits, DateTime until) {
    var h = 0x811c9dc5;
    for (final c in '$digits/${until.toIso8601String()}'.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  static Map<String, Object?> begin(String digits, {DateTime? now}) {
    final until = (now ?? DateTime.now()).add(const Duration(hours: _hours));
    return {'until': until.toIso8601String(), 'code': _mix(digits, until)};
  }

  bool opens(String digits) => _mix(digits, until) == _code;
}

/// What the device itself does while it stands somewhere alone.
class Stand {
  const Stand();
  static const _door = MethodChannel('yfcm/paper');

  Future<void> _tell(String what, {required bool on}) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await _door.invokeMethod<void>(what, {'on': on});
    } on Object catch (e) {
      // The booth works without it.
      Log.say(what, e);
    }
  }

  /// The screen stays bright.
  Future<void> awake({required bool on}) => _tell('awake', on: on);

  /// Android keeps people inside of the app, after it asked. An iPhone has Guided Access for that, which only a person can
  /// turn on.
  Future<void> pinned({required bool on}) async {
    if (Platform.isAndroid) await _tell('pin', on: on);
    await SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }
}

final standProvider = Provider<Stand>((ref) => const Stand());
