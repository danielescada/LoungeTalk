import 'dart:ffi';

import 'package:lounge_talk/src/audio/check.dart';
import 'package:lounge_talk/src/audio/voice.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/audio/native.dart' as n;

void main() {
  test("isolated preview plays only after capture", () async {
    final meter = await checkMic(
      const AudioOptions(),
      simulated: true,
    ).toList();
    expect(meter.first.phase, CheckPhase.record);
    expect(meter.last.phase, CheckPhase.play);
    expect(meter.every((e) => e.level >= 0 && e.level <= 1), isTrue);
  });
  test(
    'virtual capture and playback move real PCM through the backend',
    () async {
      final d = n.devices(1);
      expect(d, isNot(nullptr));
      final input = n.open(d, 1, -1);
      final output = n.open(d, 0, -1);
      expect(input, isNot(nullptr));
      expect(output, isNot(nullptr));
      final frame = calloc<Float>(480);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(n.read(input, frame), 1);
      n.discardInput(input);
      expect(n.queued(input), lessThan(480));
      n.write(output, frame);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(n.queued(output), 0);
      n.close(input);
      n.close(output);
      n.freeDevices(d);
      calloc.free(frame);
    },
  );
}
