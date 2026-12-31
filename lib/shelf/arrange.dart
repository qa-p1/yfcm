import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/closet.dart';
import '../core/looks.dart';
import '../core/settings.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'grow.dart';
import 'names.dart';

/// Order of the favourites, own groups, and the cameras that were put away.
class ArrangePage extends ConsumerWidget {
  const ArrangePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Theme(
    data: yfTheme(YfBrand.yfcm.dark),
    child: CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): context.pop},
      child: Focus(
        autofocus: true,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          child: Builder(builder: (context) => _page(context, ref)),
        ),
      ),
    ),
  );

  Widget _page(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final closet = ref.read(closetProvider);
    final hearts = ref.watch(heartsProvider);
    final all = ref.watch(cameraByIdProvider);
    final settings = ref.watch(settingsProvider);
    final groups = CameraGroup.all(settings);
    final away = [
      for (final id in settings.pick(hiddenSetting))
        if (!settings.pick(favourites).contains(id)) ?all[id],
    ];
    final body = ref.watch(bodyPictureProvider);
    final pad = MediaQuery.paddingOf(context);

    Widget title(String text, [String? under]) => SliverPadding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      sliver: SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: YfText(text, style: YfType.title.copyWith(color: p.ink)),
            ),
            if (under != null) YfText(under, style: YfType.caption.copyWith(color: p.inkSoft)),
          ],
        ),
      ),
    );
    Widget row(Camera c, Widget end, {Widget? first}) => SizedBox(
      height: 60 + MediaQuery.textScalerOf(context).scale(6),
      child: Row(
        children: [
          ?first,
          SizedBox(width: 62, child: Center(child: body(c, 54))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.strong.copyWith(color: p.ink),
                ),
                YfText('${c.year}', style: YfType.small.copyWith(color: p.inkSoft)),
              ],
            ),
          ),
          end,
        ],
      ),
    );

    return Material(
      color: p.bg,
      child: BackdropGroup(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(20, pad.top + 12, 12, 0),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Expanded(
                      child: YfText('Your order', style: YfType.headline.copyWith(color: p.ink)),
                    ),
                    GlassButton(icon: Ph.x, label: 'Close', size: 44, onTap: context.pop),
                  ],
                ),
              ),
            ),
            title(
              'Favourites',
              hearts.isEmpty
                  ? 'Give a camera a heart, and it stands here.'
                  : 'Pull them into your order. Keys 1 to 9 take the first nine.',
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              sliver: SliverReorderableList(
                itemCount: hearts.length,
                onReorderItem: (from, to) {
                  HapticFeedback.selectionClick();
                  final ids = [for (final h in hearts) h.id];
                  ids.insert(to, ids.removeAt(from));
                  closet.order(ids);
                },
                onReorderStart: (_) => HapticFeedback.mediumImpact(),
                proxyDecorator: (child, _, a) => AnimatedBuilder(
                  animation: a,
                  builder: (_, _) => Material(
                    color: Color.lerp(p.bg, p.raised, a.value),
                    elevation: 8 * a.value,
                    borderRadius: BorderRadius.circular(16),
                    child: child,
                  ),
                ),
                itemBuilder: (context, i) => Material(
                  key: ValueKey(hearts[i].id),
                  type: MaterialType.transparency,
                  child: row(
                    hearts[i],
                    Tap(
                      label: 'Take the heart away from ${hearts[i].name}',
                      onTap: () => closet.heart(hearts[i].id, on: false),
                      child: Icon(PhFill.heart, size: 19, color: p.accentText),
                    ),
                    first: ReorderableDragStartListener(
                      index: i,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: SizedBox.square(
                          dimension: 44,
                          child: Icon(Ph.dotsSixVertical, size: 20, color: p.inkFaint),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            title('Groups', groups.isEmpty ? 'For a trip, a party, or whatever you like.' : null),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.list(
                children: [
                  for (final g in groups)
                    Row(
                      children: [
                        Icon(Ph.folderSimple, size: 20, color: p.inkSoft),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            g.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: YfType.strong.copyWith(color: p.ink),
                          ),
                        ),
                        YfText('${g.ids.length}', style: YfType.numberSmall.copyWith(color: p.inkSoft)),
                        Tap(
                          label: 'Rename ${g.name}',
                          onTap: () async {
                            final name = await askName(context, title: 'Name of the group', now: g.name);
                            if (name != null) closet.renameGroup(g.name, name);
                          },
                          child: Icon(Ph.pencilSimple, size: 18, color: p.inkSoft),
                        ),
                        Tap(
                          label: 'Remove the group ${g.name}. Its cameras stay.',
                          onTap: () => closet.removeGroup(g.name),
                          child: Icon(Ph.trash, size: 18, color: p.inkSoft),
                        ),
                      ],
                    ),
                  const SizedBox(height: 6),
                  YfQuietButton(
                    label: 'New group',
                    icon: Ph.folderSimplePlus,
                    onPage: true,
                    onTap: () async {
                      final name = await askName(context, title: 'Name of the group', hint: 'Night out');
                      if (name != null && !groups.any((g) => g.name == name)) {
                        closet.groups([...groups, CameraGroup(name, const [])]);
                      }
                    },
                  ),
                ],
              ),
            ),
            if (away.isNotEmpty) ...[
              title('Put away', 'They are not lost. Show them, and they stand on the shelf again.'),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverList.list(
                  children: [
                    for (final c in away)
                      row(
                        c,
                        Tap(
                          label: 'Show ${c.name} again',
                          round: 14,
                          tip: false,
                          onTap: () => closet.show(c.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: YfText('Show', style: YfType.strong.copyWith(color: p.accentText)),
                          ),
                        ),
                      ),
                    if (away.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: YfQuietButton(label: 'Show all', onPage: true, onTap: closet.showAll),
                      ),
                  ],
                ),
              ),
            ],
            SliverToBoxAdapter(child: SizedBox(height: 28 + pad.bottom)),
          ],
        ),
      ),
    );
  }
}

/// The page over the shelf, or in its panel.
class ArrangeRoom extends StatelessWidget {
  const ArrangeRoom({super.key});
  @override
  Widget build(BuildContext context) => Stack(
    children: [Positioned.fromRect(rect: shelfRoom(MediaQuery.sizeOf(context)), child: const ArrangePage())],
  );
}
