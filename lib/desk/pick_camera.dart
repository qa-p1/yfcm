import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/cameras.dart';
import '../core/looks.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';

/// Lets the person choose a camera, the favourites first. Null when they did not.
Future<Camera?> pickCamera(BuildContext context, {String? now}) => showDialog<Camera>(
  context: context,
  builder: (context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 620, maxHeight: 640),
      child: _Cameras(now: now),
    ),
  ),
);

class _Cameras extends ConsumerStatefulWidget {
  const _Cameras({this.now});
  final String? now;

  @override
  ConsumerState<_Cameras> createState() => _CamerasState();
}

class _CamerasState extends ConsumerState<_Cameras> {
  String _find = '';

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final hearts = ref.watch(heartsProvider);
    final ids = {for (final h in hearts) h.id};
    final all = [...hearts, ...(ref.watch(camerasProvider).value ?? const []).where((c) => !ids.contains(c.id))];
    final find = _find.trim().toLowerCase();
    final shown = [
      for (final c in all)
        if (find.isEmpty || '${c.name} ${c.group} ${c.year} ${c.note}'.toLowerCase().contains(find)) c,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          YfField(
            hint: 'Find a camera',
            icon: Ph.magnifyingGlass,
            autofocus: true,
            onChanged: (v) => setState(() => _find = v),
            onSubmitted: (_) {
              if (shown.isNotEmpty) Navigator.pop(context, shown.first);
            },
          ),
          const SizedBox(height: 12),
          Expanded(
            child: shown.isEmpty
                ? const YfEmpty(icon: Ph.camera, title: 'No camera like that', detail: 'Try another word.')
                : GridView.builder(
                    padding: const EdgeInsets.only(bottom: 16),
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 120,
                      mainAxisExtent: 92 + MediaQuery.textScalerOf(context).scale(20),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                    ),
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final c = shown[i], on = c.id == widget.now;
                      return Tap(
                        label: '${c.name}, ${c.year}. ${c.note}',
                        selected: on,
                        round: 16,
                        onTap: () => Navigator.pop(context, c),
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: on ? p.accentSoft : p.raised,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: on ? p.accent : p.line),
                          ),
                          child: Column(
                            children: [
                              Expanded(child: Center(child: ref.watch(bodyPictureProvider)(c, 72))),
                              Text(
                                c.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: YfType.caption.copyWith(color: p.ink),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
