import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/darkroom.dart';
import '../core/files/bring.dart';
import '../core/keys.dart';
import '../core/looks.dart';
import '../core/recipe.dart';
import '../core/settings.dart';
import '../core/shots.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'files.dart';
import 'pick_camera.dart';
import 'preview.dart';

/// Another camera on a photo that is there: its cut stays, the look is new, as the camera page would take it now.
Recipe withCamera(Recipe now, Camera c, Map<String, Object?> settings, Shot shot) {
  final own = shot.ratio;
  final r = recipeFor(c, settings, seed: now.seed, now: shot.taken);
  final shape = shapeFor(c, settings, own: own);
  return r.copyWith(
    rest: {
      ...r.rest,
      for (final k in const ['mirror', 'cut', 'layers', 'data'])
        if (now.rest[k] != null) k: now.rest[k],
      'shape': shape ?? now.rest['shape'] ?? own,
    },
  );
}

/// Two or four versions of one photo. They zoom and move together.
class ComparePage extends ConsumerStatefulWidget {
  const ComparePage(this.id, {super.key});
  final String id;

  @override
  ConsumerState<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends ConsumerState<ComparePage> {
  final _at = TransformationController();
  int _count = 2;

  /// One for each pane. The first is the photo as it is.
  final List<Camera?> _cameras = [null, null, null, null];
  Recipe? _now;
  bool _close = false;

  @override
  void initState() {
    super.initState();
    _at.addListener(_look);
    final shot = _shot;
    if (shot != null) {
      unawaited(
        shot.recipe().then((r) {
          if (mounted) setState(() => _now = r);
        }),
      );
    }
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  Shot? get _shot => ref.read(shotsProvider).where((s) => s.id == widget.id).firstOrNull;

  /// From close by the pictures are made larger.
  void _look() {
    final close = _at.value.getMaxScaleOnAxis() > 1.6;
    if (close != _close) setState(() => _close = close);
  }

  /// What stands in a pane until the person chooses: the favourites that are not there yet.
  Camera? _of(int i, Shot shot) {
    if (_cameras[i] != null || i == 0) return _cameras[i];
    final taken = {shot.camera, for (final c in _cameras) ?c?.id};
    final free = [
      for (final c in [...ref.watch(heartsProvider), ...(ref.watch(camerasProvider).value ?? const <Camera>[])])
        if (!taken.contains(c.id)) c,
    ];
    final empty = [
      for (var n = 1; n < 4; n++)
        if (_cameras[n] == null) n,
    ];
    return free.elementAtOrNull(empty.indexOf(i));
  }

  Future<void> _use(Shot shot, Camera c) async {
    await ref.read(shotsProvider.notifier).cook(shot, withCamera(_now!, c, ref.read(settingsProvider), shot));
    ref.read(darkroomProvider.notifier).develop(shot.id);
    ref.read(filesProvider).say('The photo has ${c.name} now. The original stays as it is.');
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final shot = ref.watch(shotsProvider.select((all) => all.where((s) => s.id == widget.id).firstOrNull));
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: KeyBinds(
        autofocus: true,
        binds: {
          YfKey.two: (_) => setState(() => _count = 2),
          YfKey.four: (_) => setState(() => _count = 4),
          YfKey.fit: (_) => _at.value = Matrix4.identity(),
          YfKey.backFromCompare: (_) => context.pop(),
        },
        child: Builder(
          builder: (context) => Scaffold(
            body: SafeArea(
              minimum: const EdgeInsets.all(12),
              child: shot == null || _now == null
                  ? const SizedBox()
                  : Column(
                      spacing: 10,
                      children: [
                        Row(
                          spacing: 10,
                          children: [
                            GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: context.pop),
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: YfText(
                                  'Side by side',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: YfType.heading.copyWith(color: context.yf.ink),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 130,
                              child: YfSegmented<int>(
                                value: _count,
                                onChanged: (v) => setState(() => _count = v),
                                values: const [2, 4],
                                labels: const ['Two', 'Four'],
                              ),
                            ),
                            GlassButton(
                              icon: Ph.arrowsInSimple,
                              label: 'The whole picture',
                              size: 44,
                              onTap: () => _at.value = Matrix4.identity(),
                            ),
                          ],
                        ),
                        Expanded(child: LayoutBuilder(builder: (context, box) => _panes(shot, box.biggest))),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _panes(Shot shot, Size room) {
    // Whatever gives the larger pictures.
    double side(int columns) {
      final rows = (_count / columns).ceil();
      final w = room.width / columns, h = room.height / rows - 52;
      return min(w, h * shot.ratio);
    }

    final columns = [1, 2, if (_count == 4) 4].reduce((a, b) => side(a) >= side(b) ? a : b);
    final rows = (_count / columns).ceil();
    return Column(
      spacing: 10,
      children: [
        for (var r = 0; r < rows; r++)
          Expanded(
            child: Row(
              spacing: 10,
              children: [
                for (var i = r * columns; i < (r + 1) * columns; i++)
                  Expanded(
                    child: _Pane(
                      key: ValueKey(i),
                      shot: shot,
                      camera: _of(i, shot),
                      recipe: _now!,
                      at: _at,
                      longest: _close ? 3200 : 1400,
                      onCamera: i == 0 ? null : (c) => setState(() => _cameras[i] = c),
                      onUse: (c) => unawaited(_use(shot, c)),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Pane extends ConsumerWidget {
  const _Pane({
    super.key,
    required this.shot,
    required this.camera,
    required this.recipe,
    required this.at,
    required this.longest,
    required this.onCamera,
    required this.onUse,
  });
  final Shot shot;

  /// Null is the photo as it is.
  final Camera? camera;
  final Recipe recipe;
  final TransformationController at;
  final int longest;
  final ValueChanged<Camera>? onCamera;
  final ValueChanged<Camera> onUse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final r = camera == null ? recipe : withCamera(recipe, camera!, ref.watch(settingsProvider), shot);
    final name = camera?.name ?? 'Now, ${shot.camera}';
    final d = developOf(shot, r, longest: longest);
    return Column(
      children: [
        Expanded(
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(16)),
            child: Semantics(
              image: true,
              label: YfWords.of('Photo with $name'),
              child: InteractiveViewer(
                transformationController: at,
                minScale: 1,
                maxScale: 10,
                child: SizedBox.expand(child: Developed(d)),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 48,
          child: Row(
            children: [
              // Four of them on a small phone leave no room for a body beside the name.
              if (camera != null && MediaQuery.sizeOf(context).width > 480) ...[
                SizedBox(width: 44, child: Center(child: ref.watch(bodyPictureProvider)(camera!, 40))),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: onCamera == null
                    ? Text(name, style: YfType.strong.copyWith(color: p.ink))
                    : Tap(
                        label: '$name. Choose another camera',
                        round: 12,
                        tip: false,
                        onTap: () async {
                          final c = await pickCamera(context, now: camera?.id);
                          if (c != null) onCamera!(c);
                        },
                        child: Row(
                          spacing: 6,
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: YfType.strong.copyWith(color: p.ink),
                              ),
                            ),
                            Icon(Ph.caretDown, size: 14, color: p.inkSoft),
                          ],
                        ),
                      ),
              ),
              if (camera != null)
                Tap(
                  label: 'Use $name for this photo',
                  round: 12,
                  tip: false,
                  onTap: () => onUse(camera!),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: YfText('Use', style: YfType.strong.copyWith(color: p.accentText)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
