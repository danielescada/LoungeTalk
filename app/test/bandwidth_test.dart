// A repeatable offline transport budget, using seeded noise, never a mic.
import 'dart:ffi';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/audio/voice.dart';
import 'package:lounge_talk/src/network/secure.dart';

void main() {
  for (final quality in Quality.values) {
    test('wire budget for ${quality.name} with silence suppression', () async {
      final engine = Encoder(quality);
      final frame = calloc<Float>(frameSize);
      final pcm = frame.asTypedList(frameSize);
      final rng = Random(39);
      final link = await SecureLink.derive(Uint8List(32), host: false);
      addTearDown(() {
        link.dispose();
        engine.dispose();
        calloc.free(frame);
      });
      double kbps({required bool silent}) {
        var bytes = 0;
        for (var index = 0; index < 500; index++) {
          for (var i = 0; i < frameSize; i++) {
            pcm[i] = silent ? 0.0 : (rng.nextDouble() - .5) * .25;
          }
          final packet = engine.encode(frame);
          if (packet == null) continue;
          final message = Uint8List(7 + packet.length)..setAll(7, packet);
          final encrypted = link.seal(message);
          bytes += 20 + 8 + 4 + encrypted.length; // IPv4, UDP, magic/type, AEAD
        }
        return bytes * 8 / 10000;
      }

      final active = kbps(silent: false), silence = kbps(silent: true);
      expect(silence, lessThan(active * .2));
      expect(active, lessThan(95));
      if (const bool.fromEnvironment('MEASURE')) {
        debugPrint(
          '${quality.name}: ${active.toStringAsFixed(2)} / ${silence.toStringAsFixed(2)} kb/s',
        );
      }
    });
  }
}
