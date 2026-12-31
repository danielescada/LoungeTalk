import 'dart:io';
import 'dart:typed_data';
import 'dart:ffi';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/network/lounge.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/invite.dart';
import 'package:lounge_talk/src/audio/voice.dart';
import 'package:lounge_talk/src/ui/qr.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'direct text and PNG guests exchange Opus through the dual-stack host',
    () async {
      const room = 'Café / Jogos 🎙️ #1';
      final password = rollCredential();
      final decoders = {'A': VoiceTrack(), 'B': VoiceTrack()};
      final encoder = Encoder(Quality.normal);
      final frame = calloc<Float>(frameSize);
      addTearDown(() {
        for (final decoder in decoders.values) {
          decoder.dispose();
        }
        encoder.dispose();
        calloc.free(frame);
      });
      final received = {'A': <int>[], 'B': <int>[]};
      Future<Lounge> connect(
        String name, {
        Invite? invite,
        String? pass,
      }) async {
        final result = await Lounge.connect(
          host: invite == null,
          room: invite?.room ?? room,
          password: pass ?? password,
          name: name,
          onChanged: () {},
          onEnd: (_) {},
          port: 0,
          destination: invite?.destination,
          onFrame: (id, index, data) {
            received[name]?.add(index);
            decoders[name]?.push(index, data);
          },
        );
        addTearDown(result.close);
        return result;
      }

      final host = await connect('Test');
      final key = await InviteKey.create(password);
      addTearDown(key.dispose);
      final text = key.seal(
        Invite(room, Destination(InternetAddress.loopbackIPv4, host.port)),
      );
      expect(text, isNot(contains(password)));
      final pasted = await (InviteInput.parse(text) as LockedInvite).unlock(
        password,
      );
      await expectLater(
        connect('Wrong', invite: pasted, pass: 'wrong secret'),
        throwsA(Failure.password),
      );
      final a = await connect('A', invite: pasted);
      var ip = InternetAddress.loopbackIPv6;
      try {
        (await RawDatagramSocket.bind(ip, 0)).close();
      } on SocketException {
        ip = InternetAddress.loopbackIPv4;
      }
      final png = await InvitePainter(
        key.seal(Invite(room, Destination(ip, host.port))),
      ).png();
      final scanned = await (await readQrImage(png) as LockedInvite).unlock(
        password,
      );
      expect(scanned.destination!.port, host.port);
      final b = await connect('B', invite: scanned);
      expect(host.members.length, 3);
      expect(host.members, b.members);
      final rng = Random(4);
      final pcm = frame.asTypedList(frameSize);
      for (var index = 0; index < 5; index++) {
        for (var i = 0; i < frameSize; i++) {
          pcm[i] = rng.nextDouble() - .5;
        }
        final bytes = encoder.encode(frame)!;
        a.sendVoice(index, bytes);
        b.sendVoice(index, bytes);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      for (final name in decoders.keys) {
        expect(received[name], [0, 1, 2, 3, 4]);
        final mixed = Float32List(frameSize);
        expect(decoders[name]!.mix(mixed), isTrue);
        expect(mixed.any((v) => v.abs() > .01), isTrue);
      }
    },
  );
}
