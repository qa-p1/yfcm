import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'cameras.dart';
import 'shots.dart';

// Folders of features do not know each other. Where one shows a part of another, the part stands here with a simple
// stand-in, and `main.dart` puts the real one in.

/// The drawing of a camera, seen from the front.
typedef BodyPicture = Widget Function(Camera camera, double size);

final bodyPictureProvider = Provider<BodyPicture>(
  (ref) =>
      (c, size) => SizedBox(
        width: size,
        height: size * 0.7,
        child: DecoratedBox(
          decoration: BoxDecoration(color: Color(c.body.main), borderRadius: BorderRadius.circular(size * 0.12)),
          child: Center(
            child: Container(
              width: size * 0.42,
              height: size * 0.42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color.from(alpha: 1, red: 0.05, green: 0.05, blue: 0.07),
                border: Border.all(color: Color(c.body.second), width: size * 0.05),
              ),
            ),
          ),
        ),
      ),
);

/// A page that stands in a sheet and scrolls together with it.
typedef SheetPage = Widget Function(ScrollController? scroll);

/// All frames, for the second page of the shelf. Null while there is none.
final framesPageProvider = Provider<SheetPage?>((ref) => null);

/// Something that can be made of one shot or of several: a collage, a strip, a picture that moves, paper.
class ShotTool {
  const ShotTool({required this.name, required this.says, required this.icon, required this.can, required this.run});
  final String name;

  /// One short sentence.
  final String says;
  final IconData icon;
  final bool Function(List<Shot> shots) can;
  final Future<void> Function(BuildContext context, WidgetRef ref, List<Shot> shots) run;
}

/// What the roll offers behind its button "Make".
final shotToolsProvider = Provider<List<ShotTool>>((ref) => const []);

/// The device stands at a party as a booth and is locked. Then the app opens there.
final partyProvider = Provider<bool>((ref) => false);
