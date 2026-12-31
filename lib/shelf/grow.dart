import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// Where the shelf stands: over the whole page on a phone, as a panel on the left where there is room beside it.
Rect shelfRoom(Size page) =>
    page.width > page.height && page.width >= 700 ? Rect.fromLTWH(0, 0, 420, page.height) : Offset.zero & page;

bool hasPanel(Size page) => shelfRoom(page).width < page.width;

/// A page that grows out of what was tapped (its place comes as `extra`) and goes back into it.
Page<void> growPage(GoRouterState s, Widget child) => CustomTransitionPage(
  key: s.pageKey,
  opaque: false,
  transitionDuration: const Duration(milliseconds: 420),
  reverseTransitionDuration: const Duration(milliseconds: 300),
  transitionsBuilder: (context, a, _, child) =>
      _Grow(at: a, from: s.extra is Rect ? s.extra! as Rect : null, child: child),
  child: child,
);

/// The place of a widget on the page, for [growPage].
Rect? placeOf(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
}

class _Grow extends StatelessWidget {
  const _Grow({required this.at, required this.from, required this.child});
  final Animation<double> at;
  final Rect? from;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final room = shelfRoom(MediaQuery.sizeOf(context));
    if (context.yfCalm || from == null) {
      return FadeTransition(
        opacity: at,
        child: Stack(
          children: [Positioned.fromRect(rect: room, child: child)],
        ),
      );
    }
    return AnimatedBuilder(
      animation: at,
      child: child,
      builder: (context, child) {
        final t = YfMotion.curve.transform(at.value);
        final now = Rect.lerp(from, room, t)!;
        final seen = Curves.easeOut.transform((at.value / 0.35).clamp(0, 1));
        return Stack(
          children: [
            Positioned.fromRect(
              rect: now,
              child: Opacity(
                opacity: seen,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22 * (1 - t)),
                  clipBehavior: t == 1 ? Clip.none : Clip.antiAlias,
                  child: FittedBox(
                    fit: BoxFit.fitWidth,
                    alignment: Alignment.topCenter,
                    clipBehavior: Clip.none,
                    child: SizedBox.fromSize(size: room.size, child: child),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
