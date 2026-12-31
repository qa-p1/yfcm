import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../../core/depth.dart';
import '../../core/paper.dart';
import '../../core/settings.dart';
import '../../core/shooter.dart';
import '../../core/widgets/glass.dart';
import '../colours.dart';
import 'over.dart';
import 'panels.dart';

/// The words and pictures of the shapes of blur.
const blurWords = <String, (String word, IconData icon)>{
  'round': ('Round', Ph.circle),
  'six': ('Six blades', Ph.hexagon),
  'eight': ('Eight blades', Ph.octagon),
  'heart': ('Hearts', Ph.heart),
  'star': ('Stars', Ph.star),
  'cat': ('Cat eyes', Ph.eye),
  'swirl': ('Swirl', Ph.spiral),
};

enum _Row { blur, shape, behind }

/// One row of what is changed, with three words at its end that say what that is.
class PortraitPanel extends ConsumerStatefulWidget {
  const PortraitPanel({super.key});

  @override
  ConsumerState<PortraitPanel> createState() => _PortraitPanelState();
}

class _PortraitPanelState extends ConsumerState<PortraitPanel> {
  _Row _row = _Row.blur;

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final f = s.pick(portraitF).toDouble();
    final shape = s.pick(portraitShape), behind = s.pick(portraitBehind), size = s.pick(portraitSize);
    final knows = ref.watch(shooterProvider.select((s) => s.capture.depth));
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        AnimatedSwitcher(
          duration: pace(context, 180),
          child: ModeBar(
            key: ValueKey(_row),
            children: switch (_row) {
              _Row.blur => [
                for (final a in apertures)
                  ModeWord(
                    apertureName(a),
                    label: 'Blur ${apertureName(a)}',
                    on: a == f,
                    onTap: () => ref.remember(portraitF, a),
                  ),
              ],
              _Row.shape => [
                for (final MapEntry(key: k, value: (word, icon)) in blurWords.entries)
                  ModeWord(word, label: word, icon: icon, on: k == shape, onTap: () => ref.remember(portraitShape, k)),
              ],
              _Row.behind => [
                ModeWord(
                  'As it is',
                  label: 'Behind, as it is',
                  on: behind == 'none',
                  onTap: () => ref.remember(portraitBehind, 'none'),
                ),
                ModeWord(
                  'Dark',
                  label: 'Behind, dark',
                  on: behind == 'dark',
                  onTap: () => ref.remember(portraitBehind, 'dark'),
                ),
                ModeWord(
                  'Grey',
                  label: 'Behind, black and white',
                  on: behind == 'grey',
                  onTap: () => ref.remember(portraitBehind, 'grey'),
                ),
                for (final MapEntry(key: hex, value: name) in Paper.papers.entries)
                  _Dot(hex: hex, name: name, on: behind == hex, onTap: () => ref.remember(portraitBehind, hex)),
              ],
            },
          ),
        ),
        ModeBar(
          children: [
            ModeWord('Blur', label: 'Strength of the blur', on: _row == _Row.blur, onTap: () => _go(_Row.blur)),
            ModeWord('Shape', label: 'Shape of lights', on: _row == _Row.shape, onTap: () => _go(_Row.shape)),
            ModeWord('Behind', label: 'The ground behind', on: _row == _Row.behind, onTap: () => _go(_Row.behind)),
            if (!knows) ...[
              const ModeLine(),
              ModeWord(
                'Size',
                label: 'Size of the oval, $size',
                icon: Ph.arrowsOutCardinal,
                on: false,
                onTap: () {
                  final all = ovals.keys.toList();
                  ref.remember(portraitSize, all[(all.indexOf(size) + 1) % all.length]);
                },
              ),
            ],
          ],
        ),
      ],
    );
  }

  void _go(_Row r) => setState(() => _row = r);
}

/// A colour to choose, in a round field that is large enough for a finger.
class _Dot extends StatelessWidget {
  const _Dot({required this.hex, required this.name, required this.on, required this.onTap});
  final String hex;
  final String name;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    label: 'Behind, $name',
    selected: on,
    round: 22,
    tip: false,
    onTap: onTap,
    child: Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: Paper.read(hex),
        shape: BoxShape.circle,
        border: Border.all(color: on ? CameraColours.lamp : CameraColours.line, width: on ? 2.5 : 1),
      ),
    ),
  );
}

/// Where somebody stands, for cameras that do not know it, and a word at the start.
class PortraitOver extends ConsumerWidget {
  const PortraitOver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref
      ..watch(portraitOnProvider)
      ..watch(sketchProvider);
    final at = ref.watch(shooterProvider.select((s) => s.at));
    final knows = ref.watch(shooterProvider.select((s) => s.capture.depth));
    final size = ref.setting(portraitSize);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!knows) CustomPaint(painter: _OvalPainter(at ?? (0.5, 0.52), ovals[size] ?? ovals['middle']!)),
        Align(
          alignment: const Alignment(0, -0.82),
          child: AnimatedOpacity(
            opacity: at == null ? 1 : 0,
            duration: pace(context, 180),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Hint(knows ? 'Tap who should be sharp' : 'Tap to put the oval around somebody'),
            ),
          ),
        ),
      ],
    );
  }
}

class _OvalPainter extends CustomPainter {
  const _OvalPainter(this.at, this.half);
  final (double, double) at;
  final (double, double) half;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromCenter(
      center: Offset(at.$1 * size.width, at.$2 * size.height),
      width: half.$1 * 2 * size.width,
      height: half.$2 * 2 * size.height,
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = CameraColours.lamp.withValues(alpha: 0.85);
    const n = 40;
    for (var i = 0; i < n; i += 2) {
      canvas.drawArc(r, i * 6.283185 / n, 6.283185 / n, false, line);
    }
  }

  @override
  bool shouldRepaint(_OvalPainter old) => old.at != at || old.half != half;
}
