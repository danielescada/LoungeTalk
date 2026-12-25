// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:collection';
import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'native.dart' as n;

const frameSize = 480; // 20 ms, mono, 24 kHz

enum Quality {
  low(16000),
  normal(24000),
  high(40000);

  const Quality(this.bitrate);
  final int bitrate;
}

typedef DeviceNames = ({List<String> input, List<String> output});

/// Settings never leave this process. Match by name to avoid selecting an
/// unrelated microphone after a USB device changes the enumeration order.
class AudioOptions {
  const AudioOptions({
    this.input = '',
    this.output = '',
    this.gain = 1,
    this.volume = 1,
    this.quality = Quality.normal,
    this.shortcuts = false,
  });
  final String input, output;
  final double gain, volume;
  final Quality quality;
  final bool shortcuts;

  AudioOptions copy({
    String? input,
    String? output,
    double? gain,
    double? volume,
    Quality? quality,
    bool? shortcuts,
  }) => AudioOptions(
    input: input ?? this.input,
    output: output ?? this.output,
    gain: gain ?? this.gain,
    volume: volume ?? this.volume,
    quality: quality ?? this.quality,
    shortcuts: shortcuts ?? this.shortcuts,
  );
}

List<String> _names(n.Handle devices, int input) {
  final result = <String>[];
  for (var i = 0; ; i++) {
    final ptr = n.name(devices, input, i);
    if (ptr == nullptr) break;
    result.add(ptr.toDartString());
  }
  return result;
}

DeviceNames listDevices() {
  final d = n.devices(0);
  if (d == nullptr) return (input: <String>[], output: <String>[]);
  try {
    return (input: _names(d, 1), output: _names(d, 0));
  } finally {
    n.freeDevices(d);
  }
}

class Encoder {
  Encoder(Quality quality) : _handle = n.encoder(quality.bitrate) {
    if (_handle == nullptr) throw StateError('Opus encoder unavailable');
  }
  final n.Handle _handle;
  final _packet = calloc<Uint8>(256);

  Uint8List? encode(n.Samples frame) {
    final length = n.encode(_handle, frame, _packet);
    // Opus DTX emits a one-byte marker. Suppress it entirely on the wire.
    if (length <= 1) return null;
    return _packet.asTypedList(length);
  }

  void dispose() {
    calloc.free(_packet);
    n.freeEncoder(_handle);
  }
}

/// Per-speaker reorder queue. Two frames of pre-roll absorb small network
/// jitter. For short gaps ask Opus for packet loss concealment, then stop.
/// Never play a burst of old audio after a stall or a long DTX gap.
class VoiceTrack {
  final _decoder = n.decoder();
  final _packet = calloc<Uint8>(256);
  final _frame = calloc<Float>(frameSize);
  final _pending = SplayTreeMap<int, Uint8List>();
  late final _samples = _frame.asTypedList(frameSize);
  int? _next;
  int _wait = 0, _missing = 0;
  double volume = 1;
  int get buffered => _pending.length;
  bool get playing => _next != null || _pending.isNotEmpty;

  void push(int number, Uint8List packet) {
    if (packet.isEmpty ||
        packet.length > 256 ||
        _decoder == nullptr ||
        volume == 0) {
      return;
    }
    if (_next != null && number < _next!) return;
    if (_next != null && number - _next! > 8) reset();
    _pending[number] = packet;
    while (_pending.length > 6) {
      _pending.remove(_pending.firstKey());
      _next = _pending.firstKey();
    }
  }

  void reset() {
    _pending.clear();
    _wait = 0;
    _missing = 0;
    _next = null;
  }

  bool mix(Float32List dest) {
    if (_next == null) {
      if (_pending.isEmpty || (_pending.length < 3 && _wait++ < 2)) {
        return false;
      }
      _next = _pending.firstKey();
    }
    final packet = _pending.remove(_next);
    _next = _next! + 1;
    if (packet == null) {
      if (++_missing > 2) {
        _next = null;
        _wait = 0;
        _missing = 0;
        return false;
      }
    } else {
      _missing = 0;
      _packet.asTypedList(packet.length).setAll(0, packet);
    }
    if (n.decode(_decoder, _packet, packet?.length ?? 0, _frame) != frameSize) {
      return false;
    }
    var energy = 0.0;
    for (var i = 0; i < frameSize; i++) {
      final sample = _samples[i];
      dest[i] += sample * volume;
      energy += sample * sample;
    }
    return packet != null && energy > 0.012;
  }

  void dispose() {
    if (_decoder != nullptr) n.freeDecoder(_decoder);
    calloc.free(_packet);
    calloc.free(_frame);
    reset();
  }
}

/// Runs in the call isolate. Device clocks drive the number of frames read
/// and written. The timer only polls short rings, never the UI thread.
class VoiceEngine {
  VoiceEngine(this.onVoice, this.onActivity, {bool simulated = false})
    : _devices = n.devices(simulated ? 1 : 0);
  final void Function(int index, Uint8List frame) onVoice;
  final void Function(Set<int> speakers) onActivity;
  final _tracks = <int, VoiceTrack>{};
  final _volumes = <int, double>{};
  final _lastActive = <int, int>{};
  final _clock = Stopwatch()..start();
  final n.Handle _devices;
  final _frame = calloc<Float>(frameSize);
  late final _samples = _frame.asTypedList(frameSize);
  n.Handle _input = nullptr, _output = nullptr;
  AudioOptions _options = const AudioOptions();
  int _index = 0, myId = 0;
  Encoder? _encoder;
  Timer? _pump;
  bool get listening => _output != nullptr;
  bool get recording => _input != nullptr;
  bool _alone = true;

  n.Handle _open(int input, String requested) {
    if (_devices == nullptr) return nullptr;
    final index = requested.isEmpty
        ? -1
        : _names(_devices, input).indexOf(requested);
    if (requested.isNotEmpty && index < 0) return nullptr;
    return n.open(_devices, input, index);
  }

  void configure(
    AudioOptions options, {
    required bool muted,
    bool deaf = false,
  }) {
    if (deaf) {
      muted = true;
      for (final track in _tracks.values) {
        track.reset();
      }
    }
    if (_input != nullptr && (muted || _options.input != options.input)) {
      n.close(_input);
      _input = nullptr;
    }
    if (_output != nullptr && (deaf || _options.output != options.output)) {
      n.close(_output);
      _output = nullptr;
    }
    if (!deaf && _output == nullptr) _output = _open(0, options.output);
    if (!muted && _input == nullptr && listening) {
      _input = _open(1, options.input);
    }
    if (_encoder != null &&
        (_options.quality != options.quality || !recording)) {
      _encoder!.dispose();
      _encoder = null;
    }
    if (recording) _encoder ??= Encoder(options.quality);
    _options = options;
    _wake();
  }

  void _wake() {
    _pump ??= Timer.periodic(const Duration(milliseconds: 10), (_) => _tick());
  }

  void roster(int local, Set<int> ids) {
    myId = local;
    _alone = ids.length < 2;
    _tracks.removeWhere((key, track) {
      if (ids.contains(key)) return false;
      track.dispose();
      return true;
    });
    _volumes.removeWhere((key, _) => !ids.contains(key));
    _lastActive.removeWhere((key, _) => !ids.contains(key));
  }

  void receive(int id, int number, Uint8List packet) {
    if (!listening || _volumes[id] == 0) return;
    final track = _tracks.putIfAbsent(
      id,
      () => VoiceTrack()..volume = _volumes[id] ?? 1,
    );
    track.push(number, packet);
    _wake();
  }

  void setVolume(int id, double volume) {
    _volumes[id] = volume;
    final track = _tracks[id];
    if (track == null) return;
    track.volume = volume;
    if (volume == 0) track.reset();
  }

  void _tick() {
    final now = _clock.elapsedMilliseconds;
    final count = _lastActive.length;
    if (recording && n.read(_input, _frame) == 1) {
      var power = 0.0;
      for (var i = 0; i < frameSize; i++) {
        final s = (_samples[i] * _options.gain).clamp(-1.0, 1.0);
        _samples[i] = s;
        power += s * s;
      }
      if (power > 0.012) _lastActive[myId] = now;
      if (!_alone) {
        final encoded = _encoder!.encode(_frame);
        _index = (_index + 1) & 0xffffffff;
        if (encoded != null) onVoice(_index, encoded);
      }
    }
    final playing = listening && _tracks.values.any((track) => track.playing);
    if (!playing && !recording && _lastActive.isEmpty) {
      _pump?.cancel();
      _pump = null;
      return;
    }
    if (playing && n.queued(_output) < frameSize) {
      _samples.fillRange(0, frameSize, 0);
      for (final entry in _tracks.entries) {
        if (entry.value.mix(_samples)) _lastActive[entry.key] = now;
      }
      for (var i = 0; i < frameSize; i++) {
        _samples[i] = max(-1.0, min(1.0, _samples[i] * _options.volume));
      }
      n.write(_output, _frame);
    }
    final newSpeaker = _lastActive.length != count;
    _lastActive.removeWhere((id, time) => now - time > 350);
    if (newSpeaker || count != _lastActive.length) {
      onActivity(_lastActive.keys.toSet());
    }
  }

  void dispose() {
    _pump?.cancel();
    if (recording) n.close(_input);
    if (listening) n.close(_output);
    if (_devices != nullptr) n.freeDevices(_devices);
    for (final track in _tracks.values) {
      track.dispose();
    }
    _encoder?.dispose();
    calloc.free(_frame);
  }
}
