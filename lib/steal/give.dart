import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/own.dart' as rust;
import '../core/cameras.dart';
import '../core/errors.dart';
import '../core/files/places.dart';
import '../core/files/share.dart';
import '../core/files/whole.dart';
import '../core/look/pieces.dart';
import '../core/looks.dart';
import '../core/own_cameras.dart';
import '../core/paper.dart';
import '../core/rust.dart';
import '../core/slots.dart';

/// A name that every system takes for a file.
String fileName(String s) {
  final out = s.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return out.isEmpty || out.startsWith('.') ? 'camera' : out;
}

/// Makes files of cameras, ready to be handed over.
class Giver {
  Giver(this._ref);
  final Ref _ref;

  Future<File> _file(String name, Future<void> Function(File) make) async {
    try {
      await Rust.ready();
      final f = File(p.join(_ref.read(placesProvider).cache.path, 'out', name));
      await f.parent.create(recursive: true);
      await make(f);
      return f;
    } on YfTrouble {
      rethrow;
    } on Object catch (e) {
      throw YfTrouble(isFull(e) ? Trouble.diskFull : Trouble.shareFailed, e);
    }
  }

  /// The camera as a small file of yfcm.
  Future<File> camera(Own o) =>
      _file('${fileName(o.name)}.yfcm', (f) async => writeWhole(f, await rust.ownPack(json: o.write())));

  /// Its colours as a table that other programs know, with 17, 33 or 65 steps.
  Future<File> table(Camera c, int size) => _file(
    '${fileName(c.name)} $size.cube',
    (f) => rust.cubeOut(recipe: recipeFor(c, const {}, seed: 1).write(), title: c.name, size: size, to: f.path),
  );
}

final giverProvider = Provider<Giver>(Giver.new);

/// Shows a camera as a code, and hands it on as a link or a file.
Future<void> giveCamera(BuildContext context, Own o) => showYfSheet<void>(context, builder: (_) => _Give(o));

class _Give extends ConsumerStatefulWidget {
  const _Give(this.own);
  final Own own;

  @override
  ConsumerState<_Give> createState() => _GiveState();
}

class _GiveState extends ConsumerState<_Give> {
  late final Future<(rust.Code?, String?)> _code = () async {
    if (widget.own.hasTable) return (null, null);
    await Rust.ready();
    final json = widget.own.write();
    return (await rust.ownCode(json: json), await rust.ownLink(json: json));
  }();
  bool _busy = false;

  Future<void> _file(Future<File> Function() make) async {
    setState(() => _busy = true);
    try {
      await shareFiles([(await make()).path]);
    } on YfTrouble catch (e) {
      if (mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = context.yf;
    final o = widget.own;
    final give = ref.read(giverProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            ref.watch(bodyPictureProvider)(o.camera, 64),
            const SizedBox(width: 12),
            Expanded(
              child: Text(o.camera.name, style: YfType.heading.copyWith(color: ink.ink)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (o.hasTable) ...[
          YfText(
            'Its colours stand in a table, which is too large for a code. Hand on the table.',
            style: YfType.body.copyWith(color: ink.inkSoft),
          ),
          const SizedBox(height: 16),
          YfPrimaryButton(
            label: 'Hand on the table',
            icon: Ph.export,
            busy: _busy,
            onTap: () => unawaited(_file(() => give.table(o.camera, 33))),
          ),
        ] else
          FutureBuilder(
            future: _code,
            builder: (context, got) {
              final (code, link) = got.data ?? (null, null);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (code != null) ...[
                    Center(child: CodeView(code, label: 'The code of ${o.camera.name}')),
                    const SizedBox(height: 10),
                    YfText(
                      'Scan it with yfcm on another phone. It works without a network.',
                      textAlign: TextAlign.center,
                      style: YfType.caption.copyWith(color: ink.inkSoft),
                    ),
                  ] else if (got.connectionState == ConnectionState.done)
                    YfText(
                      'It is too large for a code. The file and the link hold all of it.',
                      style: YfType.body.copyWith(color: ink.inkSoft),
                    ),
                  const SizedBox(height: 16),
                  YfPrimaryButton(
                    label: 'Hand on as a file',
                    icon: Ph.export,
                    busy: _busy,
                    onTap: () => unawaited(_file(() => give.camera(o))),
                  ),
                  const SizedBox(height: 8),
                  YfQuietButton(
                    label: 'Copy as a link',
                    icon: Ph.link,
                    onTap: link == null
                        ? null
                        : () async {
                            await Clipboard.setData(ClipboardData(text: link));
                            if (context.mounted) showYfToast(context, 'Copied. yfcm opens it from any message.');
                          },
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}

/// Writes the colours of any camera as a table for other programs.
Future<void> giveTable(BuildContext context, WidgetRef ref, Camera c) async {
  final size = await showYfSheet<int>(context, builder: (_) => _TableSize(c));
  if (size == null || !context.mounted) return;
  try {
    await shareFiles([(await ref.read(giverProvider).table(c, size)).path]);
  } on YfTrouble catch (e) {
    if (context.mounted) showYfToast(context, '${e.trouble.what} ${e.trouble.out}');
  }
}

class _TableSize extends StatefulWidget {
  const _TableSize(this.camera);
  final Camera camera;

  @override
  State<_TableSize> createState() => _TableSizeState();
}

class _TableSizeState extends State<_TableSize> {
  int _size = 33;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      YfText('Colours of ${widget.camera.name}', style: YfType.heading.copyWith(color: context.yf.ink)),
      const SizedBox(height: 6),
      YfText(
        'A .cube file for programs that cut films and edit photos. It holds colour and tone. Grain, glow and frames are '
        'no colours and stay here.',
        style: YfType.body.copyWith(color: context.yf.inkSoft),
      ),
      const SizedBox(height: 14),
      Chips<int>(
        label: 'Steps',
        values: const {17: '17, small', 33: '33, usual', 65: '65, fine'},
        selected: _size,
        onTap: (v) => setState(() => _size = v),
      ),
      const SizedBox(height: 18),
      YfPrimaryButton(label: 'Hand on', icon: Ph.export, onTap: () => Navigator.pop(context, _size)),
    ],
  );
}

/// A code with its white rim, which readers need.
class CodeView extends StatelessWidget {
  const CodeView(this.code, {super.key, required this.label, this.size = 260});
  final rust.Code code;
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: YfWords.of(label),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: CustomPaint(size: Size.square(size), painter: _CodePainter(code)),
    ),
  );
}

class _CodePainter extends CustomPainter {
  const _CodePainter(this.code);
  final rust.Code code;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Paper.white);
    final k = size.width / (code.side + 8);
    final path = Path();
    for (var y = 0; y < code.side; y++) {
      for (var x = 0; x < code.side; x++) {
        if (code.dark[y * code.side + x] == 0) continue;
        // Dark ones that stand side by side are one piece, so that no fine white line is between them.
        var n = 1;
        while (x + n < code.side && code.dark[y * code.side + x + n] != 0) {
          n++;
        }
        path.addRect(Rect.fromLTWH((x + 4) * k, (y + 4) * k, n * k, k + 0.2));
        x += n;
      }
    }
    canvas.drawPath(path, Paint()..color = Paper.black);
  }

  @override
  bool shouldRepaint(_CodePainter old) => !identical(old.code, code) && !listEquals(old.code.dark, code.dark);
}
