import 'dart:async';
import 'dart:typed_data';

import '../../core/near/near.dart';

/// What a remote and a camera say to each other goes over one of these: a paired device on the local network, or a watch.
abstract class RemoteLine {
  String get name;
  bool get open;
  Future<void> get ended;

  /// Listen once.
  Stream<NearMessage> get messages;

  /// Done when the other side has room for more.
  Future<void> send(Map<String, Object?> head, {Uint8List? bytes});
  Future<void> close();

  /// The longer side of the pictures that fit the screen there.
  int get longest;
}

class NearLine implements RemoteLine {
  NearLine(this.channel);
  final NearChannel channel;

  @override
  String get name => channel.name;
  @override
  bool get open => channel.open;
  @override
  Future<void> get ended => channel.ended;
  @override
  Stream<NearMessage> get messages => channel.messages;
  @override
  Future<void> send(Map<String, Object?> head, {Uint8List? bytes}) => channel.send(head, bytes: bytes);
  @override
  Future<void> close() => channel.close();
  @override
  int get longest => 720;
}
