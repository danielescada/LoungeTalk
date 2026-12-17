// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'audio/voice.dart';
import 'network/address.dart';
import 'network/lounge.dart';

typedef _Start = ({
  String room,
  String password,
  String name,
  bool host,
  Destination? destination,
  AudioOptions options,
  bool muted,
  bool virtual,
});
typedef _State = ({int id, List<Member> members, bool muted, Failure? warning});
typedef _Config = ({AudioOptions options, bool muted});
typedef _Level = ({int id, double value});

/// A fresh worker owns the socket, device handles and codec state for exactly
/// one call. No PCM, passwords or audio packets travel back to the UI.
class _Worker {
  _Worker(this.ui);
  final SendPort ui;
  final _commands = ReceivePort();
  Lounge? _room, _opening;
  VoiceEngine? _voice;
  bool _closed = false;
  Failure? _warning;

  static void run(SendPort ui) {
    final worker = _Worker(ui);
    ui.send(worker._commands.sendPort);
    worker._commands.listen(worker._command);
  }

  void _command(dynamic message) {
    if (_closed) return;
    switch (message) {
      case _Start start:
        unawaited(_start(start));
      case _Config config:
        _apply(config);
      case _Level gain:
        _voice?.setVolume(gain.id, gain.value);
      case 'stop':
        _stop();
    }
  }

  Future<void> _start(_Start start) async {
    try {
      final room = await Lounge.connect(
        host: start.host,
        room: start.room,
        password: start.password,
        name: start.name,
        destination: start.destination,
        muted: true,
        bindAddress: start.virtual ? InternetAddress.loopbackIPv4 : null,
        onOpening: (value) => _opening = value,
        onChanged: _publish,
        onEnd: _stop,
        onFrame: (id, index, opus) => _voice?.receive(id, index, opus),
      );
      if (_closed) {
        room.close();
        return;
      }
      _opening = null;
      _room = room;
      _voice = VoiceEngine(room.sendVoice, ui.send, simulated: start.virtual);
      _apply((options: start.options, muted: start.muted));
    } on Failure catch (e) {
      _stop(e);
    } catch (_) {
      _stop(_room == null ? Failure.network : Failure.audio);
    }
  }

  void _apply(_Config config) {
    final voice = _voice;
    if (voice == null) return;
    voice.configure(config.options, muted: config.muted);
    _warning = !voice.listening
        ? Failure.audio
        : !config.muted && !voice.recording
        ? Failure.microphone
        : null;
    _room!.setMuted(!voice.recording);
    _publish();
  }

  void _publish() {
    final room = _room;
    if (room == null || _closed) return;
    _voice?.roster(room.myId, room.members.map((m) => m.id).toSet());
    ui.send((
      id: room.myId,
      members: room.members,
      muted: room.muted,
      warning: _warning,
    ));
  }

  void _stop([Failure? reason]) {
    if (_closed) return;
    _closed = true;
    _opening?.close();
    _room?.close();
    _voice?.dispose();
    _commands.close();
    if (reason != null) ui.send(reason);
  }
}

Future<bool> _permission() async {
  if (Platform.isIOS || Platform.isAndroid) {
    return (await Permission.microphone.request()).isGranted;
  }
  if (Platform.isMacOS) {
    return await const MethodChannel('org.loungetalk/mic')
            .invokeMethod<bool>('request') ??
        false;
  }
  return true;
}

const _android = MethodChannel('org.loungetalk/call');

class Session extends ChangeNotifier {
  Session({this.virtual = false});
  final bool virtual;
  final levels = <int, double>{}, _saved = <int, double>{};
  Set<int> speaking = {};
  AudioOptions options = const AudioOptions();
  List<Member> members = const [];
  String title = '';
  bool host = false, connecting = false, muted = true;
  bool get active => members.isNotEmpty;
  int me = 0;
  Failure? error, warning;
  SendPort? _worker;
  ReceivePort? _events;
  Completer<void>? _finished;
  bool _disposed = false;
  int _attempt = 0;
  bool _permissionDenied = false;
  bool? _backgroundMic;

  Future<void> _background(bool? mic) async {
    if (virtual || !Platform.isAndroid || mic == _backgroundMic) return;
    _backgroundMic = mic;
    try {
      await _android.invokeMethod<void>(mic == null ? 'stop' : 'start', mic);
    } on PlatformException {
      // Background operation can be disallowed. Keep the foreground call.
      _backgroundMic = null;
    }
  }

  Future<void> start({
    required String room,
    required String name,
    required String password,
    required bool create,
    required bool startMuted,
    Destination? destination,
  }) async {
    if (active || connecting) return;
    final attempt = ++_attempt;
    error = null;
    connecting = true;
    title = room;
    host = create;
    _notify();
    try {
      if (!virtual &&
          Platform.isAndroid &&
          (await _android.invokeMethod<bool>('lanPermission') ?? false)) {
        final granted =
            (await Permission.accessLocalNetwork.request()).isGranted;
        if (_attempt != attempt) return;
        if (!granted && (create || destination == null)) {
          _clear();
          error = Failure.network;
          _notify();
          return;
        }
      }
      _permissionDenied = !startMuted && !virtual && !await _permission();
      if (_attempt != attempt) return;
      final worker = await _launch(attempt);
      if (_attempt != attempt) return;
      worker?.send((
        room: room,
        password: password,
        name: name,
        host: create,
        destination: destination,
        options: options,
        muted: startMuted || _permissionDenied,
        virtual: virtual,
      ));
    } catch (_) {
      if (_attempt == attempt) {
        _events?.close();
        _clear();
        error = Failure.network;
        _notify();
      }
    }
  }

  // The event listener must not capture the password in its closure.
  Future<SendPort?> _launch(int attempt) async {
    final ready = Completer<SendPort?>();
    final events = _events = ReceivePort();
    final finished = _finished = Completer<void>();
    // Publish the disconnect reason and the cleared roster together. The
    // final reason and the isolate exit are two separate port messages.
    var exitReason = Failure.network;
    events.listen((message) {
      if (message == null) {
        if (!ready.isCompleted) ready.complete(null);
        events.close();
        finished.complete();
        if (_attempt == attempt) {
          _clear();
          error = exitReason;
          _notify();
        }
        return;
      }
      if (_attempt != attempt) {
        if (message is SendPort) {
          message.send('stop');
          if (!ready.isCompleted) ready.complete(null);
        }
        return;
      }
      if (message is SendPort) {
        _worker = message;
        ready.complete(message);
      } else if (message is Failure) {
        exitReason = message;
      } else {
        _update(message);
      }
    });
    await Isolate.spawn(
      _Worker.run,
      events.sendPort,
      onExit: events.sendPort,
      onError: events.sendPort,
    );
    return ready.future;
  }

  void _update(dynamic message) {
    switch (message) {
      case _State state:
        me = state.id;
        muted = state.muted;
        unawaited(_background(!muted));
        members = state.members;
        connecting = false;
        warning = _permissionDenied ? Failure.microphone : state.warning;
        levels.removeWhere((id, _) => !members.any((m) => m.id == id));
        _saved.removeWhere((id, _) => !members.any((m) => m.id == id));
        speaking.removeWhere((id) => !members.any((m) => m.id == id));
      case Set<int> speakers:
        speaking = speakers;
      default:
        // Unhandled worker errors arrive separately from the exit signal.
        return;
    }
    _notify();
  }

  Future<void> toggleMic() async {
    if (!active) return;
    final attempt = _attempt;
    if (muted && !virtual && !await _permission()) {
      if (attempt != _attempt) return;
      _permissionDenied = true;
      warning = Failure.microphone;
      _notify();
      return;
    }
    if (attempt != _attempt) return;
    _permissionDenied = false;
    _worker?.send((options: options, muted: !muted));
  }

  void apply(AudioOptions next) {
    options = next;
    _worker?.send((options: next, muted: muted));
    _notify();
  }

  void volume(int id, double value) {
    if (value > 0) _saved[id] = value;
    levels[id] = value;
    _worker?.send((id: id, value: value));
    _notify();
  }

  void silence(int id) =>
      volume(id, levels[id] == 0 ? (_saved[id] ?? 1.0) : 0.0);

  Future<void> leave() async {
    final finished = _finished;
    _attempt++;
    _worker?.send('stop');
    _clear();
    error = null;
    _notify();
    if (finished != null) {
      await finished.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () {},
      );
    }
  }

  void _clear() {
    unawaited(_background(null));
    connecting = false;
    members = const [];
    levels.clear();
    _saved.clear();
    title = '';
    speaking = {};
    warning = null;
    me = 0;
    muted = true;
    _worker = null;
    _events = null;
    _finished = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(leave());
    super.dispose();
  }
}
