import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/body/painter.dart';
import 'package:yfcm/core/cameras.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final all = readCameras(File('assets/cameras.jsonl').readAsStringSync());

  BodyPlan plan(Camera c, BodySide side) =>
      BodyPlan(c.body, side, id: c.id, flashes: c.flash != 'none', shape: c.shape ?? 4 / 3, px: 3);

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
      for (final must in [BodyUse.shutter, BodyUse.light, BodyUse.roll, BodyUse.controls, if (c.flash != 'none') BodyUse.flash]) {
        no(!uses.contains(must), 'no ${must.name}');
      }
      no(c.flash == 'none' && uses.contains(BodyUse.flash), 'a flash switch without a flash');
      no(!uses.contains(BodyUse.turn), 'no turn');
      for (final (i, x) in l.controls.indexed) {
        final r = x.rect;
        no(r.shortestSide < 13.99, '${x.use.name} is small');
        no(r.left < -0.01 || r.top < -0.01 || r.right > room.right + 0.01 || r.bottom > room.bottom + 0.01, '${x.use.name} hangs over $r');
        no(r.deflate(0.5).overlaps(l.picture), '${x.use.name} lies on the picture $r ${l.picture}');
        for (final y in l.controls.skip(i + 1)) {
          no(meet(x, y), '${x.use.name} and ${y.use.name} overlap $r ${y.rect}');
        }
      }
    }
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });
}
