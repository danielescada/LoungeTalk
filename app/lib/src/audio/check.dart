// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math';

import 'package:ffi/ffi.dart';

import 'native.dart' as n;
import 'voice.dart';

enum CheckPhase { record, play, failed }

typedef Meter = ({CheckPhase phase, double level});

/// An isolated, two-second preview before joining. No network or file access.
/// Only peak levels and status leave the worker. Close input before playback.
Stream<Meter> checkMic(AudioOptions options, {bool simulated = false}) {
  final events = ReceivePort();
  SendPort? stop;
  bool cancelled = false;
  late StreamController<Meter> controller;
  controller = StreamController<Meter>(
    onListen: () async {
      events.listen((event) {
        if (event == null) {
          events.close();
          controller.close();
        } else if (event is SendPort) {
          stop = event;
          if (cancelled) event.send(true);
        } else if (!cancelled && event is Meter) {
          controller.add(event);
        }
      });
      try {
        await Isolate.spawn(_preview, (
          events.sendPort,
          options,
          simulated,
        ), onExit: events.sendPort);
      } catch (_) {
        events.close();
        controller.add((phase: CheckPhase.failed, level: 0.0));
        controller.close();
      }
    },
    onCancel: () {
      cancelled = true;
      stop?.send(true);
    },
  );
  return controller.stream;
}

Future<void> _preview((SendPort, AudioOptions, bool) args) async {
  final (ui, options, simulated) = args;
  final commands = ReceivePort();
  var stopped = false;
  commands.listen((_) {
    stopped = true;
  });
  ui.send(commands.sendPort);
  const frames = 100;
  final buffer = calloc<Float>(frameSize * frames);
  final devices = n.devices(simulated ? 1 : 0);
  n.Handle stream = nullptr;
  final clock = Stopwatch()..start();
  try {
    if (devices == nullptr) throw StateError('devices');
    for (final input in [1, 0]) {
      final name = input == 1 ? options.input : options.output;
      var index = -1;
      if (name.isNotEmpty) {
        for (var i = 0; ; i++) {
          final ptr = n.name(devices, input, i);
          if (ptr == nullptr) throw StateError('device');
          if (ptr.toDartString() == name) {
            index = i;
            break;
          }
        }
      }
      stream = n.open(devices, input, index);
      if (stream == nullptr) throw StateError('stream');
      var i = 0;
      while (i < frames && !stopped) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        if (clock.elapsedMilliseconds > 8500) throw TimeoutException('audio');
        final frame = buffer + i * frameSize;
        if (input == 1
            ? n.read(stream, frame) == 0
            : n.queued(stream) >= frameSize) {
          continue;
        }
        final samples = frame.asTypedList(frameSize);
        var peak = 0.0;
        for (var j = 0; j < frameSize; j++) {
          final sample =
              (samples[j] * (input == 1 ? options.gain : options.volume)).clamp(
                -1.0,
                1.0,
              );
          samples[j] = sample;
          peak = max(peak, sample.abs());
        }
        if (i % 4 == 0) {
          ui.send((
            phase: input == 1 ? CheckPhase.record : CheckPhase.play,
            level: peak,
          ));
        }
        if (input == 0) n.write(stream, frame);
        i++;
      }
      if (stopped) return;
      if (input == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      n.close(stream);
      stream = nullptr;
    }
  } catch (_) {
    ui.send((phase: CheckPhase.failed, level: 0.0));
  } finally {
    if (stream != nullptr) n.close(stream);
    if (devices != nullptr) n.freeDevices(devices);
    buffer.asTypedList(frameSize * frames).fillRange(0, frameSize * frames, 0);
    calloc.free(buffer);
    commands.close();
  }
}
