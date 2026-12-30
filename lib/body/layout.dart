import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Which side of a camera is drawn. The front stands on the shelf, the back is what a hand holds upright.
enum BodySide {
  front(Size(120, 90)),
  back(Size(100, 178));

  const BodySide(this.size);

  /// The room a drawing has, in units of the body. The same for all cameras.
  final Size size;
}

/// What a part of the back is good for.
enum BodyUse {
  /// Takes the picture.
  shutter('Shutter'),

  /// Off, by itself, on.
  flash('Flash'),

  /// Brighter and darker.
  light('Light'),

  /// The next lens, or the way between two.
  lens('Lens'),

  /// The photos.
  roll('Photos'),

  /// From the back camera to the front one and back.
  turn('Turn around'),

  /// All cameras.
  cameras('Cameras'),

  /// The glass panel with everything else.
  controls('Controls');

  const BodyUse(this.label);
  final String label;
}

/// How a part moves.
enum BodyKind {
  /// Goes in while pressed, 0 to 1.
  button,

  /// Turns, -1 to 1.
  dial,

  /// Slides between its places, 0 to 1.
  toggle,

  /// Is pulled and springs back, 0 to 1.
  lever,

  /// Tips to one side or the other, -1 to 1.
  rocker,
}

/// One part of the back that works.
class BodyControl {
  const BodyControl(this.use, this.kind, this.rect, {this.places = 0, this.round = false});
  final BodyUse use;
  final BodyKind kind;

  /// Where a finger finds it, in units of the body. Never smaller than 14, which is 44 px on the narrowest phone.
  final Rect rect;

  /// How many places a switch has, or 0 when it moves freely.
  final int places;

  /// Whether only the circle in [rect] belongs to it.
  final bool round;

  /// Whether a finger at [at] means this part.
  bool holds(Offset at) => round ? (at - rect.center).distance <= rect.shortestSide / 2 : rect.contains(at);
}

/// Where everything is on one side of a body, in units of `side.size`.
class BodyLayout {
  const BodyLayout(this.side, this.picture, this.round, this.controls);
  final BodySide side;

  /// The window for the live picture. On the front it is empty.
  final Rect picture;

  /// The radius of its corners.
  final double round;
  final List<BodyControl> controls;

  Size get size => side.size;
  BodyControl? at(Offset place) => controls.where((c) => c.holds(place)).firstOrNull;
  BodyControl? of(BodyUse use) => controls.where((c) => c.use == use).firstOrNull;
  BodyControl get shutter => of(BodyUse.shutter)!;
}

/// How far the parts have moved. What is not named rests at 0.
@immutable
class BodyState {
  const BodyState([this.at = const {}, this.count]);
  final Map<BodyUse, double> at;

  /// What the small window for the number of pictures says.
  final String? count;
  double operator [](BodyUse use) => at[use] ?? 0;
  BodyState having(BodyUse use, double v) => BodyState({...at, use: v}, count);

  @override
  bool operator ==(Object other) =>
      other is BodyState &&
      other.count == count &&
      other.at.length == at.length &&
      at.entries.every((e) => other.at[e.key] == e.value);
  @override
  int get hashCode => Object.hash(count, Object.hashAllUnordered(at.entries.map((e) => Object.hash(e.key, e.value))));
}
