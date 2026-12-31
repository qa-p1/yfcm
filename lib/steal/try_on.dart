import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/photo.dart' show Develop;
import '../core/darkroom.dart';
import '../core/easel.dart';
import '../core/files/places.dart';
import '../core/files/whole.dart';
import '../core/paper.dart';
import '../core/recipe.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';

/// What a look is tried on.
@immutable
class Model {
  const Model(this.name, this.light);
  final String name;
  final Develop light;
}

/// The last photo of the person first, because that is what they know. Then a few that come with yfcm: day, inside, a field
/// and night.
final modelsProvider = FutureProvider.autoDispose<List<Model>>((ref) async {
  final last = ref.read(rollProvider).where((s) => !s.isFilm && File(s.originalPath).existsSync()).firstOrNull;
  final folder = Directory(p.join(ref.read(placesProvider).cache.path, 'models'));
  Future<Model> brought(String file, String name) async {
    final f = File(p.join(folder.path, '$file.jpg'));
    if (!f.existsSync()) {
      final data = await rootBundle.load('assets/samples/$file.jpg');
      await writeWhole(f, data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    }
    return Model(name, Develop(from: f.path, recipe: '', shape: 0, mirror: false, zoom: 1, longest: 0));
  }

  return [
    if (last != null) Model('Your last photo', developOf(last, await last.recipe())),
    await brought('canal', 'Day'),
    await brought('coffee', 'Inside'),
    await brought('meadow', 'Field'),
    await brought('night', 'Night'),
  ];
});

/// Shows what a recipe makes of a photo. A held finger shows the photo without it, and dots below change the photo.
class TryOn extends ConsumerStatefulWidget {
  const TryOn({super.key, required this.recipe, this.moving = false});

  /// Null shows the photo as it is.
  final Recipe? recipe;

  /// A slider is on its way.
  final bool moving;

  @override
  ConsumerState<TryOn> createState() => _TryOnState();
}

class _TryOnState extends ConsumerState<TryOn> {
  static const _plain = Recipe(camera: 'none', p: {}, seed: 1, strength: 0);
  Easel? _easel;
  int _at = 0;
  int _longest = 0;
  bool _held = false;
  bool _asked = false;

  @override
  void dispose() {
    _easel?.dispose();
    super.dispose();
  }

  void _open(List<Model> all) {
    if (_easel != null) return;
    _at = _at.clamp(0, all.length - 1);
    _easel = Easel(all[_at].light, enough: 1600)..addListener(_drawn);
    _asked = false;
  }

  void _drawn() => mounted ? setState(() {}) : null;

  void _show() {
    if (_longest == 0) return;
    _asked = true;
    _easel?.show(_held ? _plain : widget.recipe ?? _plain, longest: _longest, moving: widget.moving);
  }

  @override
  void didUpdateWidget(TryOn old) {
    super.didUpdateWidget(old);
    if (old.recipe?.write() != widget.recipe?.write()) _show();
  }

  void _go(int to) {
    if (to == _at) return;
    final old = _easel;
    setState(() {
      _at = to;
      _easel = null;
    });
    old?.removeListener(_drawn);
    old?.dispose();
  }

  void _hold(bool on) {
    if (on) unawaited(HapticFeedback.selectionClick());
    setState(() => _held = on);
    _show();
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(modelsProvider).value;
    if (all == null) return const SizedBox.expand();
    _open(all);
    final image = _easel?.image;
    return LayoutBuilder(
      builder: (context, box) {
        final want = (box.biggest.longestSide * MediaQuery.devicePixelRatioOf(context)).clamp(320, 1600).round();
        if (!_asked || (want - _longest).abs() > 60) {
          _longest = want;
          WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _show() : null);
        }
        return Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: Semantics(
                image: true,
                label: YfWords.of('${all[_at].name} with this look. Hold to see it without.'),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onLongPressStart: (_) => _hold(true),
                  onLongPressEnd: (_) => _hold(false),
                  onHorizontalDragEnd: (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (v.abs() > 200) _go((_at + (v < 0 ? 1 : -1)) % all.length);
                  },
                  child: image == null
                      ? Center(
                          child: _easel?.failed ?? false
                              ? YfText('This photo could not be opened.', style: YfType.body)
                              : const SizedBox.square(
                                  dimension: 26,
                                  child: CircularProgressIndicator(strokeWidth: 2.5),
                                ),
                        )
                      : Padding(
                          padding: const EdgeInsets.only(bottom: 44),
                          child: Center(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: RawImage(image: image, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                            ),
                          ),
                        ),
                ),
              ),
            ),
            if (_held)
              Positioned(
                top: 10,
                child: IgnorePointer(
                  child: Glass(
                    radius: 14,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: YfText('Without', style: YfType.small.copyWith(color: Paper.white)),
                  ),
                ),
              ),
            Positioned(
              bottom: 0,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, m) in all.indexed)
                    Tap(
                      label: m.name,
                      selected: i == _at,
                      onTap: () => _go(i),
                      child: AnimatedContainer(
                        duration: pace(context, 180),
                        width: i == _at ? 20 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          color: i == _at ? context.yf.accent : context.yf.inkFaint,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
