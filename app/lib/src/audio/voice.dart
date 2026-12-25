// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'native.dart' as n;

const frameSize = 480; // 20 ms, mono, 24 kHz

enum Quality {
  low(16000),
  normal(24000),
  high(40000),
  adaptive(24000);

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
  Encoder(Quality quality)
    : _handle = n.encoder(quality.bitrate),
      _bitrate = quality.bitrate {
    if (_handle == nullptr) {
      calloc.free(_packet);
      throw StateError('Opus encoder unavailable');
    }
  }
  final n.Handle _handle;
  int _bitrate;
  int get bitrate => _bitrate;

  void tune(Quality quality, {required bool constrained}) {
    final rate = quality == Quality.adaptive && constrained
        ? Quality.low.bitrate
        : quality.bitrate;
    if (rate == _bitrate) return;
    n.setBitrate(_handle, rate);
    _bitrate = rate;
  }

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

/// Six reusable slots, ordered by frame number. Adjust startup delay only
/// between bursts. Conceal at most two consecutive missing packets.
/// Never play a burst of old audio after a stall or a long DTX gap.
class VoiceTrack {
  final _decoder = n.decoder();
  final _packet = calloc<Uint8>(256);
  late final _bytes = _packet.asTypedList(256);
  final _frame = calloc<Float>(frameSize);
  static const _limit = 6;
  final _numbers = Uint32List(_limit);
  final _packets = List<Uint8List?>.filled(_limit, null);
  int _length = 0, _delay = 2, _steady = 0;
  int get preRoll => _delay;

  Uint8List? _pop() {
    if (_length == 0) return null;
    final packet = _packets[0];
    _length--;
    for (var i = 0; i < _length; i++) {
      _numbers[i] = _numbers[i + 1];
      _packets[i] = _packets[i + 1];
    }
    _packets[_length] = null;
    return packet;
  }

  void _late() {
    _delay = min(3, _delay + 1);
    _steady = 0;
  }

  late final _samples = _frame.asTypedList(frameSize);
  int? _next;
  int _wait = 0, _missing = 0;
  double volume = 1;
  int get buffered => _length;
  bool get playing => _next != null || _length > 0;

  void push(int number, Uint8List packet) {
    if (packet.isEmpty ||
        packet.length > 256 ||
        _decoder == nullptr ||
        volume == 0) {
      return;
    }
    if (_next != null && number < _next!) {
      if (_next! - number < 5) _late();
      return;
    }
    if (_next != null && number - _next! > 8) reset();
    var pos = _length;
    while (pos > 0 && _numbers[pos - 1] > number) {
      pos--;
    }
    if (pos > 0 && _numbers[pos - 1] == number) return;
    if (_length == _limit) {
      if (pos == 0) return;
      _pop();
      pos--;
      _next = null;
    }
    for (var i = _length; i > pos; i--) {
      _numbers[i] = _numbers[i - 1];
      _packets[i] = _packets[i - 1];
    }
    _numbers[pos] = number;
    _packets[pos] = packet;
    _length++;
  }

  void reset() {
    _packets.fillRange(0, _length, null);
    _length = 0;
    _wait = 0;
    _missing = 0;
    _next = null;
  }

  bool mix(Float32List dest) {
    if (_next == null) {
      if (_length == 0 || (_length <= _delay && _wait++ < _delay)) {
        return false;
      }
      _next = _numbers[0];
    }
    final packet = _length > 0 && _numbers[0] == _next ? _pop() : null;
    _next = _next! + 1;
    if (packet == null) {
      if (_length > 0 && _missing == 0) _late();
      if (++_missing > 2) {
        _next = null;
        _wait = 0;
        _missing = 0;
        return false;
      }
    } else {
      _missing = 0;
      if (++_steady >= 150) {
        _delay = max(1, _delay - 1);
        _steady = 0;
      }
      _bytes.setRange(0, packet.length, packet);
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
  bool _alone = true, _constrained = false;
  bool _visible = true;
  void setVisible(bool visible) {
    if (visible == _visible) return;
    _visible = visible;
    if (!visible) {
      _lastActive.clear();
      onActivity({});
    } else if (recording) {
      if (!encoding) n.discardInput(_input);
      _wake();
    }
  }

  bool get encoding => _encoder != null;
  bool get polling => _pump != null;
  int get decoderCount => _tracks.length;
  void _updateEncoder() {
    if (_alone || !recording || _options.gain == 0) {
      _encoder?.dispose();
      _encoder = null;
      return;
    }
    if (_encoder == null) {
      n.discardInput(_input);
      _encoder = Encoder(_options.quality);
      _wake();
    }
    _encoder!.tune(_options.quality, constrained: _constrained);
  }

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
    if (deaf) muted = true;
    if (_input != nullptr && (muted || _options.input != options.input)) {
      n.close(_input);
      _input = nullptr;
    }
    if (_output != nullptr && (deaf || _options.output != options.output)) {
      n.close(_output);
      _output = nullptr;
    }
    if (!deaf && _output == nullptr) _output = _open(0, options.output);
    if (!listening && recording) {
      n.close(_input);
      _input = nullptr;
    }
    if (!muted && _input == nullptr && listening) {
      _input = _open(1, options.input);
    }
    if (!listening || options.volume == 0) {
      for (final track in _tracks.values) {
        track.dispose();
      }
      _tracks.clear();
    }
    _options = options;
    _updateEncoder();
    _wake();
  }

  void _wake() {
    _pump ??= Timer.periodic(const Duration(milliseconds: 10), (_) => _tick());
  }

  void roster(
    int local,
    Set<int> ids, {
    bool hasListeners = true,
    bool constrained = false,
  }) {
    myId = local;
    _alone = ids.length < 2 || !hasListeners;
    _constrained = constrained;
    _updateEncoder();
    _tracks.removeWhere((key, track) {
      if (ids.contains(key)) return false;
      track.dispose();
      return true;
    });
    _volumes.removeWhere((key, _) => !ids.contains(key));
    _lastActive.removeWhere((key, _) => !ids.contains(key));
  }

  void receive(int id, int number, Uint8List packet) {
    if (!listening || _options.volume == 0 || _volumes[id] == 0) return;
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
    if (volume == 0) _tracks.remove(id)?.dispose();
  }

  void _tick() {
    final now = _clock.elapsedMilliseconds;
    final count = _lastActive.length;
    final capture = recording && (_visible || encoding);
    if (capture && n.read(_input, _frame) == 1) {
      var power = 0.0;
      for (var i = 0; i < frameSize; i++) {
        final s = (_samples[i] * _options.gain).clamp(-1.0, 1.0);
        _samples[i] = s;
        power += s * s;
      }
      if (_visible && power > 0.012) _lastActive[myId] = now;
      if (_encoder != null) {
        final encoded = _encoder!.encode(_frame);
        _index = (_index + 1) & 0xffffffff;
        if (encoded != null) onVoice(_index, encoded);
      }
    }
    final playing = listening && _tracks.values.any((track) => track.playing);
    if (!playing && !capture && _lastActive.isEmpty) {
      _pump?.cancel();
      _pump = null;
      return;
    }
    if (playing && n.queued(_output) < frameSize) {
      _samples.fillRange(0, frameSize, 0);
      for (final entry in _tracks.entries) {
        if (entry.value.playing && entry.value.mix(_samples) && _visible) {
          _lastActive[entry.key] = now;
        }
      }
      for (var i = 0; i < frameSize; i++) {
        _samples[i] = max(-1.0, min(1.0, _samples[i] * _options.volume));
      }
      n.write(_output, _frame);
    }
    if (!_visible || (count == 0 && _lastActive.isEmpty)) return;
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
