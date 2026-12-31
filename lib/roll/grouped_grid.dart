import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// Where headings and squares stand in one long list. It finds a place by halving, so 50 000 photos scroll as 50 do.
class GroupedLayout extends SliverGridLayout {
  GroupedLayout(this.counts, {required this.columns, required this.wide, required this.head, this.gap = 2})
    : cell = (wide - gap * (columns - 1)) / columns {
    var child = 0;
    var top = 0.0;
    for (final n in counts) {
      _first.add(child);
      _top.add(top);
      child += n + 1;
      top += head + _rows(n) * (cell + gap);
    }
    children = child;
    high = top;
  }

  final List<int> counts;
  final int columns;
  final double wide;
  final double head;
  final double gap;
  final double cell;
  late final int children;
  late final double high;

  /// For each group the number of its heading among all children, and where it stands.
  final _first = <int>[];
  final _top = <double>[];

  int _rows(int n) => (n + columns - 1) ~/ columns;

  /// The last entry of `all` that is not after `at`.
  static int _last<T extends num>(List<T> all, num at) {
    var (low, high) = (0, all.length - 1);
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      if (all[mid] <= at) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }

  /// Which group a child is in, and its number there. -1 is the heading.
  (int, int) groupOf(int child) {
    final g = _last(_first, child);
    return (g, child - _first[g] - 1);
  }

  /// Where a group starts.
  double topOf(int group) => _top[group];

  /// The group that stands at this height.
  int groupAt(double offset) => _last(_top, offset);

  @override
  double computeMaxScrollOffset(int childCount) => childCount == 0 ? 0 : high;

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final (g, i) = groupOf(index);
    if (i < 0) {
      return SliverGridGeometry(scrollOffset: _top[g], crossAxisOffset: 0, mainAxisExtent: head, crossAxisExtent: wide);
    }
    return SliverGridGeometry(
      scrollOffset: _top[g] + head + (i ~/ columns) * (cell + gap),
      crossAxisOffset: (i % columns) * (cell + gap),
      mainAxisExtent: cell,
      crossAxisExtent: cell,
    );
  }

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) {
    if (counts.isEmpty) return 0;
    final g = groupAt(max(0, scrollOffset)), down = scrollOffset - _top[g] - head;
    if (down < 0) return _first[g];
    return min(_first[g] + 1 + (down ~/ (cell + gap)) * columns, _first[g] + counts[g]);
  }

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) {
    if (counts.isEmpty) return 0;
    final g = groupAt(max(0, scrollOffset)), down = scrollOffset - _top[g] - head;
    if (down <= 0) return _first[g];
    return min(_first[g] + ((down ~/ (cell + gap)) + 1) * columns, _first[g] + counts[g]);
  }
}

class _Delegate extends SliverGridDelegate {
  const _Delegate(this.counts, this.columns, this.head);
  final List<int> counts;
  final int columns;
  final double head;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      GroupedLayout(counts, columns: columns, wide: constraints.crossAxisExtent, head: head);

  @override
  bool shouldRelayout(_Delegate old) => old.columns != columns || old.head != head || !identical(old.counts, counts);
}

/// Squares under headings.
class GroupedGrid extends StatelessWidget {
  GroupedGrid({super.key, required this.groups, required this.columns, required this.cell, this.side})
    : counts = [for (final g in groups) g.$2];

  /// Names of the groups and how many squares each has.
  final List<(String, int)> groups;
  final List<int> counts;
  final int columns;
  final Widget Function(int group, int i) cell;

  /// What stands at the end of a heading.
  final Widget Function(int group)? side;

  /// How high a heading is, with the size of words that the person chose.
  static double headOf(BuildContext context) =>
      max(44, MediaQuery.textScalerOf(context).scale(YfType.title.fontSize!) * 1.25 + 22);

  @override
  Widget build(BuildContext context) {
    final head = headOf(context);
    final places = GroupedLayout(counts, columns: columns, wide: 100, head: head);
    return SliverGrid(
      gridDelegate: _Delegate(counts, columns, head),
      delegate: SliverChildBuilderDelegate(childCount: places.children, (context, child) {
        final (g, i) = places.groupOf(child);
        if (i >= 0) return cell(g, i);
        return Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 6, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: YfText(
                    groups[g].$1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: YfType.title.copyWith(color: context.yf.ink),
                  ),
                ),
              ),
              ?side?.call(g),
            ],
          ),
        );
      }),
    );
  }
}
