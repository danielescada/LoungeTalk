import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/lounge.dart';

final ip = InternetAddress.loopbackIPv4;

Future<void> waitFor(bool Function() ready, {int seconds = 10}) async {
  final clock = Stopwatch()..start();
  while (!ready() && clock.elapsed.inSeconds < seconds) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  expect(ready(), isTrue);
}

Future<Lounge> open({
  int? port,
  void Function(Failure)? ended,
  FrameHandler? frame,
}) async {
  final room = await Lounge.connect(
    host: port == null,
    room: 'Meet',
    password: 'example secret',
    name: port == null ? 'A' : 'B',
    port: 0,
    bindAddress: ip,
    destination: port == null ? null : Destination(ip, port),
    onChanged: () {},
    onEnd: ended ?? (_) {},
    onFrame: frame ?? (_, _, _) {},
  );
  addTearDown(room.close);
  return room;
}

Future<RawDatagramSocket> socket() async {
  final socket = await RawDatagramSocket.bind(ip, 0);
  socket.writeEventsEnabled = false;
  addTearDown(socket.close);
  return socket;
}

void main() {
  test(
    'same call survives outage and NAT rebinding without a new login',
    () async {
      int received = 0, logins = 0;
      final host = await open(
        frame: (_, _, _) {
          received++;
        },
      );
      final proxy = await socket(), replacement = await socket();
      int? guestPort;
      var blocked = false, moved = false;
      final path = <Uint8List>[];
      proxy.listen((event) {
        final d = proxy.receive();
        if (d == null || blocked) return;
        if (d.port == host.port) {
          if (!moved) proxy.send(d.data, ip, guestPort!);
        } else {
          guestPort = d.port;
          if (d.data[3] == 1) logins++;
          if (d.data[3] == 7) path.add(d.data);
          (moved ? replacement : proxy).send(d.data, ip, host.port);
        }
      });
      replacement.listen((event) {
        final d = replacement.receive();
        if (d != null && !blocked) proxy.send(d.data, ip, guestPort!);
      });
      final guest = await open(port: proxy.port);
      final id = guest.myId, initial = logins;
      host.setLocked(true);
      blocked = true;
      await waitFor(() => guest.reconnecting && host.unstable.contains(id));
      guest.sendVoice(1, Uint8List(8));
      moved = true;
      blocked = false;
      await waitFor(() => !guest.reconnecting && host.unstable.isEmpty);
      expect(guest.myId, id);
      expect(host.members, hasLength(2));
      expect(path.length, greaterThanOrEqualTo(2));
      expect(logins, initial);
      expect(received, 0);
      // Delayed duplicates must not move the peer back.
      for (final packet in path) {
        proxy.send(packet, ip, host.port);
      }
      guest.sendVoice(2, Uint8List(8));
      await waitFor(() => received == 1);
      guest.close();
      await waitFor(() => host.members.length == 1);
    },
  );
  test('a vanished host expires the session, no fresh discovery', () async {
    final host = await open();
    final proxy = await socket();
    int? port;
    Failure? failure;
    bool drop = false;
    proxy.listen((event) {
      final d = proxy.receive();
      if (d == null || drop) return;
      if (d.port != host.port) port = d.port;
      proxy.send(d.data, ip, d.port == host.port ? port! : host.port);
    });
    final guest = await open(
      port: proxy.port,
      ended: (f) {
        failure = f;
      },
    );
    drop = true;
    host.close();
    await waitFor(() => guest.reconnecting);
    await waitFor(() => failure != null, seconds: 32);
    expect(failure, Failure.timeout);
    expect(guest.members, isEmpty);
  }, timeout: const Timeout(Duration(seconds: 48)));
}
