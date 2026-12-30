import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bridge/api/live.dart' as rust;
import 'recipe.dart';
import 'rust.dart';

/// The live picture: a place in the engine that a camera draws into, and a texture that shows it.
class LivePicture {
  LivePicture._(this.id, this.texture);

  static const _door = MethodChannel('yfcm/capture');

  /// Its number in the engine.
  final int id;
  final int texture;

  static Future<LivePicture> open(rust.LiveShape shape, Recipe recipe) async {
    await Rust.ready();
    final id = await rust.liveOpen(shape: shape, recipe: recipe.write());
    return LivePicture._(id, await _door.invokeMethod<int>('texture', id) ?? -1);
  }

  /// Puts another look on the picture: at once, or running over it for `ms`.
  Future<void> look(Recipe recipe, {rust.Comes comes = rust.Comes.atOnce, int ms = 0}) =>
      rust.liveLook(id: id, recipe: recipe.write(), comes: comes, ms: ms);

  /// Shows a second look on the right of a line, 0 to 1 across. Null takes it away.
  Future<void> beside(Recipe? recipe, double at) => rust.liveBeside(id: id, recipe: recipe?.write(), at: at);
  Future<void> line(double at) => rust.liveLine(id: id, at: at);

  /// Writes what the camera sees now, without a look, as a JPEG.
  Future<void> still(String to, {int longest = 1200}) => rust.liveStill(id: id, to: to, longest: longest);
  Future<void> shape(rust.LiveShape shape) => rust.liveShape(id: id, shape: shape);
  rust.LiveNumbers? get numbers => rust.liveNumbers(id: id);

  Future<void> close() async {
    await _door.invokeMethod<void>('textureEnd', texture);
    await rust.liveClose(id: id);
  }
}

/// Opens a live picture. Tests put one here that only listens.
final openLiveProvider = Provider<Future<LivePicture> Function(rust.LiveShape, Recipe)>((_) => LivePicture.open);

/// Shows a live picture. It fills its box, so give it the shape of the picture.
class LiveView extends StatelessWidget {
  const LiveView(this.live, {super.key});
  final LivePicture live;

  @override
  Widget build(BuildContext context) => Texture(textureId: live.texture, filterQuality: FilterQuality.medium);
}
