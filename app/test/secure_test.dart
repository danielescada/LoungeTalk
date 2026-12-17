import 'dart:typed_data';

import 'package:dsrp/dsrp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/network/secure.dart';

void main() {
  test('SRP authenticates both sides and creates independent keys', () async {
    final room = await RoomSecret.create('Café', 'private pass');
    final offer = await room.challenge();
    final user = await GuestProof.answer('Café', 'private pass', offer.bytes);
    final (accepted, host) = await offer.verify(user.bytes);
    final guest = await user.verify(accepted);
    final a = guest.seal([1, 2, 3]), b = guest.seal([4]);
    expect(guest.open(a), isNull);
    expect(host.open(b)!.$2, [4]);
    expect(host.open(a)!.$2, [1, 2, 3]);
    expect(host.open(a), isNull);
    final c = host.seal([10]);
    for (var i = 0; i < c.length; i++) {
      final bad = Uint8List.fromList(c);
      bad[i] ^= 1;
      expect(guest.open(bad), isNull);
    }
    expect(guest.open(c)!.$2, [10]);
    final late = guest.seal([24]);
    for (var i = 0; i < 70; i++) {
      expect(host.open(guest.seal([42])), isNotNull);
    }
    expect(host.open(late), isNull);
    host.dispose();
    guest.dispose();
    final next = await room.challenge();
    final wrong = await GuestProof.answer('Café', 'incorrect pass', next.bytes);
    await expectLater(
      next.verify(wrong.bytes),
      throwsA(isA<AuthenticationFailure>()),
    );
    room.dispose();
  }, timeout: const Timeout(Duration(minutes: 1)));
  test('malformed public values are refused before the KDF', () async {
    for (final size in [0, 32, 416, 417]) {
      await expectLater(
        GuestProof.answer('x', 'y', Uint8List(size)),
        throwsFormatException,
      );
    }
  });
}
