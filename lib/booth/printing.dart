import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/bridge/api/page.dart' as rust;
import '../core/errors.dart';

/// A paper of a printer, upright, in millimetres.
enum PrintPaper {
  photo('10 × 15 cm', 102, 152),
  small('9 × 13 cm', 89, 127),
  middle('13 × 18 cm', 127, 178),
  large('15 × 20 cm', 152, 203),
  great('20 × 25 cm', 203, 254),
  square('10 × 10 cm', 102, 102),
  pocket('5 × 7.6 cm', 50.8, 76.2),
  a6('A6', 105, 148),
  a5('A5', 148, 210),
  a4('A4', 210, 297),
  a3('A3', 297, 420),
  letter('Letter', 215.9, 279.4);

  const PrintPaper(this.word, this.wide, this.high);
  final String word;
  final double wide;
  final double high;
}

/// How large the photos are on the paper, upright, in millimetres. Without a size they share the paper.
enum PrintSize {
  whole('Whole paper', 0, 0),
  two('Two on a paper', 0, 0),
  four('Four on a paper', 0, 0),
  photo('10 × 15 cm', 102, 152),
  small('9 × 13 cm', 89, 127),
  wallet('5.4 × 8.6 cm, for a wallet', 54, 86),
  passport('3.5 × 4.5 cm, for a passport', 35, 45),
  mini('4.6 × 6.2 cm, like a mini', 46, 62),

  /// What the page itself says, for strips of the booth.
  own('Its own size', 0, 0);

  const PrintSize(this.word, this.wide, this.high);
  final String word;
  final double wide;
  final double high;
}

/// A finished photo for the printer.
typedef PrintFile = ({String path, double ratio});

/// How many of a size lie on a paper: across, down, and whether the paper lies.
({int across, int down, bool lying}) gridOf(double paperWide, double paperHigh, double wide, double high) {
  // Papers and photos of one name may differ by a hair.
  int fits(double room, double each) => ((room + 0.6) / each).floor();
  final up = (fits(paperWide, wide), fits(paperHigh, high));
  final lying = (fits(paperHigh, wide), fits(paperWide, high));
  final turn = lying.$1 * lying.$2 > up.$1 * up.$2;
  final (a, d) = turn ? lying : up;
  return (across: a, down: d, lying: turn);
}

/// How many of a size lie on a paper.
int many(PrintPaper p, double wide, double high) {
  final g = gridOf(p.wide, p.high, wide, high);
  return g.across * g.down;
}

/// Lays photos onto sheets, one after the other, each `copies` times. All in millimetres from the upper left corner.
List<rust.PrintSheet> layOut(
  List<PrintFile> files, {
  required PrintPaper paper,
  required PrintSize size,
  (double, double)? own,
  int copies = 1,
  double border = 0,
  bool fill = true,
  bool cuts = true,
}) {
  final all = [
    for (final f in files)
      for (var i = 0; i < copies; i++) f,
  ];
  if (all.isEmpty) return const [];
  final upright = all.where((f) => f.ratio <= 1).length * 2 >= all.length;
  // The paper lies when it holds more that way.
  var w = paper.wide, h = paper.high;
  var each = size == PrintSize.own ? own ?? (w, h) : (size.wide, size.high);
  var across = 1, down = 1;
  switch (size) {
    case PrintSize.whole:
      if (!upright) (w, h) = (h, w);
      each = (w, h);
    case PrintSize.two:
      // Two upright photos stand side by side on paper that lies, two lying ones over each other on paper that stands.
      if (upright) (w, h) = (h, w);
      (across, down) = upright ? (2, 1) : (1, 2);
      each = (w / across, h / down);
    case PrintSize.four:
      if (!upright) (w, h) = (h, w);
      (across, down) = (2, 2);
      each = (w / 2, h / 2);
    default:
      final g = gridOf(w, h, each.$1, each.$2);
      if (g.lying) (w, h) = (h, w);
      (across, down) = (max(1, g.across), max(1, g.down));
      // Larger than the paper: it is made as large as the paper allows.
      final k = min(1.0, min(w / each.$1, h / each.$2));
      if (g.across * g.down == 0) each = (each.$1 * k, each.$2 * k);
  }
  final (ew, eh) = each;
  final left = max(0.0, (w - across * ew) / 2), top = max(0.0, (h - down * eh) / 2);
  final sheets = <rust.PrintSheet>[];
  final full = across * down;
  for (var i = 0; i < all.length; i += full) {
    final some = all.skip(i).take(full).toList();
    final photos = <rust.PrintPhoto>[], lines = <rust.PrintCut>[];
    for (final (n, f) in some.indexed) {
      final x = left + n % across * ew, y = top + n ~/ across * eh;
      final b = min(border, min(ew, eh) * 0.3);
      photos.add(
        rust.PrintPhoto(
          file: f.path,
          left: x + b,
          top: y + b,
          wide: ew - 2 * b,
          high: eh - 2 * b,
          fill: fill,
          // A lying photo is turned into an upright place, and the other way round.
          turned: (f.ratio - 1) * (ew / eh - 1) < 0,
        ),
      );
    }
    if (cuts && (full > 1 || left > 1 || top > 1)) {
      const over = 6.0;
      final columns = min(across, some.length), rows = (some.length / across).ceil();
      final right = left + columns * ew, bottom = top + rows * eh;
      for (var c = 0; c <= columns; c++) {
        final x = left + c * ew;
        if (x < 0.5 || x > w - 0.5) continue;
        lines.add(rust.PrintCut(x0: x, y0: max(0, top - over), x1: x, y1: min(h, bottom + over)));
      }
      for (var r = 0; r <= rows; r++) {
        final y = top + r * eh;
        if (y < 0.5 || y > h - 0.5) continue;
        lines.add(rust.PrintCut(x0: max(0, left - over), y0: y, x1: min(w, right + over), y1: y));
      }
    }
    sheets.add(rust.PrintSheet(wide: w, high: h, photos: photos, cuts: lines));
  }
  return sheets;
}

/// Gives a PDF to the printers of the system. Phones have a page for that, computers open the file, and their reader
/// prints it. A test puts another one in.
typedef HandToPrinter = Future<void> Function(File pdf, String title, {required double wide, required double high});

final printerProvider = Provider<HandToPrinter>(
  (ref) => (pdf, title, {required wide, required high}) async {
    try {
      if (Platform.isLinux) {
        await Process.start('xdg-open', [pdf.path], mode: ProcessStartMode.detached);
      } else if (Platform.isMacOS) {
        await Process.start('open', [pdf.path], mode: ProcessStartMode.detached);
      } else if (Platform.isWindows) {
        await Process.start('explorer', [pdf.path], mode: ProcessStartMode.detached);
      } else {
        await const MethodChannel('yfcm/paper')
            .invokeMethod<void>('print', {'path': pdf.path, 'title': title, 'wide': wide, 'high': high});
      }
    } on Object catch (e) {
      throw YfTrouble(Trouble.printFailed, e);
    }
  },
);
