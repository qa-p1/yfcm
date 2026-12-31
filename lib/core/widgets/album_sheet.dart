import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../albums.dart';
import '../looks.dart';
import '../look/pieces.dart';

/// Which album new shots go into, and whether it brings its camera back.
Future<void> showAlbums(BuildContext context) => showYfSheet<void>(context, builder: (_) => const _Albums());

/// Asks for the name of an album, old or new. Null when nothing was chosen.
Future<String?> askAlbum(BuildContext context) =>
    showYfSheet<String>(context, builder: (_) => const _Albums(ask: true));

class _Albums extends ConsumerStatefulWidget {
  const _Albums({this.ask = false});

  /// Only a name is wanted, and nothing is opened.
  final bool ask;

  @override
  ConsumerState<_Albums> createState() => _AlbumsState();
}

class _AlbumsState extends ConsumerState<_Albums> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _take(String? name) {
    if (widget.ask) {
      if (name != null) Navigator.pop(context, name);
      return;
    }
    ref.read(albumProvider.notifier).open(name);
    _name.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final open = widget.ask ? null : ref.watch(albumProvider);
    final all = {
      ...?(open == null ? null : [open.name]),
      ...ref.watch(albumNamesProvider),
    }.toList();
    final camera = ref.watch(chosenProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        YfText(widget.ask ? 'Put into an album' : 'Album', style: YfType.heading.copyWith(color: p.ink)),
        const SizedBox(height: 4),
        YfText(
          widget.ask ? 'The photos stay in the roll as well.' : 'New photos go into the open album.',
          style: YfType.body.copyWith(color: p.inkSoft),
        ),
        const SizedBox(height: 14),
        if (all.isNotEmpty || !widget.ask)
          Chips<String>(
            label: 'Album',
            values: {if (!widget.ask) '': 'No album', for (final n in all) n: n},
            selected: widget.ask ? null : open?.name ?? '',
            onTap: (n) => _take(n.isEmpty ? null : n),
          ),
        const SizedBox(height: 14),
        ListenableBuilder(
          listenable: _name,
          builder: (context, _) => YfField(
            controller: _name,
            hint: 'New album or trip',
            onSubmitted: (t) => t.trim().isEmpty ? null : _take(t.trim()),
            trailing: _name.text.trim().isEmpty
                ? null
                : YfIconButton(icon: Ph.check, label: 'Make this album', onTap: () => _take(_name.text.trim())),
          ),
        ),
        if (open != null) ...[
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: SwitchChip(
              'Remember its camera',
              on: open.look != null,
              onTap: (v) => ref.read(albumProvider.notifier).remember(v),
            ),
          ),
          const SizedBox(height: 6),
          YfText(
            open.look == null
                ? 'Then ${camera?.name ?? 'the camera'} comes back each time you open this album.'
                : 'Opening ${open.name} brings back the camera you used there last.',
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
        ],
      ],
    );
  }
}
