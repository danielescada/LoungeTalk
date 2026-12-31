import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/invite.dart';
import 'package:lounge_talk/src/network/lounge.dart';

Future<void> waitFor(bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue);
}

void main() {
  test('IP-only invitations round trip UTF-8 and never resolve names', () {
    for (final address in ['192.168.1.101:4567', '[2001:db8::123]:42850']) {
      final legacy =
          'lounge://$address/${Uri.encodeComponent('Café com pão / 🔈')}';
      final invite = InviteInput.parse(legacy) as Invite;
      expect(invite.room, 'Café com pão / 🔈');
      expect(invite.destination!.address, address);
    }
    for (final bad in [
      'example.com',
      '127.0.0.1:65536',
      '0.0.0.0',
      '::',
      '255.255.255.255',
    ]) {
      expect(() => Destination.parse(bad), throwsA(anything));
    }
  });
  test(
    'real UDP: 3 members, wrong password, voice, mute, leave, shutdown',
    () async {
      final frames = <(String, int, int, List<int>)>[];
      final ended = <String, Failure>{};
      final ip = InternetAddress.loopbackIPv4;
      Future<Lounge> connect(
        String name, {
        int? port,
        String pass = 'a singing lake',
      }) async {
        final result = await Lounge.connect(
          host: port == null,
          room: 'After dark',
          password: pass,
          name: name,
          onChanged: () {},
          onFrame: (who, id, b) => frames.add((name, who, id, b)),
          onEnd: (reason) => ended[name] = reason,
          port: 0,
          bindAddress: ip,
          destination: port == null ? null : Destination(ip, port),
        );
        addTearDown(result.close);
        return result;
      }

      final a = await connect('A');
      await expectLater(
        connect('D', port: a.port, pass: 'wrong password'),
        throwsA(Failure.password),
      );
      expect(a.members.length, 1);
      final b = await connect('B', port: a.port);
      final c = await connect('C', port: a.port);
      await waitFor(() => b.members.length == 3);
      expect(a.members, c.members);
      final bytes = Uint8List.fromList([10, 20, 30]);
      b.sendVoice(9, bytes);
      await waitFor(() => frames.length == 2);
      expect(frames.map((f) => f.$1), unorderedEquals(['A', 'C']));
      for (final f in frames) {
        expect(f.$2, b.myId);
        expect(f.$3, 9);
        expect(f.$4, bytes);
      }
      b.setMuted(true);
      await waitFor(() => c.members[1].muted);
      b.sendVoice(10, bytes);
      b.close();
      await waitFor(() => c.members.length == 2);
      expect(frames.length, 2);
      a.close();
      await waitFor(() => ended['C'] == Failure.closed);
      expect(a.members, isEmpty);
      expect(c.members, isEmpty);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
