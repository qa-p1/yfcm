// Pictures of the bodies for the eye. Does nothing unless YFCM_SHEETS names a folder: see tool/bodies.sh.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/body/painter.dart';
import 'package:yfcm/core/cameras.dart';

final _folder = Platform.environment['YFCM_SHEETS'];
final _only = (Platform.environment['YFCM_ONLY'] ?? '').split(',').where((s) => s.isNotEmpty).toList();

Future<void> _fonts() async {
  for (final (name, file) in [
    ('Bricolage', 'BricolageGrotesque'),
    ('PhosphorRegular', 'Phosphor-Regular'),
    ('PhosphorBold', 'Phosphor-Bold'),
    ('PhosphorFill', 'Phosphor-Fill'),
  ]) {
    final bytes = File('packages/yf_kit/fonts/$file.ttf').readAsBytesSync();
    await (FontLoader('packages/yf_kit/$name')..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  }
}

/// Draws cells next to each other onto the ground of the shelf.
Future<void> _sheet(
  String name,
  List<Camera> all,
  BodySide side,
  double cell,
  int cols, {
  double ratio = 1,
  bool light = false,
}) async {
  final h = cell * side.size.height / side.size.width, gap = cell * 0.08;
  final rows = (all.length / cols).ceil();
  final w = (cols * (cell + gap) + gap) * ratio, whole = (rows * (h + gap) + gap) * ratio;
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec)..scale(ratio);
  c.drawPaint(ui.Paint()..color = light ? const ui.Color(0xFFFFFFFF) : const ui.Color(0xFF1D1512));
  for (final (i, cam) in all.indexed) {
    c.save();
    c.translate(gap + (i % cols) * (cell + gap), gap + (i ~/ cols) * (h + gap));
    BodyPainter(BodySketch.of(cam, side), ratio: ratio).paint(c, ui.Size(cell, h));
    c.restore();
  }
  final image = await rec.endRecording().toImage(w.round(), whole.round());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  test('sheets', skip: _folder == null, () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Directory(_folder!).createSync(recursive: true);
    await _fonts();
    final all = readCameras(File('assets/cameras.jsonl').readAsStringSync());
    final some = _only.isEmpty ? all : [for (final id in _only) all.firstWhere((c) => c.id == id)];
    final big = double.parse(Platform.environment['YFCM_BIG'] ?? '0');
    final cols = int.parse(Platform.environment['YFCM_COLS'] ?? '2');
    for (final side in BodySide.values) {
      final want = Platform.environment['YFCM_SIDE'], name = side.name;
      if (want != null && want != name) continue;
      if (big > 0) {
        await _sheet('$name-big', some, side, big, cols, light: Platform.environment['YFCM_LIGHT'] != null);
        continue;
      }
      final cell = side == BodySide.front ? 96.0 : 72.0;
      await _sheet('${name}s', some, side, cell, 11, ratio: 2);
      await _sheet('${name}s-light', some, side, cell, 11, ratio: 2, light: true);
      if (side == BodySide.front) await _sheet('button', some, side, 32, 11, ratio: 3);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
