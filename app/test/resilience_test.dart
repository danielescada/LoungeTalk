import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/invite.dart';
import 'package:lounge_talk/src/network/lounge.dart';
import 'package:lounge_talk/src/ui/qr.dart';

final ip = InternetAddress.loopbackIPv4;

Future<Lounge> start(
  String name, {
  String room = 'Private Table',
  Destination? dest,
  int? discover,
  void Function()? voice,
  bool dual = false,
  void Function(Lounge)? opening,
}) async {
  final lounge = await Lounge.connect(
    host: dest == null && discover == null,
    room: room,
    password: 'really private phrase',
    name: name,
    onChanged: () {},
    onFrame: (_, _, _) {
      voice?.call();
    },
    onEnd: (_) {},
    port: discover ?? 0,
    bindAddress: dual ? null : ip,
    discoveryAddress: InternetAddress('127.255.255.255'),
    destination: dest,
    onOpening: opening,
  );
  addTearDown(lounge.close);
  return lounge;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('both LAN invite formats find the host by loopback broadcast', () async {
    final host = await start('Host', dual: true);
    const password = 'really private phrase';
    final key = await InviteKey.create(password);
    addTearDown(key.dispose);
    final text = key.seal(const Invite('Private Table'));
    final png = await InvitePainter(text).png();
    for (final input in [InviteInput.parse(text), await readQrImage(png)]) {
      final invite = await (input as LockedInvite).unlock(password);
      expect(invite.destination, isNull);
      final guest = await start(
        'Guest ${host.members.length}',
        room: invite.room,
        dest: invite.destination,
        discover: host.port,
      );
      expect(guest.members, host.members);
    }
    expect(host.members, hasLength(3));
  }, skip: !Platform.isLinux);

  test(
    'unanswered direct invite never falls back to a matching LAN room',
    () async {
      final host = await start('Host', dual: true);
      final silent = await RawDatagramSocket.bind(ip, 0);
      addTearDown(silent.close);
      var attempts = 0;
      silent.writeEventsEnabled = false;
      silent.listen((event) {
        if (event == RawSocketEvent.read && silent.receive() != null) {
          attempts++;
        }
      });
      final key = await InviteKey.create('really private phrase');
      addTearDown(key.dispose);
      final text = key.seal(
        Invite('Private Table', Destination(ip, silent.port)),
      );
      final invite = await (InviteInput.parse(text) as LockedInvite).unlock(
        'really private phrase',
      );
      await expectLater(
        start(
          'Guest',
          room: invite.room,
          dest: invite.destination,
          discover: host.port,
        ),
        throwsA(Failure.timeout),
      );
      expect(attempts, greaterThan(1));
      expect(host.members, hasLength(1));
    },
  );

  test(
    'lost handshake replies recover, cleartext is absent, replay is ignored',
    () async {
      var count = 0;
      final host = await start(
        'Host Name',
        voice: () {
          count++;
        },
      );
      final relay = await RawDatagramSocket.bind(ip, 0);
      addTearDown(relay.close);
      relay.writeEventsEnabled = false;
      int? guestPort;
      final seen = <int>{};
      final records = <Uint8List>[];
      relay.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = relay.receive();
        if (datagram == null) return;
        final data = datagram.data;
        records.add(data);
        final fromHost = datagram.port == host.port;
        if (!fromHost) guestPort = datagram.port;
        if (fromHost && seen.add(data[3])) {
          return; // first challenge, acceptance and roster
        }
        final to = fromHost ? guestPort! : host.port;
        relay.send(data, ip, to);
        if (data[3] == 6) {
          relay.send(data, ip, to);
          final corrupt = Uint8List.fromList(data);
          corrupt.last ^= 0x04;
          relay.send(corrupt, ip, to);
        }
      });
      final guest = await start(
        'Secret Guest',
        dest: Destination(ip, relay.port),
      );
      expect(guest.members.length, 2);
      guest.sendVoice(1, utf8.encode('fake voice data'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(count, 1);
      final wire = latin1.decode(records.expand((r) => r).toList());
      for (final label in [
        'Private Table',
        'really private phrase',
        'Host Name',
        'Secret Guest',
        'fake voice data',
      ]) {
        expect(wire, isNot(contains(label)));
      }
    },
  );

  test(
    'cancelling a connection closes its socket without joining later',
    () async {
      final host = await start('Host');
      await expectLater(
        start(
          'cancelled',
          dest: Destination(ip, host.port),
          opening: (room) => room.close(),
        ),
        throwsA(Failure.closed),
      );
      expect(host.members.length, 1);
    },
  );

  test(
    'only eight participants are admitted, a free slot is reusable',
    () async {
      final host = await start('Host');
      final dest = Destination(ip, host.port);
      final guests = <Lounge>[];
      for (var i = 1; i < capacity; i++) {
        guests.add(await start('Member $i', dest: dest));
      }
      expect(host.members.length, capacity);
      await expectLater(start('Too many', dest: dest), throwsA(Failure.full));
      final old = guests.last.myId;
      guests.last.close();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final fresh = await start('New', dest: dest);
      expect(fresh.myId, isNot(old));
      expect(fresh.members.length, capacity);
    },
  );
}
