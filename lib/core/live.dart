import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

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

  Future<void> look(Recipe recipe) => rust.liveLook(id: id, recipe: recipe.write());
  Future<void> shape(rust.LiveShape shape) => rust.liveShape(id: id, shape: shape);
  rust.LiveNumbers? get numbers => rust.liveNumbers(id: id);

  Future<void> close() async {
    await _door.invokeMethod<void>('textureEnd', texture);
    await rust.liveClose(id: id);
  }
}

/// Shows a live picture. It fills its box, so give it the shape of the picture.
class LiveView extends StatelessWidget {
  const LiveView(this.live, {super.key});
  final LivePicture live;

  @override
  Widget build(BuildContext context) => Texture(textureId: live.texture, filterQuality: FilterQuality.medium);
}
