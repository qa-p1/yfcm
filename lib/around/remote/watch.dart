import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/log.dart';
import '../../core/near/near.dart';
import 'host.dart';
import 'line.dart';

// The app on a watch is a remote like any other. Only the way to it is another one: the system carries the messages, and
// the two were paired by the person long ago. `native/ios/Classes/Wrist.swift` is the other side.

const watchDoor = MethodChannel('yfcm/watch');
const watchHears = EventChannel('yfcm/watch/heard');

/// Four bytes with the length of the head, the head as JSON, then the bytes.
Uint8List packWatch(Map<String, Object?> head, [Uint8List? bytes]) {
  final h = utf8.encode(jsonEncode(head));
  return (BytesBuilder()
        ..add((ByteData(4)..setUint32(0, h.length)).buffer.asUint8List())
        ..add(h)
        ..add(bytes ?? const []))
      .takeBytes();
}

/// Null when it is no message.
NearMessage? unpackWatch(Uint8List all) {
  if (all.length < 4) return null;
  final n = ByteData.sublistView(all).getUint32(0);
  if (n > all.length - 4) return null;
  try {
    final head = jsonDecode(utf8.decode(Uint8List.sublistView(all, 4, 4 + n)));
    return head is Map<String, Object?> ? NearMessage(head, Uint8List.sublistView(all, 4 + n)) : null;
  } on FormatException {
    return null;
  }
}

class WatchLine implements RemoteLine {
  WatchLine(this.name);

  /// The system refuses more than 65536 bytes.
  static const _most = 60000;

  @override
  final String name;
  final _messages = StreamController<NearMessage>();
  final _ended = Completer<void>();

  void hear(NearMessage m) {
    if (open) _messages.add(m);
  }

  @override
  bool get open => !_ended.isCompleted;
  @override
  Future<void> get ended => _ended.future;
  @override
  Stream<NearMessage> get messages => _messages.stream;
  @override
  int get longest => 320;

  @override
  Future<void> send(Map<String, Object?> head, {Uint8List? bytes}) async {
    // Finished photos are too much for this way, and they are on the phone in the other hand.
    if (!open || head['kind'] == 'shot') return;
    final all = packWatch(head, bytes);
    if (all.length > _most) return;
    try {
      await watchDoor.invokeMethod<void>('say', all);
    } on PlatformException {
      await close();
    }
  }

  @override
  Future<void> close() async {
    if (!open) return;
    _ended.complete();
    unawaited(_messages.close());
  }
}

/// Listens for a watch. Nothing goes to it before the app there was opened and says hello.
class WatchKeeper {
  WatchKeeper(Ref ref) {
    final sub = watchHears.receiveBroadcastStream().listen((said) {
      if (said is! Uint8List) {
        // The app on the watch was closed, or the watch is out of reach.
        unawaited(_line?.close());
        return;
      }
      final m = unpackWatch(said);
      if (m == null) return;
      if (m.kind == 'hello') {
        unawaited(_line?.close());
        final line = _line = WatchLine('${m.head['name'] ?? ''}'.isEmpty ? 'Watch' : '${m.head['name']}');
        unawaited(ref.read(remoteHostProvider.notifier).serve(line));
      } else {
        _line?.hear(m);
      }
    }, onError: (Object e) => Log.say('watch', e));
    ref.onDispose(() {
      unawaited(sub.cancel());
      unawaited(_line?.close());
    });
  }

  WatchLine? _line;
}

final watchProvider = Provider<WatchKeeper>(WatchKeeper.new);
