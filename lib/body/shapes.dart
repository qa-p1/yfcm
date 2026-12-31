import 'backs.dart';
import 'front/hidden.dart';
import 'fronts.dart';
import 'kit.dart';

/// Every shape a body can have, and the camera whose drawing serves it. Cameras that people make themselves take a
/// shape, a material and two colours, so the drawings named here use only those.
const bodyShapes = <String, String>{
  'compact': 'ruby',
  'slider': 'frost',
  'zoom': 'lagoon',
  'upright': 'pebble',
  'card': 'skyline',
  'chunky': 'brick', //
  'swivel': 'mint',
  'tough': 'tide',
  'bridge': 'barrel',
  'flat': 'alley',
  'wide compact': 'wiggle',
  'phone slider': 'slide',
  'phone flip': 'flip',
  'phone bar': 'first',
  'phone keys': 'keys',
  'ball': 'webcam',
  'handheld': 'pocket4',
  'box': 'sunday',
  'case': 'splash',
  'toy': 'ink',
  'compact35': 'meadow',
  'slr': 'slate',
  'rangefinder': 'oak',
  'cine35': 'neon',
  'tlr': 'square',
  'cube': 'north',
  'panorama': 'wide',
  'view': 'petal',
  'folding': 'ortho',
  'instant': 'snap',
  'instant wide': 'broad',
  'instant fold': 'six',
  'instant bellows': 'peel',
  'cine8': 'reel8',
  'cine16': 'cine16',
  'shoulder': 'tape89',
  'handycam': 'dv05',
  'cine box': 'silent',
  'studio': 'studio', 'projector': 'slides', 'dome': 'watch',
};

/// The fronts of the three cameras that stand in no list. Their backs are those of their shapes.
const hiddenFronts = <String, void Function(Kit)>{'tumble': tumble, 'wish': wish, 'cellar': cellar};

/// How the camera [id] is drawn, or one of a [shape] when nobody knows the camera.
void Function(Kit) drawingOf(String id, String shape, BodySide side) {
  final all = side == BodySide.front ? fronts : backs;
  return all[id] ?? (side == BodySide.front ? hiddenFronts[id] : null) ?? all[bodyShapes[shape]] ?? all['ruby']!;
}
