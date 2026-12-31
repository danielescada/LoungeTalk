import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/invite.dart';
import 'package:lounge_talk/src/ui/qr.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const password = '💬 senha da sala 1234';
  late final InviteKey key;
  setUpAll(() async => key = await InviteKey.create(password));
  tearDownAll(() => key.dispose());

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

  test('regular invites are opaque, randomized and unlock locally', () async {
    final name = rollCredential();
    final invite = Invite(name, Destination.parse('[2001:db8::43]:42111'));
    final text = key.seal(invite);
    expect(text, startsWith('lounge://p1/'));
    expect(text, isNot(key.seal(invite)));
    for (final private in [password, name, '2001:db8', ':42111']) {
      expect(text, isNot(contains(private)));
    }
    final input = InviteInput.parse('  $text  ') as LockedInvite;
    await expectLater(
      input.unlock('incorrect password'),
      throwsFormatException,
    );
    final opened = await input.unlock(password);
    expect(opened.encrypted, isTrue);
    expect(opened.ticket, isNull);
    expect(opened.room, name);
    expect(opened.destination!.address, '[2001:db8::43]:42111');
    final local = InviteInput.parse(key.seal(Invite(name))) as LockedInvite;
    expect((await local.unlock(password)).destination, isNull);
  });

  test('p1 reads an independent libargon2 and libsodium fixture', () async {
    // Argon2id v1.3, 19 MiB, t=2, p=1. Salt bytes 0..15, nonce 16..39.
    // Both Argon2id and XChaCha20-Poly1305 use the URI prefix as AD.
    const text =
        'lounge://p1/AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIj'
        'JCUmJ6sL4VTWQq1OfX-hSNiUsrXvNZ93-yRmuX382gUEpj0FHBbrUMwAUyq25h8iuWzAWzY';
    final invite = await (InviteInput.parse(text) as LockedInvite).unlock(
      'LoungeTalk fixture',
    );
    expect(invite.room, 'Guest room');
    expect(invite.destination!.address, '[2001:db8::cafe]:42850');
  });

  test(
    'damaged, truncated, ambiguous or unknown envelopes fail closed',
    () async {
      final text = key.seal(const Invite('Secret room'));
      String change(String s, int i) =>
          s.replaceRange(i, i + 1, s[i] == 'A' ? 'B' : 'A');
      for (final i in [12, 36, 70, text.length - 3]) {
        final locked = InviteInput.parse(change(text, i)) as LockedInvite;
        await expectLater(locked.unlock(password), throwsFormatException);
      }
      final once = key.seal(Invite('Secret room', null, Ticket.generate()));
      for (final invalid in [
        'lounge://p1/',
        'lounge://p1/A',
        'lounge://p1/AAAA',
        'lounge://p1/${'A' * 450}',
        '$text#abc',
        '$text=',
        '$text?',
        text.replaceFirst('p1/', 'p2/'),
        text.replaceFirst('p1/', 't1/'),
        once.split('#').first,
        '$once#',
        change(once, 15),
        change(once, once.length - 3),
        once.replaceFirst('t1/', 'p1/'),
        once.substring(0, once.length - 1),
      ]) {
        expect(() => InviteInput.parse(invalid), throwsFormatException);
      }
    },
  );

  test(
    'two sessions with the same password use independent invitation salts',
    () async {
      final other = await InviteKey.create(password);
      const invite = Invite('West');
      final first = key.seal(invite);
      final second = other.seal(invite);
      // The first 20 base64url characters encode 15 bytes of the salt.
      expect(
        first.split('/').last.substring(0, 20),
        isNot(second.split('/').last.substring(0, 20)),
      );
      other.dispose();
      expect(() => other.seal(invite), throwsStateError);
    },
  );

  test('legacy links are still accepted as explicit destinations', () {
    final input = InviteInput.parse('lounge://local/Varanda') as Invite;
    expect(input.encrypted, isFalse);
    expect(input.destination, isNull);
    final ticket = Ticket.generate();
    final old = InviteInput.parse(
      'lounge://127.0.0.1/Casa#${ticket.fragment}',
    ) as Invite;
    expect(old.ticket!.secret, ticket.secret);
    expect(old.destination!.address, '127.0.0.1:42850');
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
        expect(
          () => InviteInput.parse(url),
          throwsFormatException,
          reason: url,
        );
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
      final invite = InviteInput.parse(
        '  lounge://$input/Caf%C3%A9%20%2F%20%25  ',
      ) as Invite;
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
        final text = key.seal(invite);
        expect(text.length, lessThanOrEqualTo(maxInviteLength));
        final png = await InvitePainter(text).png();
        final decoded = await (await readQrImage(png) as LockedInvite).unlock(
          password,
        );
        expect(decoded.room, invite.room);
        expect(decoded.destination?.address, invite.destination?.address);
      }
    },
  );

  test('a QR encoding something else is never opened', () async {
    final png = await InvitePainter('https://example.com').png();
    await expectLater(readQrImage(png), throwsFormatException);
  });

  test('dense QR patterns decode at display size and when rotated', () async {
    // Deterministic synthetic data for the image decoder only. This sequence
    // includes patterns that the default perspective detector misses.
    final random = Random(5832);
    const lengths = [72, 90, 112, 172, 198, 231, 265];
    for (var i = 0; i < 60; i++) {
      final bytes = List.generate(
        lengths[i % lengths.length],
        (_) => random.nextInt(256),
      );
      final text = 'lounge://p1/${base64Url.encode(bytes).replaceAll('=', '')}';
      final qr = InvitePainter(text).matrix;
      final n = qr.moduleCount;
      for (final rotated in [false, true]) {
        final side = rotated ? (n + 8) * 5 : 225;
        final step = side ~/ (n + 8);
        final offset = (side - n * step) ~/ 2;
        final plane = Uint8List(side * side)..fillRange(0, side * side, 255);
        for (var y = 0; y < n; y++) {
          for (var x = 0; x < n; x++) {
            if (rotated ? qr.isDark(n - x - 1, y) : qr.isDark(y, x)) {
              for (var row = 0; row < step; row++) {
                final at = (offset + y * step + row) * side + offset + x * step;
                plane.fillRange(at, at + step, 0);
              }
            }
          }
        }
        expect(
          await decodeFrame(plane, side, side, side, 1),
          text,
          reason: 'pattern $i, rotated=$rotated',
        );
      }
    }
  });

  test('Y-plane reads a rotated QR with camera row padding', () async {
    final text = key.seal(const Invite('Chá'));
    final qr = InvitePainter(text).matrix;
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
    expect(await decodeFrame(plane, size, size, stride, 1), text);
    expect(await decodeFrame(Uint8List(50), size, size, stride, 1), isNull);
  });
}
