import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../paper.dart';
import '../shots.dart';
import 'glass.dart';

/// Lets a person choose photos of the roll, in the order of their taps. Empty when they did not.
Future<List<Shot>> pickShots(
  BuildContext context, {
  required String title,
  int most = 9,
  int least = 1,
  bool films = false,
}) async =>
    await showYfSheet<List<Shot>>(
      context,
      builder: (_) => _Picker(title: title, most: most, least: least, films: films),
    ) ??
    const [];

class _Picker extends ConsumerStatefulWidget {
  const _Picker({required this.title, required this.most, required this.least, required this.films});
  final String title;
  final int most;
  final int least;

  /// Films can be chosen too.
  final bool films;

  @override
  ConsumerState<_Picker> createState() => _PickerState();
}

class _PickerState extends ConsumerState<_Picker> {
  final _picked = <Shot>[];

  void _tap(Shot s) {
    if (widget.most == 1) return Navigator.pop(context, [s]);
    setState(() {
      if (!_picked.remove(s) && _picked.length < widget.most) _picked.add(s);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final all = [
      for (final s in ref.watch(rollProvider))
        if (s.seen > 0 && (widget.films || !s.isFilm)) s,
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        YfText(widget.title, style: YfType.heading.copyWith(color: p.ink)),
        if (all.isEmpty)
          const YfEmpty(icon: Ph.images, title: 'No photos yet', detail: 'Take some first. They stand here then.')
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
            child: GridView.builder(
              shrinkWrap: true,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 120,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
              ),
              itemCount: all.length,
              itemBuilder: (context, i) {
                final s = all[i];
                final at = _picked.indexOf(s);
                return Tap(
                  label: '${s.isFilm ? 'Film' : 'Photo'} ${i + 1}, ${s.camera}',
                  selected: at >= 0,
                  round: 10,
                  tip: false,
                  onTap: () => _tap(s),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(
                          File(s.viewPath),
                          key: ValueKey('${s.id}-${s.seen}'),
                          fit: BoxFit.cover,
                          cacheWidth: 300,
                          errorBuilder: (_, _, _) => ColoredBox(color: p.raised),
                        ),
                      ),
                      if (s.isFilm)
                        const Align(
                          alignment: Alignment.topLeft,
                          child: Padding(
                            padding: EdgeInsets.all(6),
                            child: Icon(PhFill.filmStrip, size: 18, color: Paper.white),
                          ),
                        ),
                      if (at >= 0)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.accent, width: 3),
                          ),
                          child: Align(
                            alignment: Alignment.bottomRight,
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: CircleAvatar(
                                radius: 12,
                                backgroundColor: p.accent,
                                child: YfText('${at + 1}', style: YfType.small.copyWith(color: Paper.white)),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        if (widget.most > 1 && all.isNotEmpty)
          YfPrimaryButton(
            label: _picked.isEmpty ? 'Choose up to ${widget.most}' : 'Use ${_picked.length}',
            onTap: _picked.length < widget.least ? null : () => Navigator.pop(context, [..._picked]),
          ),
      ],
    );
  }
}
