import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Why yfcm was opened. Usually by a person who wants yfcm. The other two open it for one thing only, and then no page shows
/// anything that was there before.
enum Errand {
  none,

  /// Over the lock of the phone. Whoever holds it can take photos and see those, and nothing else.
  locked,

  /// Another app asked for one photo.
  photo;

  /// Android says it when it starts the program, and on a computer it can be tried that way.
  static Errand of(List<String> words) => words.contains('--locked')
      ? locked
      : words.contains('--one-photo')
      ? photo
      : none;

  bool get closed => this != none;

  /// Whether there is this way to shoot. A mode with a page of its own is a part of the app that stays closed, and an app that
  /// asked for a photo wants a photo.
  bool shoots(String mode, {required bool page}) => switch (this) {
    none => true,
    locked => !page,
    photo => mode == 'photo',
  };

  /// Where a page leads in this errand. Null when it may be opened as it is.
  String? way(Uri to) {
    if (this == none) return null;
    final first = to.pathSegments.firstOrNull ?? '';
    return switch (first) {
      '' || 'shelf' || 'since' || 'closed' => null,
      'roll' => '/since',
      _ => '/closed',
    };
  }
}

final errandProvider = Provider<Errand>((ref) => Errand.none);
