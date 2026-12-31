import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cameras.dart';
import 'closet.dart';
import 'log.dart';
import 'look/extras.dart';
import 'looks.dart';
import 'recipe.dart';
import 'settings.dart';
import 'shooter.dart';

/// Two looks on the live picture with a line between them, or for a moment none at all.
@immutable
class BesideState {
  const BesideState({this.open = false, this.other, this.at = 0.5, this.bare = false});

  /// The line is there. The camera in use is on its left.
  final bool open;

  /// What is on the right. Null is the picture without a look.
  final String? other;
  final double at;

  /// Somebody holds the button that shows the picture without the look.
  final bool bare;
}

class Beside extends Notifier<BesideState> {
  @override
  BesideState build() {
    // Everything that is set for the next photo, or a new live picture, makes it anew.
    ref
      ..listen(
        settingsProvider.select((s) => (s[tweaks.name], s[extrasSetting.name], s[flashSetting.name])),
        (_, _) => state.open ? _tell() : null,
      )
      ..listen(shooterProvider.select((s) => s.live), (_, _) => _tell());
    return const BesideState();
  }

  /// A picture without any look, as the phone sees it.
  static const plain = Recipe(camera: 'none', p: {}, seed: 1, strength: 0);

  void open([Camera? other]) {
    state = BesideState(open: true, other: other?.id);
    _tell();
  }

  void against(String? other) {
    state = BesideState(open: true, other: other, at: state.at);
    _tell();
  }

  void close() {
    state = const BesideState();
    _tell();
  }

  /// Without the look as long as [on].
  void bare({required bool on}) {
    if (on == state.bare) return;
    state = BesideState(open: state.open, other: state.other, at: state.at, bare: on);
    _tell();
  }

  void to(double at) {
    state = BesideState(open: state.open, other: state.other, at: at.clamp(0, 1), bare: state.bare);
    unawaited(_move());
  }

  bool _moving = false;
  Future<void> _move() async {
    if (_moving) return;
    _moving = true;
    double? told;
    try {
      // Only the newest place counts.
      while (ref.mounted && told != state.at) {
        await ref.read(shooterProvider).live?.line(told = state.at);
      }
    } on Object catch (e) {
      Log.say('line', e);
    } finally {
      _moving = false;
    }
  }

  bool _telling = false, _again = false;
  Future<void> _tell() async {
    _again = true;
    if (_telling) return;
    _telling = true;
    try {
      while (_again && ref.mounted) {
        _again = false;
        final live = ref.read(shooterProvider).live, s = state;
        if (live == null) return;
        if (s.bare) {
          await live.beside(plain, 0);
        } else if (!s.open) {
          await live.beside(null, 0);
        } else {
          final c = ref.read(cameraByIdProvider)[s.other];
          final flashes = ref.read(shooterProvider.notifier).flashes;
          await live.beside(
            c == null ? plain : recipeFor(c, ref.read(settingsProvider), seed: 1, flashes: flashes),
            s.at,
          );
        }
      }
    } on Object catch (e) {
      Log.say('beside', e);
    } finally {
      _telling = false;
    }
  }
}

final besideProvider = NotifierProvider<Beside, BesideState>(Beside.new);
