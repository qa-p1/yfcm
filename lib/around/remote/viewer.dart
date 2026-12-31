import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/awake.dart';
import '../../core/errors.dart';
import '../../core/log.dart';
import '../../core/near/near.dart';
import 'host.dart' show remotePurpose;
import 'line.dart';
import 'said.dart';

enum ViewerStatus {
  /// Nothing is connected.
  away,

  /// It looks for the camera with a code.
  looking,
  there,

  /// The line was cut, and it looks for the camera again by itself.
  again,
}

/// This device as the remote of a camera.
@immutable
class ViewerState {
  const ViewerState({
    this.status = ViewerStatus.away,
    this.name = '',
    this.said = const RemoteSaid(),
    this.picture,
    this.shot,
    this.shotRatio = 0.75,
    this.shots = 0,
    this.trouble,
  });
  final ViewerStatus status;
  final String name;
  final RemoteSaid said;

  /// The newest live picture, as a JPEG.
  final Uint8List? picture;

  /// The last photo that was taken since.
  final Uint8List? shot;
  final double shotRatio;
  final int shots;
  final Trouble? trouble;

  ViewerState copyWith({
    ViewerStatus? status,
    RemoteSaid? said,
    Uint8List? picture,
    Uint8List? shot,
    double? shotRatio,
    int? shots,
  }) => ViewerState(
    status: status ?? this.status,
    name: name,
    said: said ?? this.said,
    picture: picture ?? this.picture,
    shot: shot ?? this.shot,
    shotRatio: shotRatio ?? this.shotRatio,
    shots: shots ?? this.shots,
  );
}

class RemoteViewer extends Notifier<ViewerState> {
  RemoteLine? _line;
  bool _left = false;

  @override
  ViewerState build() {
    ref.onDispose(() {
      _left = true;
      unawaited(_line?.close());
    });
    return const ViewerState();
  }

  Future<void> join(NearCode code) async {
    if (state.status != ViewerStatus.away) return;
    _left = false;
    state = const ViewerState(status: ViewerStatus.looking);
    try {
      final c = await joinNear(code, purpose: remotePurpose, name: ownName());
      if (_left || !ref.mounted) return await c.close();
      unawaited(_stay(c));
    } on YfTrouble catch (e) {
      if (ref.mounted && !_left) state = ViewerState(trouble: e.trouble);
    }
  }

  /// Follows one camera, also over a line that is cut, until the person leaves.
  Future<void> _stay(NearChannel first) async {
    var c = first;
    unawaited(keepAwake(on: true));
    try {
      while (true) {
        await follow(NearLine(c));
        if (_left || !ref.mounted) return;
        state = state.copyWith(status: ViewerStatus.again);
        try {
          c = await c.again(patience: const Duration(seconds: 30));
        } on YfTrouble catch (e) {
          if (ref.mounted && !_left)
            state = ViewerState(trouble: e.trouble == Trouble.nearNobody ? Trouble.nearGone : e.trouble);
          return;
        }
        if (_left || !ref.mounted) return await c.close();
      }
    } finally {
      unawaited(keepAwake(on: false));
    }
  }

  /// Shows what comes over one line until it ends.
  Future<void> follow(RemoteLine line) async {
    _line = line;
    state = ViewerState(
      status: ViewerStatus.there,
      name: line.name,
      said: state.said,
      picture: state.picture,
      shot: state.shot,
      shotRatio: state.shotRatio,
      shots: state.shots,
    );
    try {
      await for (final m in line.messages) {
        if (!ref.mounted || _left) break;
        switch (m.kind) {
          case 'picture':
            state = state.copyWith(picture: m.bytes);
            _tell('seen', m.head['n']);
          case 'said':
            // The list of cameras comes once.
            state = state.copyWith(
              said: RemoteSaid.read({
                ...m.head,
                if (!m.head.containsKey('cameras')) 'cameras': state.said.write()['cameras'],
              }),
            );
          case 'shot':
            state = state.copyWith(
              shot: m.bytes,
              shotRatio: ((m.head['ratio'] as num?)?.toDouble() ?? 0.75).clamp(0.2, 5),
              shots: state.shots + 1,
            );
        }
      }
    } on Object catch (e) {
      Log.say('viewer', e);
    }
    await line.close();
    if (identical(_line, line)) _line = null;
  }

  void _tell(String what, [Object? v]) {
    final line = _line;
    if (line == null || !line.open) return;
    unawaited(line.send({'kind': 'do', 'do': what, 'v': ?v}).onError((_, _) {}));
  }

  void press() => _tell('press');
  void turn() => _tell('turn');
  void step(int by) => _tell('step', by);
  void camera(String id) => _tell('camera', id);
  void timer(int seconds) => _tell('timer', seconds);
  void flash(String how) => _tell('flash', how);
  void focus(double x, double y) => _tell('focus', [x, y]);
  void free() => _tell('free');

  Timer? _zooming;
  double? _zoom;

  /// A finger moves faster than a network, so only the newest place goes out.
  void zoom(double to) {
    final z = to.clamp(state.said.least, state.said.most).toDouble();
    _zoom = z;
    _zooming ??= Timer(const Duration(milliseconds: 40), () {
      _zooming = null;
      if (_zoom case final z?) _tell('zoom', z);
      _zoom = null;
    });
  }

  Future<void> leave() async {
    _left = true;
    _zooming?.cancel();
    _zooming = null;
    final line = _line;
    _line = null;
    if (ref.mounted) state = const ViewerState();
    await line?.close();
  }
}

final remoteViewerProvider = NotifierProvider<RemoteViewer, ViewerState>(RemoteViewer.new);
