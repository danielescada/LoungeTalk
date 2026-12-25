// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/audio/voice.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/lounge.dart';
import 'package:lounge_talk/src/network/quality.dart';

import 'lounge_test.dart' show waitFor;

void main() {
  test(
    'Auto tolerates reorder, steps down on loss, then recovers gradually',
    () {
      final quality = LinkQuality();
      final enc = Encoder(Quality.adaptive);
      addTearDown(enc.dispose);
      for (var i = 100; i > 0; i--) {
        quality.received(i);
      }
      expect(quality.sample(100), isFalse);
      for (var i = 101; i <= 200; i++) {
        if (i % 10 != 2) quality.received(i);
      }
      expect(quality.sample(100), isTrue);
      enc.tune(Quality.adaptive, constrained: quality.limited);
      expect(enc.bitrate, 16000);
      enc.tune(Quality.high, constrained: quality.limited);
      expect(enc.bitrate, 40000);
      for (var i = 0; i < 4; i++) {
        expect(quality.sample(0), isFalse);
      }
      expect(quality.sample(0), isTrue);
      enc.tune(Quality.adaptive, constrained: quality.limited);
      expect(enc.bitrate, 24000);
      expect(quality.sample(4100), isTrue);
      expect(quality.limited, isTrue);
    },
  );

  test(
    'no encoder while alone, release idle decoders, stop timer on deafen',
    () async {
      final voice = VoiceEngine((_, _) {}, (_) {}, simulated: true);
      addTearDown(voice.dispose);
      const options = AudioOptions();
      voice.configure(options, muted: false);
      expect(voice.encoding, isFalse);
      voice.setVisible(false);
      await waitFor(() => !voice.polling);
      voice.roster(0, {0, 1});
      expect(voice.polling, isTrue);
      voice.setVisible(true);
      expect(voice.encoding, isTrue);
      voice.receive(1, 0, Uint8List(10));
      expect(voice.decoderCount, 1);
      voice.setVolume(1, 0);
      expect(voice.decoderCount, 0);
      voice.roster(0, {0, 1}, hasListeners: false);
      expect(voice.encoding, isFalse);
      voice.configure(options, muted: false, deaf: true);
      await waitFor(() => !voice.polling);
      expect(voice.recording || voice.listening, isFalse);
    },
  );

  test('skip digital silence and decode the first returning frames', () {
    final frame = calloc<Float>(frameSize);
    final samples = frame.asTypedList(frameSize);
    final enc = Encoder(Quality.normal);
    final track = VoiceTrack();
    addTearDown(() {
      enc.dispose();
      track.dispose();
      calloc.free(frame);
    });
    for (var i = 0; i < 400; i++) {
      final packet = enc.encode(frame);
      if (i >= 8) expect(packet, isNull);
    }
    for (var i = 0; i < frameSize; i++) {
      samples[i] = .03 * sin(i * .067);
    }
    final out = Float32List(frameSize);
    // Check the onset independently. A repeated steady tone can later
    // trigger Opus DTX and isn't a reliable clock for a network test.
    for (var i = 400; i <= 402; i++) {
      final packet = enc.encode(frame);
      expect(packet, isNotNull, reason: 'onset frame $i');
      track.push(i, Uint8List.fromList(packet!));
      track.mix(out);
    }
    expect(out.any((s) => s.abs() > .001), isTrue);
    final packet = Uint8List.fromList(enc.encode(frame)!);
    // A deterministic, gap-free delivery sequence shortens the pre-roll.
    for (var i = 403; i < 560; i++) {
      track.push(i, packet);
      track.mix(out);
    }
    expect(track.preRoll, 1);
    track.push(556, Uint8List(1));
    expect(track.preRoll, 2);
    for (var i = 0; i < 30; i++) {
      track.push(600 + i, Uint8List(2));
    }
    expect(track.buffered, 6);
    track.reset();
    expect(track.playing, isFalse);
  });

  test(
    'host skips muted streams on the wire only for the requesting guest',
    () async {
      final ip = InternetAddress.loopbackIPv4;
      final proxy = await RawDatagramSocket.bind(ip, 0);
      proxy.writeEventsEnabled = false;
      addTearDown(proxy.close);
      final heard = <String>[];
      Future<Lounge> join(String name, [int? port]) async {
        final result = await Lounge.connect(
          host: port == null,
          room: 'Table',
          password: 'test only',
          name: name,
          port: 0,
          bindAddress: ip,
          destination: port == null ? null : Destination(ip, port),
          onChanged: () {},
          onEnd: (_) {},
          onFrame: (_, _, _) {
            heard.add(name);
          },
        );
        addTearDown(result.close);
        return result;
      }

      final host = await join('A');
      final source = await join('B', host.port);
      int? port;
      int forwarded = 0;
      final packet = Uint8List(240);
      proxy.listen((event) {
        final d = proxy.receive();
        if (d == null) return;
        if (d.port != host.port) port = d.port;
        if (d.port == host.port && d.data.length == packet.length + 35) {
          forwarded++;
        }
        proxy.send(d.data, ip, d.port == host.port ? port! : host.port);
      });
      final listener = await join('C', proxy.port);
      final other = await join('D', host.port);
      await waitFor(() => source.members.length == 4);
      listener.silence(source.myId, true);
      // A roster update confirms delivery of the preceding local commands.
      listener.setMuted(true);
      await waitFor(
        () => host.members.any((m) => m.id == listener.myId && m.muted),
      );
      source.sendVoice(1, packet);
      await waitFor(() => heard.length == 2);
      expect(heard, unorderedEquals(['A', 'D']));
      expect(forwarded, 0);
      heard.clear();
      listener.silence(source.myId, false);
      listener.setMuted(false);
      await waitFor(
        () => host.members.any((m) => m.id == listener.myId && !m.muted),
      );
      source.sendVoice(2, packet);
      await waitFor(() => heard.length == 3);
      expect(forwarded, 1);
      for (final guest in [source, listener, other]) {
        guest.pausePlayback(true);
      }
      await waitFor(() => !host.hasListeners);
      listener.pausePlayback(false);
      await waitFor(() => host.hasListeners);
    },
  );
}
