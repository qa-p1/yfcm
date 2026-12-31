import 'package:flutter/foundation.dart';

/// What the camera tells its remote about itself. Both sides use this, so that they cannot misunderstand each other.
///
/// The remote answers with single words in a message of the kind `do`: `press`, `turn`, `zoom`, `camera`, `step`, `timer`,
/// `flash`, `focus`, `free`, and `seen` for a picture that arrived.
@immutable
class RemoteSaid {
  const RemoteSaid({
    this.runs = false,
    this.camera = '',
    this.cameraName = '',
    this.zoom = 1,
    this.least = 1,
    this.most = 1,
    this.timer = 0,
    this.countdown = 0,
    this.flash,
    this.canTurn = false,
    this.presses = 0,
    this.taking = 0,
    this.ratio = 0.75,
    this.trouble,
    this.cameras = const [],
  });

  factory RemoteSaid.read(Map<String, Object?> j) {
    double number(String k, double usual) => (j[k] as num?)?.toDouble() ?? usual;
    return RemoteSaid(
      runs: j['runs'] == true,
      camera: '${j['camera'] ?? ''}',
      cameraName: '${j['cameraName'] ?? ''}',
      zoom: number('zoom', 1),
      least: number('least', 1),
      most: number('most', 1),
      timer: number('timer', 0).round(),
      countdown: number('countdown', 0).round(),
      flash: j['flash'] as String?,
      canTurn: j['canTurn'] == true,
      presses: number('presses', 0).round(),
      taking: number('taking', 0).round(),
      ratio: number('ratio', 0.75).clamp(0.2, 5),
      trouble: j['trouble'] as String?,
      cameras: [
        for (final c in (j['cameras'] as List<Object?>?) ?? const <Object?>[])
          if (c case [final String id, final String name]) (id: id, name: name),
      ],
    );
  }

  /// There is a live picture there.
  final bool runs;
  final String camera;
  final String cameraName;
  final double zoom;
  final double least;
  final double most;
  final int timer;
  final int countdown;

  /// Null when that lens has none.
  final String? flash;
  final bool canTurn;
  final int presses;
  final int taking;
  final double ratio;

  /// A whole sentence.
  final String? trouble;

  /// The favourites first, then all others.
  final List<({String id, String name})> cameras;

  Map<String, Object?> write() => {
    'runs': runs,
    'camera': camera,
    'cameraName': cameraName,
    'zoom': zoom,
    'least': least,
    'most': most,
    'timer': timer,
    'countdown': countdown,
    'flash': flash,
    'canTurn': canTurn,
    'presses': presses,
    'taking': taking,
    'ratio': ratio,
    'trouble': trouble,
    'cameras': [
      for (final c in cameras) [c.id, c.name],
    ],
  };
}
