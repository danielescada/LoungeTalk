import 'dart:io';
import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/session.dart';
import 'package:lounge_talk/src/audio/voice.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/invite.dart';
import 'package:lounge_talk/src/network/lounge.dart';
import 'package:lounge_talk/src/ui/qr.dart';

Future<void> until(bool Function() ready) async {
  for (var i = 0; i < 500 && !ready(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(ready(), isTrue);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('live QR and copied ticket share one admission and the room key ends on exit', () async {
    final host = Session(virtual: true), guest = Session(virtual: true);
    addTearDown(host.dispose);
    addTearDown(guest.dispose);
    const password = 'Una sala tranquila';
    final dest = Destination(InternetAddress.loopbackIPv4);
    expect(host.invitation(dest, null), isNull);
    await host.start(
      room: 'Café',
      name: 'Host',
      password: password,
      create: true,
      startMuted: true,
    );
    await until(() => host.active);

    Future<void> join(Invite invite) async {
      await guest.start(
        room: invite.room,
        name: 'Guest',
        password: invite.ticket == null ? password : '',
        create: false,
        startMuted: true,
        ticket: invite.ticket,
        destination: invite.destination,
      );
      await until(() => !guest.connecting);
    }

    final ticket = (await host.issueTicket())!;
    final text = host.invitation(dest, ticket)!;
    final png = await InvitePainter(text).png();
    final scanned = await readQrImage(png) as Invite;
    expect(host.tickets, contains(ticket.id));
    await join(scanned);
    expect(guest.active, isTrue);
    await until(() => host.tickets.isEmpty);
    expect(host.invitation(dest, ticket), isNull);
    await guest.leave();
    await until(() => host.members.length == 1);
    await join(InviteInput.parse(text) as Invite);
    expect(guest.error, Failure.ticket);
    expect(host.members, hasLength(1));

    final regular =
        InviteInput.parse(host.invitation(dest, null)!) as LockedInvite;
    await join(await regular.unlock(password));
    expect(guest.active, isTrue);
    await host.leave();
    expect(host.invitation(dest, null), isNull);
    await until(() => !guest.active);
  });
  test(
    'two app workers connect, control devices, release and reopen the port',
    () async {
      final a = Session(virtual: true), b = Session(virtual: true);
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      Future<void> start() => a.start(
        room: 'Lago',
        name: 'A',
        password: 'Muito secreta',
        create: true,
        startMuted: false,
      );
      await start();
      await until(() => !a.connecting);
      expect(a.error, isNull);
      expect(a.muted, isFalse);
      a.lock(true);
      await until(() => a.locked);
      a.lock(false);
      await until(() => !a.locked);
      final ticket = await a.issueTicket();
      expect(ticket, isNotNull);
      expect(a.tickets, contains(ticket!.id));
      await b.start(
        room: 'Lago',
        name: 'B',
        password: '',
        ticket: ticket,
        create: false,
        startMuted: true,
        destination: Destination(InternetAddress.loopbackIPv4),
      );
      await until(() => !b.connecting);
      expect(b.error, isNull);
      await until(() => a.members.length == 2);
      expect(a.tickets, isEmpty);
      expect(b.members.first.muted, isFalse);
      b.hold('key', true);
      await until(() => !b.muted && !a.members.last.muted);
      b.hold(2, false);
      expect(b.holding, isTrue);
      b.toggleDeaf();
      await until(() => b.muted && a.members.last.muted);
      expect(b.warning, isNull);
      b.hold('key', true);
      await b.toggleMic();
      expect(b.holding, isFalse);
      expect(b.muted, isTrue);
      b.toggleDeaf();
      b.hold(4, true);
      b.hold(4, false);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(b.muted, isTrue);
      await b.toggleMic();
      await until(() => !a.members.last.muted);
      a.volume(b.me, .45);
      a.silence(b.me);
      expect(a.levels[b.me], 0);
      a.silence(b.me);
      expect(a.levels[b.me], .45);
      await a.leave();
      await until(() => b.error == Failure.closed);
      expect(a.levels, isEmpty);
      expect(b.active, isFalse);
      await start();
      await until(() => a.active);
      await a.leave();
    },
  );
  for (final quality in Quality.values) {
    test(
      'Opus ${quality.name}: PCM, reordered frames, loss concealment and DTX',
      () {
        final enc = Encoder(quality);
        final track = VoiceTrack();
        final pcm = calloc<Float>(frameSize);
        final rng = Random(13);
        final packets = <Uint8List>[];
        for (var i = 0; i < 50; i++) {
          for (var j = 0; j < frameSize; j++) {
            pcm[j] = (rng.nextDouble() - .5) * .25;
          }
          packets.add(Uint8List.fromList(enc.encode(pcm)!));
        }
        track.push(1, packets[1]);
        track.push(0, packets[0]);
        track.push(2, packets[2]);
        final out = Float32List(frameSize);
        for (var i = 0; i < 5; i++) {
          track.mix(out);
        }
        expect(out.any((e) => e.abs() > .001), isTrue);
        expect(out.every((e) => e.isFinite), isTrue);
        for (var i = 3; i < 50; i++) {
          track.push(i, packets[i]);
        }
        expect(track.buffered, lessThanOrEqualTo(6));
        pcm.asTypedList(frameSize).fillRange(0, frameSize, 0);
        var quiet = 0;
        for (var i = 0; i < 100; i++) {
          if (enc.encode(pcm) == null) quiet++;
        }
        expect(quiet, greaterThan(50));
        enc.dispose();
        track.dispose();
        calloc.free(pcm);
      },
    );
  }
}
