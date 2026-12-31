import 'dart:async';
import 'dart:io';

import '../errors.dart';
import '../log.dart';
import '../rust.dart';
import 'channel.dart';
import 'code.dart';

/// Goes to the device that shows `code`. Throws a [YfTrouble]: nobody there, another code, or it waits for something else.
///
/// On iPhones and Macs the first call makes the system ask whether yfcm may use the local network, and until the person
/// has answered nothing gets through. So it tries again for a while.
Future<NearChannel> joinNear(
  NearCode code, {
  required String purpose,
  required String name,
  Duration patience = const Duration(seconds: 12),
  List<InternetAddress>? only,
}) async {
  await Rust.loaded();
  if (code.purpose != null && code.purpose != purpose) throw YfTrouble(Trouble.nearOther, code.purpose);
  return NearWay._(purpose, name)._go(NearSecret.code, code.digits, patience, await _near(code, only));
}

typedef _Place = (InternetAddress, int);

/// Where the device may be: one round for each step, the likely places first.
Future<List<List<_Place>>> _near(NearCode code, List<InternetAddress>? only) async {
  if (code.at.isNotEmpty) {
    return [
      [for (final a in code.at) (a, code.port)],
    ];
  }
  final mine = only ?? await myAddresses();
  final last = code.last!;
  InternetAddress beside(InternetAddress a, {int? third}) {
    final r = a.rawAddress;
    return InternetAddress('${r[0]}.${r[1]}.${third ?? r[2]}.$last');
  }

  return [
    [
      for (final a in mine)
        for (var i = 0; i < NearCode.ports; i++) (beside(a), NearCode.firstPort + i),
    ],
    // Networks of schools and offices are wider than the last number.
    [
      for (final a in mine)
        if (!a.isLoopback)
          for (var t = 0; t < 256; t++)
            if (t != a.rawAddress[2]) (beside(a, third: t), NearCode.firstPort),
    ],
  ];
}

/// How a guest came, so that it can come again.
class NearWay {
  const NearWay._(this.purpose, this.name, [this._place]);
  final String purpose;
  final String name;
  final _Place? _place;

  NearWay to(InternetAddress a, int port) => NearWay._(purpose, name, (a, port));

  Future<NearChannel> again(String key, Duration patience) => _go(NearSecret.again, key, patience, [
    [_place!],
  ]);

  Future<NearChannel> _go(NearSecret secret, String code, Duration patience, List<List<_Place>> rounds) async {
    final clock = Stopwatch()..start();
    var wide = false;
    while (true) {
      for (final (i, round) in rounds.indexed) {
        // The wide search is made once.
        if (i > 0 && wide) continue;
        wide = wide || i > 0;
        final c = await _round(round, secret, code);
        if (c != null) return c;
      }
      if (clock.elapsed >= patience) throw YfTrouble(Trouble.nearNobody);
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
  }

  /// Knocks at all places, 64 at a time, and speaks with those that open, one after the other.
  Future<NearChannel?> _round(List<_Place> places, NearSecret secret, String code) async {
    final found = <Socket>[];
    for (var i = 0; i < places.length && found.isEmpty; i += 64) {
      await [
        for (final (a, port) in places.skip(i).take(64))
          Socket.connect(a, port, timeout: Duration(milliseconds: places.length > 16 ? 900 : 2500)).then<void>(
            found.add,
            onError: (Object e) {
              if (places.length <= 16) Log.say('near', e);
            },
          ),
      ].wait;
    }
    var wrong = false;
    try {
      while (found.isNotEmpty) {
        final s = found.removeAt(0);
        final late = Timer(const Duration(seconds: 8), s.destroy);
        try {
          return await NearChannel.guest(s, secret, code, way: this);
        } on WrongSecret {
          wrong = true;
        } on YfTrouble {
          rethrow;
        } on Object catch (e) {
          Log.say('near', e);
        } finally {
          late.cancel();
        }
      }
    } finally {
      for (final s in found) {
        s.destroy();
      }
    }
    if (wrong) throw YfTrouble(Trouble.nearWrongCode);
    return null;
  }
}
