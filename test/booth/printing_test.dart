import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/booth/printing.dart';

void main() {
  PrintFile photo(double ratio) => (path: 'a.jpg', ratio: ratio);
  double round(double v) => (v * 10).round() / 10;

  test('two strips of the booth lie on one paper of 10 by 15, with a cut between them', () {
    final s = layOut([photo(1 / 3)], paper: PrintPaper.photo, size: PrintSize.own, own: (50, 150), copies: 2);
    expect(s, hasLength(1));
    expect((s.single.wide, s.single.high), (102, 152));
    expect(s.single.photos.map((p) => (round(p.left), round(p.top), p.wide, p.high, p.turned)), [
      (1.0, 1.0, 50, 150, false),
      (51.0, 1.0, 50, 150, false),
    ]);
    expect(s.single.cuts.where((c) => c.x0 == c.x1).map((c) => round(c.x0)), [1, 51, 101]);
  });

  test('photos for a passport fill a paper, and what is too much goes onto the next', () {
    final s = layOut([photo(0.75)], paper: PrintPaper.photo, size: PrintSize.passport, copies: 9);
    // 10 by 15 holds eight, lying: four across and two down.
    expect(s.map((s) => s.photos.length), [8, 1]);
    expect((s.first.wide, s.first.high), (152, 102));
    for (final p in s.first.photos) {
      expect((p.wide, p.high), (35, 45));
      expect(p.left >= 0 && p.top >= 0 && p.left + p.wide <= 152 && p.top + p.high <= 102, isTrue);
    }
    // The lines go around the one photo of the last sheet only.
    expect(s.last.cuts, hasLength(4));
  });

  test('the paper turns with the photo, and a photo turns with its place', () {
    final whole = layOut([photo(1.5)], paper: PrintPaper.photo, size: PrintSize.whole).single;
    expect((whole.wide, whole.high, whole.photos.single.turned), (152, 102, false));
    expect(whole.cuts, isEmpty);
    final two = layOut([photo(0.75), photo(1.5)], paper: PrintPaper.a4, size: PrintSize.two).single;
    expect((two.wide, two.high), (297, 210));
    expect(two.photos.map((p) => p.turned), [false, true]);
    expect(two.cuts, hasLength(1));
  });

  test('a border stays white around each photo, and a size larger than the paper is made to fit', () {
    final b = layOut([photo(0.75)], paper: PrintPaper.photo, size: PrintSize.whole, border: 5).single.photos.single;
    expect((b.left, b.top, b.wide, b.high), (5, 5, 92, 142));
    final p = layOut([photo(0.67)], paper: PrintPaper.pocket, size: PrintSize.photo).single;
    expect(p.photos.single.wide <= p.wide && p.photos.single.high <= p.high, isTrue);
  });
}
