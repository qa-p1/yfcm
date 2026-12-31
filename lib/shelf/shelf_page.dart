import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'cameras_list.dart';
import 'grow.dart';

/// The three pages of the shelf.
enum ShelfTab {
  cameras('Cameras'),
  frames('Frames'),
  yours('Yours');

  const ShelfTab(this.label);
  final String label;
}

/// Everything there is to put on a picture, in a sheet that follows the finger. The picture stays live above it, or beside
/// it where there is room.
class ShelfPage extends ConsumerStatefulWidget {
  const ShelfPage({super.key, this.tab = ShelfTab.cameras, this.onClose});
  final ShelfTab tab;

  /// Set when it stands as a panel of another page. Then it fills its box and is no page of its own.
  final VoidCallback? onClose;

  @override
  ConsumerState<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends ConsumerState<ShelfPage> {
  late var _tab = widget.tab;
  final _sheet = DraggableScrollableController();
  final _alone = ScrollController();
  bool _left = false;

  static const _low = 0.3, _usual = 0.6, _high = 0.94;

  @override
  void dispose() {
    _sheet.dispose();
    _alone.dispose();
    super.dispose();
  }

  void _close() {
    if (widget.onClose case final close?) return close();
    if (_left || !context.canPop()) return;
    _left = true;
    context.pop();
  }

  void _pull(DragUpdateDetails d) {
    if (_sheet.isAttached) _sheet.jumpTo((_sheet.size - _sheet.pixelsToSize(d.delta.dy)).clamp(0.05, _high));
  }

  void _let(DragEndDetails d) {
    if (!_sheet.isAttached) return;
    final v = -_sheet.pixelsToSize(d.velocity.pixelsPerSecond.dy);
    final to = _sheet.size + v * 0.18;
    if (to < (_low + _usual) / 2 - 0.05) return _close();
    _go(to > (_usual + _high) / 2 ? _high : _usual);
  }

  void _go(double size) {
    if (!_sheet.isAttached || _sheet.size == size) return;
    if (context.yfCalm) return _sheet.jumpTo(size);
    _sheet.animateTo(size, duration: const Duration(milliseconds: 380), curve: YfMotion.curve);
  }

  Widget _body(BuildContext context, ScrollController scroll, {required bool panel}) {
    final p = context.yf;
    final frames = ref.watch(framesPageProvider), yours = ref.watch(yoursPageProvider);
    final tabs = [
      for (final t in ShelfTab.values)
        if (switch (t) {
          ShelfTab.cameras => true,
          ShelfTab.frames => frames != null,
          ShelfTab.yours => yours != null,
        })
          t,
    ];
    final tab = tabs.contains(_tab) ? _tab : ShelfTab.cameras;
    final head = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!panel)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: p.line, borderRadius: BorderRadius.circular(2)),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, panel ? 14 : 10, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: tabs.length == 1
                    ? YfText('Cameras', style: YfType.heading.copyWith(color: p.ink))
                    : YfSegmented<ShelfTab>(
                        values: tabs,
                        labels: [for (final t in tabs) t.label],
                        value: tab,
                        onChanged: (t) => setState(() => _tab = t),
                      ),
              ),
              const SizedBox(width: 8),
              GlassButton(icon: Ph.x, label: 'Close', size: 44, onTap: _close),
            ],
          ),
        ),
      ],
    );
    return Material(
      color: p.bg,
      borderRadius: widget.onClose != null
          ? BorderRadius.circular(20)
          : panel
          ? const BorderRadius.horizontal(right: Radius.circular(28))
          : const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: BackdropGroup(
        child: SafeArea(
          top: panel,
          bottom: false,
          right: false,
          child: Column(
            children: [
              if (panel)
                head
              else
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragUpdate: _pull,
                  onVerticalDragEnd: _let,
                  child: head,
                ),
              Expanded(
                child: TweenAnimationBuilder(
                  key: ValueKey(tab),
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: pace(context, 220),
                  curve: Curves.easeOut,
                  builder: (_, v, child) => Opacity(opacity: v, child: child),
                  child: switch (tab) {
                    ShelfTab.cameras => CamerasList(scroll: scroll, onSearch: () => _go(_high)),
                    ShelfTab.frames => frames!(scroll),
                    ShelfTab.yours => yours!(scroll),
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final page = MediaQuery.sizeOf(context), panel = hasPanel(page);
    return Theme(
      data: yfTheme(YfBrand.yfcm.dark),
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
        child: Focus(
          autofocus: widget.onClose == null,
          child: ScrollConfiguration(
            // A mouse pulls the sheet and the rows as a finger does.
            behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
            child: Builder(
              builder: (context) => widget.onClose != null
                  ? _body(context, _alone, panel: true)
                  : Stack(
                      children: [
                        // A tap on the picture closes the shelf.
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            excludeFromSemantics: true,
                            onTap: _close,
                          ),
                        ),
                        if (panel)
                          Positioned.fromRect(rect: shelfRoom(page), child: _body(context, _alone, panel: true))
                        else
                          DraggableScrollableSheet(
                            controller: _sheet,
                            initialChildSize: _usual,
                            minChildSize: 0.05,
                            maxChildSize: _high,
                            snap: true,
                            snapSizes: const [_low, _usual],
                            builder: (context, scroll) => NotificationListener<DraggableScrollableNotification>(
                              onNotification: (n) {
                                if (n.extent < _low - 0.06) _close();
                                return false;
                              },
                              child: _body(context, scroll, panel: false),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
