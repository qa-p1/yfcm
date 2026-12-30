import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/body/painter.dart';
import 'package:yfcm/body/shapes.dart';
import 'package:yfcm/core/cameras.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final all = readCameras(File('assets/cameras.jsonl').readAsStringSync());

  BodyPlan plan(Camera c, BodySide side) => BodyPlan(BodySketch.of(c, side), px: 3);

  bool meet(BodyControl a, BodyControl b) {
    if (!a.round && b.round) return meet(b, a);
    final p = a.rect.deflate(0.4), q = b.rect.deflate(0.4);
    if (!a.round) return p.overlaps(q);
    if (b.round) return (p.center - q.center).distance < p.width / 2 + q.width / 2;
    final near = Offset(p.center.dx.clamp(q.left, q.right), p.center.dy.clamp(q.top, q.bottom));
    return (near - p.center).distance < p.width / 2;
  }

  test('every camera has a front of its own', () {
    for (final c in all) {
      final p = plan(c, BodySide.front);
      expect(p.still.approximateBytesUsed, greaterThan(0), reason: c.id);
      expect(p.layout.controls, isEmpty, reason: c.id);
    }
  });

  test('on every back the picture is large and all parts can be reached', () {
    final wrong = <String>[];
    for (final c in all) {
      final l = plan(c, BodySide.back).layout, room = Offset.zero & l.size;
      void no(bool bad, String why) {
        if (bad) wrong.add('${c.id}: $why');
      }

      final wide = c.shape ?? 4 / 3, ratio = wide < 1 ? wide : 1 / wide;
      no((l.picture.width / l.picture.height - ratio).abs() > 0.01, 'the picture has the wrong shape ${l.picture}');
      no(l.picture.longestSide < (ratio > 0.9 ? 70 : 90), 'the picture is small ${l.picture}');
      no(!room.contains(l.picture.topLeft) || !room.contains(l.picture.bottomRight), 'the picture hangs over');
      final uses = [for (final x in l.controls) x.use];
      no(uses.toSet().length != uses.length, 'a use twice $uses');
      for (final must in [
        BodyUse.shutter,
        BodyUse.light,
        BodyUse.roll,
        BodyUse.controls,
        if (c.flash != 'none') BodyUse.flash,
      ]) {
        no(!uses.contains(must), 'no ${must.name}');
      }
      no(c.flash == 'none' && uses.contains(BodyUse.flash), 'a flash switch without a flash');
      no(!uses.contains(BodyUse.turn), 'no turn');
      for (final (i, x) in l.controls.indexed) {
        final r = x.rect;
        no(r.shortestSide < 13.99, '${x.use.name} is small');
        no(
          r.left < -0.01 || r.top < -0.01 || r.right > room.right + 0.01 || r.bottom > room.bottom + 0.01,
          '${x.use.name} hangs over $r',
        );
        no(r.deflate(0.5).overlaps(l.picture), '${x.use.name} lies on the picture $r ${l.picture}');
        for (final y in l.controls.skip(i + 1)) {
          no(meet(x, y), '${x.use.name} and ${y.use.name} overlap $r ${y.rect}');
        }
      }
    }
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('what moves is drawn where it stands, and only that', () {
    final c = all.firstWhere((c) => c.id == 'marigold');
    final p = plan(c, BodySide.back);
    for (final v in [0.0, 0.4, 1.0]) {
      final rec = PictureRecorder();
      p.paint(Canvas(rec), BodyState({for (final u in BodyUse.values) u: v}, '7'), BodyLayer.moving);
      expect(rec.endRecording().approximateBytesUsed, lessThan(p.still.approximateBytesUsed));
    }
    expect(p.layout.at(p.layout.shutter.rect.center)?.use, BodyUse.shutter);
    expect(p.layout.at(p.layout.picture.center), isNull);
  });

  test('a camera that somebody made can have any shape, matter and colours', () {
    const stuffs = [
      'gloss',
      'brushed',
      'steel',
      'satin',
      'pearl',
      'plastic',
      'rubber',
      'metal',
      'matte',
      'card',
      'clear',
      'leather',
      'wood',
    ];
    expect({for (final c in all) c.body.material}.difference(stuffs.toSet()), isEmpty);
    expect({for (final c in all) c.body.shape}.difference(bodyShapes.keys.toSet()), isEmpty);
    const colours = [(0xFFFFFFFF, 0xFF000000), (0xFF000000, 0xFF000000), (0xFF2F80ED, 0xFFFFC107)];
    for (final shape in [...bodyShapes.keys, 'something new']) {
      for (final stuff in stuffs) {
        final (a, b) = colours[(shape.length + stuff.length) % 3];
        for (final side in BodySide.values) {
          final s = BodySketch(
            BodyLook(shape, stuff, a, b, ''),
            id: 'own-1',
            side: side,
            flashes: stuff.length.isEven,
            shape: 1.5,
          );
          final p = BodyPlan(s, px: 1.2);
          p.paint(Canvas(PictureRecorder()), const BodyState());
          if (side == BodySide.front) continue;
          expect(p.layout.picture.width / p.layout.picture.height, closeTo(1 / 1.5, 0.01), reason: shape);
          expect(
            (Offset.zero & p.layout.size).contains(p.layout.picture.bottomRight),
            isTrue,
            reason: '$shape ${p.layout.picture}',
          );
          expect(p.layout.of(BodyUse.shutter), isNotNull, reason: shape);
          final uses = [for (final x in p.layout.controls) x.use];
          expect(uses.toSet().length, uses.length, reason: '$shape $uses');
          if (!s.flashes) expect(uses, isNot(contains(BodyUse.flash)), reason: shape);
          if (s.flashes && uses.contains(BodyUse.cameras)) expect(uses, contains(BodyUse.flash), reason: shape);
          for (final x in p.layout.controls) {
            expect(x.rect.deflate(0.5).overlaps(p.layout.picture), isFalse, reason: '$shape ${x.use.name}');
          }
        }
      }
    }
  });
}
