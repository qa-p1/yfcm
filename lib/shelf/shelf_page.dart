import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/looks.dart';
import '../core/settings.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';

const _groups = {
  'compact': 'Compact', 'phone': 'Phone', 'film': 'Film', 'disposable': 'One use', 'toy': 'Toy', //
  'instant': 'Instant', 'mono': 'Black and white', 'medium': 'Medium format', 'special': 'Special', 'video': 'Video',
};

/// All cameras in a sheet that follows the finger, with the picture still live above it.
class ShelfPage extends ConsumerStatefulWidget {
  const ShelfPage({super.key, this.onClose});

  /// Set when it stands as a panel beside the picture, on a computer. Then it fills its box.
  final VoidCallback? onClose;

  @override
  ConsumerState<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends ConsumerState<ShelfPage> {
  String? _group;

  @override
  Widget build(BuildContext context) => Theme(
    data: yfTheme(YfBrand.yfcm.dark),
    child: Builder(
      builder: (context) {
        final p = context.yf;
        final all = ref.watch(camerasProvider).value ?? const <Camera>[];
        final shown = [
          for (final c in all)
            if (_group == null || c.group == _group) c,
        ];
        Widget shelf(ScrollController? scroll) => Material(
          color: p.bg,
          borderRadius: widget.onClose == null
              ? const BorderRadius.vertical(top: Radius.circular(28))
              : BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 12, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Cameras', style: YfType.heading.copyWith(color: p.ink)),
                      ),
                      GlassButton(icon: Ph.x, label: 'Close', size: 44, onTap: widget.onClose ?? context.pop),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: Row(
                    spacing: 6,
                    children: [
                      for (final g in <String?>[null, ..._groups.keys])
                        Tap(
                          label: g == null ? 'All' : _groups[g]!,
                          selected: g == _group,
                          round: 14,
                          tip: false,
                          onTap: () => setState(() => _group = g),
                          child: Container(
                            height: 44,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              color: g == _group ? p.accent : p.raised,
                            ),
                            child: Text(
                              g == null ? 'All' : _groups[g]!,
                              style: YfType.strong.copyWith(color: g == _group ? p.onAccent : p.ink),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + MediaQuery.paddingOf(context).bottom),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 190,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    mainAxisExtent: MediaQuery.textScalerOf(context).scale(76) + 100,
                  ),
                  itemCount: shown.length,
                  itemBuilder: (_, i) => _Card(shown[i]),
                ),
              ),
            ],
          ),
        );
        if (widget.onClose != null) return shelf(null);
        return DraggableScrollableSheet(
          initialChildSize: 0.56,
          minChildSize: 0.3,
          maxChildSize: 0.94,
          snap: true,
          expand: true,
          shouldCloseOnMinExtent: true,
          builder: (context, scroll) => NotificationListener<DraggableScrollableNotification>(
            onNotification: (n) {
              if (n.extent <= n.minExtent + 0.01 && context.canPop()) context.pop();
              return false;
            },
            child: shelf(scroll),
          ),
        );
      },
    ),
  );
}

class _Card extends ConsumerWidget {
  const _Card(this.camera);
  final Camera camera;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final on = ref.watch(chosenProvider.select((c) => c?.id == camera.id));
    final hearts = ref.setting(favourites);
    final heart = hearts.contains(camera.id);
    return Stack(
      children: [
        Positioned.fill(
          child: Tap(
            label: '${camera.name}, ${camera.year}. ${camera.note}',
            selected: on,
            round: 22,
            tip: false,
            onTap: () => ref.read(chosenProvider.notifier).use(camera),
            child: Container(
              width: double.infinity,
              height: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
              decoration: BoxDecoration(
                color: on ? p.accentSoft : p.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: on ? p.accent : p.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Center(child: ref.watch(bodyPictureProvider)(camera, 96))),
                  Text('${camera.name}  ${camera.year}', style: YfType.strong.copyWith(color: p.ink)),
                  Text(
                    camera.note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.small.copyWith(color: p.inkSoft),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 2,
          top: 2,
          child: Tap(
            label: heart ? 'Take the heart away from ${camera.name}' : 'Heart for ${camera.name}',
            onTap: () {
              HapticFeedback.selectionClick();
              ref.remember(favourites, [
                for (final h in hearts)
                  if (h != camera.id) h,
                if (!heart) camera.id,
              ]);
            },
            child: Icon(heart ? PhFill.heart : Ph.heart, size: 20, color: heart ? p.accentText : p.inkFaint),
          ),
        ),
      ],
    );
  }
}
