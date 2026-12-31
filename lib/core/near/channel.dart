import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../bridge/api/near.dart';
import '../errors.dart';
import '../log.dart';
import 'guest.dart';

/// One message: a small head in JSON and bytes, or none.
class NearMessage {
  const NearMessage(this.head, this.bytes);
  final Map<String, Object?> head;
  final Uint8List bytes;

  /// What it is about.
  String get kind => (head['kind'] as String?) ?? '';
}

/// Which secret the guest has.
enum NearSecret { code, again }

/// Reads as much as is asked for and no more, so that a slow reader slows the sender down.
class Reader {
  Reader(Stream<Uint8List> from) : _from = StreamIterator(from);
  final StreamIterator<Uint8List> _from;
  Uint8List _have = Uint8List(0);
  int _at = 0;

  /// Null at the end.
  Future<Uint8List?> take(int n) async {
    if (_have.length - _at >= n) return Uint8List.sublistView(_have, _at, _at += n);
    final out = BytesBuilder(copy: false);
    while (out.length < n) {
      if (_at == _have.length) {
        if (!await _from.moveNext()) return null;
        _have = _from.current;
        _at = 0;
      }
      final part = min(n - out.length, _have.length - _at);
      out.add(Uint8List.sublistView(_have, _at, _at += part));
    }
    return out.takeBytes();
  }

  Future<void> end() async => _from.cancel();
}

/// The first words, the same on both sides: who speaks, which secret, and 33 bytes that make the key.
const _sign = [0x59, 0x46, 0x4E, 0x31];
const _words = 33, _proof = 32;

/// Thrown inside when the other one does not know the secret.
class WrongSecret implements Exception {
  const WrongSecret();
}

/// The channel. Everything on it is closed with a key that only the two devices have.
class NearChannel {
  NearChannel._(this._socket, this._from, this._keys, Map<String, Object?> hello, this.purpose, this._way)
    : name = ((hello['name'] as String?) ?? '').trim(),
      _again = hello['again'] as String? {
    _beat = Timer.periodic(const Duration(seconds: 4), (_) => _tick());
    unawaited(_socket.done.then((_) => _over(), onError: (Object _) => _over()));
  }

  final Socket _socket;
  final Reader _from;
  final NearKeys _keys;

  /// How the other device calls itself. It is only a word, so show it as one.
  final String name;
  final String purpose;

  /// The way back, for the guest.
  final NearWay? _way;
  final String? _again;

  late final Timer _beat;
  final _ended = Completer<void>();
  Future<void> _last = Future.value();
  DateTime? _waiting;
  bool _closing = false;

  /// The most that goes into one message. Files are cut into smaller ones.
  static const most = 4 << 20;

  bool get open => !_ended.isCompleted && !_closing;

  /// Done when the line is gone, whoever closed it.
  Future<void> get ended => _ended.future;

  // ---- getting to know each other

  static Future<NearChannel> guest(Socket s, NearSecret secret, String code, {required NearWay way}) async {
    s.setOption(SocketOption.tcpNoDelay, true);
    final from = Reader(s);
    try {
      final keys = NearKeys.begin(code: code, guest: true);
      s.add([..._sign, secret.index, ...keys.words()]);
      final said = await from.take(_sign.length + _words);
      if (said == null || !_isSign(said)) throw const SocketException('no yfcm there');
      keys.hear(words: said.sublist(_sign.length));
      s.add(keys.proof());
      final answer = await from.take(1);
      if (answer == null || answer.first != 1) throw const WrongSecret();
      final proof = await from.take(_proof);
      if (proof == null || !keys.check(proof: proof)) throw const WrongSecret();
      keys.ready();
      await _put(s, keys, {'kind': 'near', 'name': way.name, 'purpose': way.purpose}, null);
      final hello = await _next(from, keys);
      if (hello == null || hello.kind != 'near') throw const SocketException('no hello');
      if (hello.head['other'] == true) throw YfTrouble(Trouble.nearOther, hello.head['purpose']);
      return NearChannel._(s, from, keys, hello.head, way.purpose, way.to(s.remoteAddress, s.remotePort));
    } on Object {
      s.destroy();
      unawaited(from.end());
      rethrow;
    }
  }

  /// The side that shows the code. `secret` gives what the guest should know, or null. `spent` hears of every try.
  static Future<NearChannel?> host(
    Socket s, {
    required String? Function(NearSecret) secret,
    required void Function(NearSecret, {required bool good}) spent,
    required String name,
    required String purpose,
    required String again,
  }) async {
    s.setOption(SocketOption.tcpNoDelay, true);
    final from = Reader(s);
    NearSecret? tried;
    try {
      final said = await from.take(_sign.length + 1 + _words);
      if (said == null || !_isSign(said) || said[_sign.length] >= NearSecret.values.length) {
        throw const SocketException('no yfcm');
      }
      final which = NearSecret.values[said[_sign.length]];
      final code = secret(which);
      if (code == null) throw const SocketException('nothing to try');
      final keys = NearKeys.begin(code: code, guest: false);
      // From here on the guest could learn whether its guess was right, so it counts.
      tried = which;
      keys.hear(words: said.sublist(_sign.length + 1));
      s.add([..._sign, ...keys.words()]);
      final proof = await from.take(_proof);
      if (proof == null || !keys.check(proof: proof) || secret(which) != code) {
        s.add([0]);
        await s.flush();
        throw const WrongSecret();
      }
      spent(which, good: true);
      tried = null;
      s.add([1, ...keys.proof()]);
      keys.ready();
      final hello = await _next(from, keys);
      if (hello == null || hello.kind != 'near') throw const SocketException('no hello');
      final other = hello.head['purpose'] != purpose;
      await _put(s, keys, {
        'kind': 'near',
        'name': name,
        'purpose': purpose,
        if (other) 'other': true else 'again': again,
      }, null);
      if (other) throw SocketException('it wants ${hello.head['purpose']}');
      return NearChannel._(s, from, keys, hello.head, purpose, null);
    } on Object catch (e) {
      if (tried != null) spent(tried, good: false);
      Log.say('near', e is WrongSecret ? 'a wrong code' : e);
      // What was written still goes out. Destroying at once could swallow it.
      await s.close().timeout(const Duration(seconds: 1)).then((_) {}, onError: (Object _) {});
      s.destroy();
      unawaited(from.end());
      return null;
    }
  }

  static bool _isSign(Uint8List said) => [for (var i = 0; i < _sign.length; i++) said[i] == _sign[i]].every((b) => b);

  // ---- packets: four bytes for the length, then what is closed. In it: length of the head, head, bytes.

  static Future<void> _put(Socket s, NearKeys keys, Map<String, Object?> head, Uint8List? bytes) async {
    final words = utf8.encode(jsonEncode(head));
    final size = 4 + words.length + (bytes?.length ?? 0);
    if (size > most) throw ArgumentError.value(size, 'bytes', 'too much for one message');
    final open = Uint8List(size)
      ..buffer.asByteData().setUint32(0, words.length)
      ..setAll(4, words);
    if (bytes != null) open.setAll(4 + words.length, bytes);
    final closed = await keys.closePacket(open: open);
    s
      ..add(Uint8List(4)..buffer.asByteData().setUint32(0, closed.length))
      ..add(closed);
    await s.flush();
  }

  static Future<NearMessage?> _next(Reader from, NearKeys keys) async {
    final size = await from.take(4);
    if (size == null) return null;
    final n = ByteData.sublistView(size).getUint32(0);
    if (n < 20 || n > most + 16) throw const FormatException('a packet of no size');
    final closed = await from.take(n);
    if (closed == null) return null;
    final open = await keys.openPacket(closed: closed);
    final words = ByteData.sublistView(open).getUint32(0);
    if (words > open.length - 4) throw const FormatException('a head of no size');
    final head = jsonDecode(utf8.decode(Uint8List.sublistView(open, 4, 4 + words)));
    if (head is! Map<String, Object?>) throw const FormatException('no head');
    return NearMessage(head, Uint8List.sublistView(open, 4 + words));
  }

  // ---- talking

  /// Sends one message. Done when the system has taken it, so whoever waits for it never fills the memory.
  Future<void> send(Map<String, Object?> head, {Uint8List? bytes}) {
    if (!open) return Future.error(YfTrouble(Trouble.nearGone));
    final mine = _last.then((_) async {
      if (_ended.isCompleted) throw const SocketException.closed();
      await _put(_socket, _keys, head, bytes);
    });
    _last = mine.onError((_, _) {});
    return mine.onError((Object e, _) {
      _over();
      throw e is ArgumentError ? e : YfTrouble(Trouble.nearGone, e);
    });
  }

  /// What the other one sends, until the line is gone. Listen once. While nobody asks for the next one, the other device
  /// waits.
  late final Stream<NearMessage> messages = _hear();

  Stream<NearMessage> _hear() async* {
    try {
      while (!_ended.isCompleted) {
        _waiting = DateTime.now();
        final m = await _next(_from, _keys);
        _waiting = null;
        if (m == null) break;
        if (m.kind == 'near') continue;
        yield m;
      }
    } on Object catch (e) {
      // A line that breaks is an end like any other. The page says so.
      if (!_ended.isCompleted) Log.say('near', e);
    } finally {
      _over();
    }
  }

  /// A small sign of life. Wi-Fi that goes away tells nobody.
  void _tick() {
    if (!open) return;
    unawaited(send(const {'kind': 'near'}).onError((_, _) {}));
    final since = _waiting;
    if (since != null && DateTime.now().difference(since) > const Duration(seconds: 14)) {
      Log.say('near', 'silent');
      _over();
    }
  }

  void _over() {
    if (_ended.isCompleted) return;
    _ended.complete();
    _beat.cancel();
    _socket.destroy();
  }

  /// Says goodbye after what is still on its way.
  Future<void> close() async {
    if (_closing || _ended.isCompleted) return;
    _closing = true;
    await _last.timeout(const Duration(seconds: 3)).onError((_, _) {});
    await _socket.close().timeout(const Duration(seconds: 1)).then((_) {}, onError: (Object _) {});
    _over();
  }

  /// For the guest: a new channel to the same device after the line was cut, without the code. It works as long as the
  /// other one keeps its page open.
  Future<NearChannel> again({Duration patience = const Duration(seconds: 20)}) {
    final way = _way, key = _again;
    if (way == null || key == null) throw StateError('only the guest comes again');
    return way.again(key, patience);
  }
}
