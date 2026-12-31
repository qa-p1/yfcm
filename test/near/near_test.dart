import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yfcm/core/errors.dart';
import 'package:yfcm/core/near/near.dart';
import 'package:yfcm/core/rust.dart';

Matcher troubled(Trouble t) => throwsA(isA<YfTrouble>().having((e) => e.trouble, 'trouble', t));

void main() {
  setUpAll(Rust.loaded);

  Future<NearHost> host({String purpose = 'photos'}) async {
    final h = await NearHost.open(purpose: purpose, name: 'Desk', only: [InternetAddress.loopbackIPv4]);
    addTearDown(h.close);
    return h;
  }

  Future<(NearChannel, NearChannel)> pair(NearHost h) async {
    final came = h.guests.first;
    final guest = await joinNear(
      NearCode.read(h.code.value.typed)!,
      purpose: h.purpose,
      name: 'Phone',
      only: [InternetAddress.loopbackIPv4],
    );
    final there = await came;
    addTearDown(guest.close);
    addTearDown(there.close);
    return (guest, there);
  }

  group('the code', () {
    test('is nine digits in three groups, the first is where the device is', () {
      final c = NearCode(digits: '482913', at: [InternetAddress('192.168.1.7')], port: 47130, purpose: 'photos');
      expect(c.typed, '007 482 913');
      final back = NearCode.read(' 007-482913 ')!;
      expect((back.last, back.digits), (7, '482913'));
      expect(back.at, isEmpty);
    });

    test('as a picture it holds everything', () {
      final c = NearCode(
        digits: '482913',
        at: [InternetAddress('192.168.1.7'), InternetAddress('10.0.0.4')],
        port: 47131,
        purpose: 'photos',
      );
      expect(c.link, 'yfcm:near/photos/482913/47131/192.168.1.7,10.0.0.4');
      for (final link in [c.link, c.link.replaceFirst('yfcm:', 'yfcm://')]) {
        final back = NearCode.read(link)!;
        expect(back.at.map((a) => a.address), ['192.168.1.7', '10.0.0.4']);
        expect((back.port, back.digits, back.purpose), (47131, '482913', 'photos'));
      }
    });

    test('never leads out of the local network', () {
      expect(NearCode.read('yfcm:near/photos/482913/47131/93.184.216.34'), isNull);
      expect(NearCode.read('yfcm:near/photos/482913/47131/93.184.216.34,10.0.0.4')!.at.single.address, '10.0.0.4');
      for (final no in ['8.8.8.8', '172.32.0.1', '100.64.0.1', '224.0.0.1', '255.255.255.255', '2001:db8::1']) {
        expect(isNear(InternetAddress(no)), isFalse, reason: no);
      }
      for (final yes in [
        '10.1.2.3',
        '172.16.0.1',
        '172.31.255.1',
        '192.168.0.9',
        '169.254.3.4',
        '127.0.0.1',
        'fe80::1',
      ]) {
        expect(isNear(InternetAddress(yes)), isTrue, reason: yes);
      }
    });

    test('that is none says so', () {
      for (final no in ['', '12', '1234567890', '256 482 913', 'yfcm:look/abc', 'yfcm:near/x', 'hello']) {
        expect(NearCode.read(no), isNull, reason: no);
      }
    });
  });

  test('two devices meet with the typed code and talk in both directions', () async {
    final h = await host();
    final (guest, there) = await pair(h);
    expect((guest.name, there.name), ('Desk', 'Phone'));
    final heard = StreamIterator(there.messages), back = StreamIterator(guest.messages);
    await guest.send({'kind': 'hello', 'n': 1}, bytes: Uint8List.fromList([1, 2, 3]));
    expect(await heard.moveNext(), isTrue);
    expect(heard.current.kind, 'hello');
    expect(heard.current.head['n'], 1);
    expect(heard.current.bytes, [1, 2, 3]);
    await there.send({'kind': 'yes'});
    expect(await back.moveNext(), isTrue);
    expect(back.current.kind, 'yes');
    expect(back.current.bytes, isEmpty);
  });

  test('messages that are sent at once come in their order', () async {
    final (guest, there) = await pair(await host());
    unawaited(
      [
        for (var i = 0; i < 60; i++) guest.send({'kind': 'n', 'n': i}, bytes: Uint8List(i * 997)),
      ].wait,
    );
    final got = await there.messages.take(60).toList();
    expect([for (final m in got) m.head['n']], [for (var i = 0; i < 60; i++) i]);
    expect([for (final m in got) m.bytes.length], [for (var i = 0; i < 60; i++) i * 997]);
  });

  test('nothing that was said can be read on the way', () async {
    final h = await host();
    // Stands between the two and writes down all that goes through.
    final seen = BytesBuilder();
    final between = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(between.close);
    between.listen((a) async {
      final b = await Socket.connect(InternetAddress.loopbackIPv4, h.code.value.port);
      a.listen((d) {
        seen.add(d);
        b.add(d);
      }, onDone: b.destroy);
      b.listen((d) {
        seen.add(d);
        a.add(d);
      }, onDone: a.destroy);
    });
    final c = h.code.value;
    final came = h.guests.first;
    final guest = await joinNear(
      NearCode(digits: c.digits, at: [InternetAddress.loopbackIPv4], port: between.port, purpose: 'photos'),
      purpose: 'photos',
      name: 'A very secret phone',
    );
    addTearDown(guest.close);
    final there = await came;
    await guest.send({'kind': 'secret garden'});
    expect((await there.messages.first).kind, 'secret garden');
    final all = String.fromCharCodes(seen.takeBytes());
    expect(all.length, greaterThan(200));
    for (final no in ['secret', c.digits, 'photos', 'phone']) {
      expect(all.contains(no), isFalse, reason: no);
    }
  });

  test('a wrong code is refused, and after five of them there is a new one', () async {
    final h = await host();
    final first = h.code.value;
    final wrong = first.digits == '000000' ? '111111' : '000000';
    for (var i = 0; i < 5; i++) {
      await expectLater(
        joinNear(
          NearCode(digits: wrong, at: first.at, port: first.port, purpose: 'photos'),
          purpose: 'photos',
          name: 'Stranger',
        ),
        troubled(Trouble.nearWrongCode),
      );
    }
    expect(h.code.value.digits, isNot(first.digits));
    // With the new one it works.
    await pair(h);
  });

  test('a stranger who hangs up before the proof has spent a try as well', () async {
    final h = await host();
    final first = h.code.value.digits;
    for (var i = 0; i < 5; i++) {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, h.code.value.port);
      s.add([...'YFN1'.codeUnits, 0, ...List.filled(33, 0)]);
      await s.drain<void>().onError((_, _) {});
      s.destroy();
    }
    expect(h.code.value.digits, isNot(first));
  });

  test('rubbish and silence do not stop the host', () async {
    final h = await host();
    final dice = Random(1);
    for (var i = 0; i < 4; i++) {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, h.code.value.port);
      s.add([for (var j = 0; j < 300; j++) dice.nextInt(256)]);
      addTearDown(s.destroy);
      unawaited(s.drain<void>().onError((_, _) {}));
    }
    final still = await Socket.connect(InternetAddress.loopbackIPv4, h.code.value.port);
    addTearDown(still.destroy);
    await pair(h);
  });

  test('a device that waits for something else says so', () async {
    final h = await host(purpose: 'remote');
    await expectLater(joinNear(h.code.value, purpose: 'photos', name: 'Phone'), troubled(Trouble.nearOther));
  });

  test('nobody there is a plain sentence, and soon', () async {
    final clock = Stopwatch()..start();
    await expectLater(
      joinNear(
        NearCode(digits: '482913', at: [InternetAddress.loopbackIPv4], port: 9, purpose: 'photos'),
        purpose: 'photos',
        name: 'Phone',
        patience: const Duration(seconds: 1),
      ),
      troubled(Trouble.nearNobody),
    );
    expect(clock.elapsed, lessThan(const Duration(seconds: 6)));
  });

  test('when one goes, the other one hears it', () async {
    final (guest, there) = await pair(await host());
    final end = there.messages.drain<void>();
    await guest.close();
    await end.timeout(const Duration(seconds: 3));
    expect(there.open, isFalse);
    await expectLater(there.send({'kind': 'late'}), troubled(Trouble.nearGone));
  });

  test('comes again without the code after the line was cut, and only while the host is open', () async {
    final h = await host();
    final (guest, there) = await pair(h);
    await there.close();
    final came = h.guests.first;
    final again = await guest.again();
    addTearDown(again.close);
    final back = await came;
    await again.send({'kind': 'here again'});
    expect((await back.messages.first).kind, 'here again');
    await h.close();
    await expectLater(again.again(patience: const Duration(milliseconds: 300)), troubled(Trouble.nearNobody));
  });

  test('files go across whole, also when the reader is slow', () async {
    final (guest, there) = await pair(await host());
    final dir = Directory.systemTemp.createTempSync('near');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bytes = Uint8List.fromList([for (var i = 0; i < 3 << 20; i++) (i * 31 + (i >> 9)) & 255]);
    final from = File('${dir.path}/a.jpg')..writeAsBytesSync(bytes);
    final empty = File('${dir.path}/b.txt')..writeAsBytesSync(const []);
    final told = <int>[];
    final sent = () async {
      await sendFile(guest, from, about: {'shot': 'x'}, onSent: told.add);
      await sendFile(guest, empty);
    }();
    final from2 = StreamIterator(there.messages);
    await from2.moveNext();
    expect(from2.current.kind, 'file');
    expect(from2.current.head['shot'], 'x');
    expect(from2.current.head['name'], 'a.jpg');
    await takeFile(from2, File('${dir.path}/in/a.jpg'));
    expect(File('${dir.path}/in/a.jpg').readAsBytesSync(), bytes);
    await from2.moveNext();
    await takeFile(from2, File('${dir.path}/in/b.txt'));
    expect(File('${dir.path}/in/b.txt').lengthSync(), 0);
    await sent;
    expect(told.last, bytes.length);
  });

  test('a file that is cut off leaves nothing behind', () async {
    final (guest, there) = await pair(await host());
    final dir = Directory.systemTemp.createTempSync('near');
    addTearDown(() => dir.deleteSync(recursive: true));
    await guest.send({'kind': 'file', 'name': 'a.jpg', 'size': 1000});
    await guest.send({'kind': 'part'}, bytes: Uint8List(400));
    await guest.close();
    final from = StreamIterator(there.messages);
    await from.moveNext();
    await expectLater(takeFile(from, File('${dir.path}/a.jpg')), troubled(Trouble.nearGone));
    expect(dir.listSync(), isEmpty);
  });
}
