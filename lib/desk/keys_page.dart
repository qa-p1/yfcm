import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/keys.dart';

/// All keys on one page. It is the same list that the pages bind.
class KeysPage extends StatelessWidget {
  const KeysPage({super.key});

  @override
  Widget build(BuildContext context) => KeyBinds(
    autofocus: true,
    binds: {YfKey.backFromAll: (_) => context.pop(), YfKey.help: (_) => context.pop()},
    child: YfPage(
      title: 'Keys',
      maxWidth: 1040,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final columns = (box.maxWidth / 330).floor().clamp(1, 3);
            // The longest list goes into the column that has the least.
            final piles = List.generate(columns, (_) => <KeyPlace>[]);
            final high = List.filled(columns, 0);
            final places = [...KeyPlace.values];
            for (final place in places) {
              final n = _of(place).length + 2;
              var to = 0;
              for (var i = 1; i < columns; i++) {
                if (high[i] < high[to]) to = i;
              }
              piles[to].add(place);
              high[to] += n;
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 14,
              children: [
                for (final pile in piles)
                  Expanded(child: Column(spacing: 14, children: [for (final place in pile) _Place(place)])),
              ],
            );
          },
        ),
      ],
    ),
  );

  static List<YfKey> _of(KeyPlace place) => [
    for (final k in YfKey.values)
      if (k.place == place) k,
  ];
}

class _Place extends StatelessWidget {
  const _Place(this.place);
  final KeyPlace place;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return YfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: YfText(place.words, style: YfType.title.copyWith(color: p.ink)),
          ),
          const SizedBox(height: 8),
          for (final k in KeysPage._of(place))
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                // Large words push the caps into a line of their own.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    YfText(k.words, style: YfType.body.copyWith(color: p.inkSoft)),
                    KeyCaps(k),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The caps of a key, as they look on the keyboard.
class KeyCaps extends StatelessWidget {
  const KeyCaps(this.of, {super.key});
  final YfKey of;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final c in of.caps)
          Container(
            constraints: const BoxConstraints(minWidth: 28),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: p.raised,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.line),
            ),
            // As narrow as its word.
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: YfText(c, style: YfType.caption.copyWith(color: p.ink)),
            ),
          ),
      ],
    );
  }
}
