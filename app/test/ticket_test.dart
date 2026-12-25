import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/invite.dart';
import 'package:lounge_talk/src/network/lounge.dart';
import 'package:lounge_talk/src/ui/qr.dart';

final _ip = InternetAddress.loopbackIPv4;
const _password = 'shared password';
const _room = 'Varanda / Café #1';
Future<Lounge> connect({int? port, Ticket? ticket, String? password}) async {
  final result = await Lounge.connect(
    host: port == null,
    room: _room,
    name: port == null ? 'A' : 'B',
    ticket: ticket,
    password: password ?? (ticket == null ? _password : ''),
    destination: port == null ? null : Destination(_ip, port),
    port: 0,
    bindAddress: _ip,
    onChanged: () {},
    onEnd: (_) {},
    onFrame: (_, _, _) {},
  );
  addTearDown(result.close);
  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('deadline is checked on use even between sweeps', () async {
    final host = await connect();
    final ticket = await host.issueTicket(
      lifetime: const Duration(milliseconds: 30),
    );
    expect(ticket, isNotNull);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await expectLater(
      connect(port: host.port, ticket: ticket),
      throwsA(Failure.ticket),
    );
    expect(host.pendingTickets, isEmpty);
    expect(host.members, hasLength(1));
  });
  test(
    'one-time text and PNG encode the same credential and endpoint',
    () async {
      final ticket = Ticket.generate();
      for (final target in [null, Destination.parse('[2001:db8::1]:42850')]) {
        final invite = Invite(_room, target, ticket);
        final png = await InvitePainter(invite.text).png();
        final scanned = await readQrImage(png);
        expect(scanned.text, invite.text);
        expect(scanned.ticket!.secret, ticket.secret);
        expect(scanned.destination?.address, target?.address);
        expect(invite.text, isNot(contains(_password)));
        for (final suffix in ['#', '#once=x', '?token=1', '/', 'a']) {
          expect(
            () => Invite.parse('${invite.text}$suffix'),
            throwsFormatException,
          );
        }
      }
    },
  );
  test(
    'a single admission wins a simultaneous redemption, even after leaving',
    () async {
      final host = await connect();
      final ticket = (await host.issueTicket())!;
      Future<Object> tryOnce() async {
        try {
          return await connect(port: host.port, ticket: ticket);
        } on Failure catch (e) {
          return e;
        }
      }

      final results = await Future.wait([tryOnce(), tryOnce()]);
      expect(results.whereType<Lounge>(), hasLength(1));
      expect(results.whereType<Failure>().single, Failure.ticket);
      expect(host.members, hasLength(2));
      results.whereType<Lounge>().single.close();
      expect(await tryOnce(), Failure.ticket);
    },
  );
  test(
    'wrong ticket secret does not spend the original or grant password access',
    () async {
      final host = await connect();
      final ticket = (await host.issueTicket())!;
      final fake = Ticket.parse('once=${ticket.id}.${rollCredential()}');
      await expectLater(
        connect(port: host.port, ticket: fake),
        throwsA(Failure.ticket),
      );
      await expectLater(
        connect(port: host.port, password: ticket.secret),
        throwsA(Failure.password),
      );
      final guest = await connect(port: host.port, ticket: ticket);
      expect(guest.members, hasLength(2));
    },
  );
  test('lock revokes pending invitations, preserves members and rejects fresh logins', () async {
    final host = await connect();
    final guest = await connect(port: host.port);
    final ticket = await host.issueTicket();
    final pending = host.issueTicket();
    host.setLocked(true);
    expect(await pending, isNull);
    expect(await host.issueTicket(), isNull);
    expect(host.members, guest.members);
    await expectLater(connect(port: host.port), throwsA(Failure.locked));
    await expectLater(
      connect(port: host.port, ticket: ticket),
      throwsA(Failure.locked),
    );
    host.setLocked(false);
    await expectLater(
      connect(port: host.port, ticket: ticket),
      throwsA(Failure.ticket),
    );
    final another = await connect(port: host.port);
    expect(another.members, hasLength(3));
  });
}
