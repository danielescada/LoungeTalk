import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/invite.dart';
import 'package:lounge_talk/src/ui/qr.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('dice produce independent 32-character alphanumeric credentials', () {
    final samples = List.generate(200, (_) => rollCredential());
    expect(samples.toSet().length, samples.length);
    for (final sample in samples) {
      expect(sample, matches(r'^[a-zA-Z0-9]{32}$'));
      expect(sample, matches('[0-9]'));
      expect(sample, matches('[a-z]'));
      expect(sample, matches('[A-Z]'));
      expect(validRoom(sample), isTrue);
    }
  });

  test('local QR requests discovery only and direct QR keeps its endpoint', () {
    final name = rollCredential();
    final local = Invite(name);
    expect(local.text, 'lounge://local/$name');
    expect(Invite.parse(local.text).destination, isNull);
    final remote = Invite(name, Destination.parse('[2001:db8::43]:42111'));
    expect(
      Invite.parse(remote.text).destination!.address,
      '[2001:db8::43]:42111',
    );
  });

  test(
    'arbitrary URLs, passwords in URLs and malformed invitations are rejected',
    () {
      for (final url in [
        'not a lounge',
        'https://192.0.2.23/abc',
        'lounge://local/',
        'lounge://local/x?password=demo',
        'lounge://example.com/test',
        'lounge://192.0.2.1:4000/name#secret',
        'lounge://user@192.0.2.3/room',
        'lounge://local/one/two',
        'lounge://local/%00',
        'lounge://local:0/Casa',
        'lounge://local/%',
        'lounge://local/%FA',
        'lounge://local/%20Casa',
        'lounge://local/Casa%20',
        'lounge://192.0.2.1:0/Casa',
        'lounge://192.0.2.1:/Casa',
        'lounge://192.0.2.1:65536/Casa',
        'lounge://[::1]:0/Casa',
        'lounge://[0:0:0:0:0:0:0:0]/Casa',
        'lounge://[::ffff:255.255.255.255]/Casa',
        'lounge://224.0.0.1/Casa',
        'lounge://local/${'z' * 97}',
      ]) {
        expect(() => Invite.parse(url), throwsFormatException, reason: url);
      }
    },
  );

  test('a port is optional but never silently replaced', () {
    for (final (input, expected) in [
      ('192.0.2.3', '192.0.2.3:42850'),
      ('192.0.2.3:65535', '192.0.2.3:65535'),
      ('[2001:db8::1]', '[2001:db8::1]:42850'),
      ('2001:db8::2', '[2001:db8::2]:42850'),
      ('[2001:db8::2]:22', '[2001:db8::2]:22'),
      ('[::ffff:192.0.2.3]:12000', '192.0.2.3:12000'),
    ]) {
      expect(Destination.parse(input).address, expected);
      final invite = Invite.parse('  lounge://$input/Caf%C3%A9%20%2F%20%25  ');
      expect(invite.destination!.address, expected);
      expect(invite.room, 'Café / %');
    }
  });

  test(
    'QR image round-trip with accents, a long label, IPv4 and IPv6',
    () async {
      for (final invite in [
        const Invite('Café / Amigos 🎤'),
        Invite('Noite de jogos', Destination.parse('192.0.2.3')),
        Invite(rollCredential(), Destination.parse('[2001:db8::1]:40707')),
        Invite('🥑' * 24, Destination.parse('[2001:db8::1]:40707')),
      ]) {
        final png = await InvitePainter(invite.text).png();
        final decoded = await readQrImage(png);
        expect(decoded.room, invite.room);
        expect(decoded.destination?.address, invite.destination?.address);
      }
    },
  );

  test('a QR encoding something else is never opened', () async {
    final png = await InvitePainter('https://example.com').png();
    await expectLater(readQrImage(png), throwsFormatException);
  });

  test('Y-plane reads a rotated QR with camera row padding', () async {
    const invite = Invite('Chá');
    final qr = InvitePainter(invite.text).matrix;
    final size = (qr.moduleCount + 8) * 5;
    final stride = size + 17;
    final plane = Uint8List(stride * size)..fillRange(0, stride * size, 255);
    for (var y = 0; y < qr.moduleCount * 5; y++) {
      for (var x = 0; x < qr.moduleCount * 5; x++) {
        if (qr.isDark(x ~/ 5, qr.moduleCount - 1 - y ~/ 5)) {
          plane[(y + 20) * stride + x + 20] = 0;
        }
      }
    }
    expect(await decodeFrame(plane, size, size, stride, 1), invite.text);
    expect(await decodeFrame(Uint8List(50), size, size, stride, 1), isNull);
  });
}
