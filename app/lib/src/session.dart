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
import 'network/invite.dart';

typedef _Start = ({
  String room,
  String password,
  Ticket? ticket,
  String name,
  bool host,
  Destination? destination,
  AudioOptions options,
  bool muted,
  bool virtual,
});
typedef _State = ({
  int id,
  List<Member> members,
  Set<int> unstable,
  bool locked,
  Set<String> tickets,
  bool muted,
  Failure? warning,
});
typedef _Config = ({AudioOptions options, bool muted, bool deaf});
typedef _Level = ({int id, double value});

typedef _TicketReply = ({Ticket? ticket});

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
        _room?.silence(gain.id, gain.value == 0);
      case 'hidden':
        _voice?.setVisible(false);
      case 'visible':
        _voice?.setVisible(true);
      case 'lock':
        _room?.setLocked(true);
      case 'unlock':
        _room?.setLocked(false);
      case 'ticket':
        unawaited(_issue());
      case 'stop':
        _stop();
    }
  }

  Future<void> _issue() async {
    Ticket? ticket;
    try {
      ticket = await _room?.issueTicket();
    } on Exception {
      ticket = null;
    }
    if (!_closed) ui.send((ticket: ticket));
  }

  Future<void> _start(_Start start) async {
    try {
      final room = await Lounge.connect(
        host: start.host,
        room: start.room,
        password: start.password,
        ticket: start.ticket,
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
      _apply((options: start.options, muted: start.muted, deaf: false));
    } on Failure catch (e) {
      _stop(e);
    } catch (_) {
      _stop(_room == null ? Failure.network : Failure.audio);
    }
  }

  void _apply(_Config config) {
    final voice = _voice;
    if (voice == null) return;
    voice.configure(config.options, muted: config.muted, deaf: config.deaf);
    _warning = !voice.listening && !config.deaf
        ? Failure.audio
        : !config.muted && !voice.recording
        ? Failure.microphone
        : null;
    _room!.pausePlayback(!voice.listening || config.options.volume == 0);
    _room!.setMuted(!voice.recording);
    _publish();
  }

  void _publish() {
    final room = _room;
    if (room == null || _closed) return;
    _voice?.roster(
      room.myId,
      room.members.map((m) => m.id).toSet(),
      hasListeners: room.hasListeners,
      constrained: room.constrained,
    );
    ui.send((
      id: room.myId,
      members: room.members,
      unstable: room.unstable,
      locked: room.locked,
      tickets: room.pendingTickets,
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

Future<bool> microphonePermission() async {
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
  Set<int> speaking = {}, unstable = {};
  bool get reconnecting => !host && unstable.contains(0);
  AudioOptions options = const AudioOptions();
  List<Member> members = const [];
  String title = '';
  bool locked = false;
  Set<String> tickets = {};
  Completer<Ticket?>? _pendingTicket;
  InviteKey? _inviteKey;

  String? invitation(Destination? destination, Ticket? ticket) {
    if (!host ||
        !active ||
        locked ||
        (ticket != null && !tickets.contains(ticket.id))) {
      return null;
    }
    return _inviteKey?.seal(Invite(title, destination, ticket));
  }

  void setVisible(bool value) => _worker?.send(value ? 'visible' : 'hidden');

  void lock(bool value) {
    if (host && active) _worker?.send(value ? 'lock' : 'unlock');
  }

  Future<Ticket?> issueTicket() async {
    if (!host ||
        !active ||
        locked ||
        _pendingTicket != null ||
        _worker == null) {
      return null;
    }
    final ready = _pendingTicket = Completer<Ticket?>();
    _worker!.send('ticket');
    return ready.future;
  }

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
  bool deaf = false, localKeys = false;
  bool _wantMute = true;
  int _micRequest = 0;
  Object? _press;
  Timer? _safety;
  bool get holding => _press != null;

  void shortcutFallback(bool value) {
    if (localKeys == value) return;
    localKeys = value;
    _notify();
  }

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
    Ticket? ticket,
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
      _permissionDenied =
          !startMuted && !virtual && !await microphonePermission();
      if (_attempt != attempt) return;
      _wantMute = startMuted || _permissionDenied;
      if (create) {
        final key = await InviteKey.create(password);
        if (_attempt != attempt) {
          key.dispose();
          return;
        }
        _inviteKey = key;
      }
      final worker = await _launch(attempt);
      if (_attempt != attempt) return;
      worker?.send((
        room: room,
        password: password,
        ticket: ticket,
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
      case _TicketReply reply:
        _pendingTicket?.complete(reply.ticket);
        _pendingTicket = null;
        return;
      case _State state:
        locked = state.locked;
        tickets = state.tickets;
        me = state.id;
        unstable = state.unstable;
        muted = state.muted;
        unawaited(_background(!muted));
        members = state.members;
        connecting = false;
        warning = _permissionDenied ? Failure.microphone : state.warning;
        if (state.warning == Failure.microphone) _wantMute = true;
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

  // Invalidate a pending OS permission prompt on release, deafen and exit.
  Future<void> _setMic(bool off) async {
    final request = ++_micRequest;
    if (!active) return;
    if (!off && !virtual) {
      bool granted = false;
      try {
        granted = await microphonePermission();
      } on PlatformException {
        granted = false;
      }
      if (request != _micRequest || !active) return;
      _permissionDenied = !granted;
      if (!granted) off = true;
    }
    _wantMute = off;
    _configure();
  }

  void _configure() {
    _worker?.send((options: options, muted: _wantMute || deaf, deaf: deaf));
    _notify();
  }

  Future<void> toggleMic() async {
    if (!active || deaf || holding) return;
    await _setMic(!muted);
  }

  void hold(Object source, bool down) {
    if (!down) {
      if (source == _press) releaseTalk();
      return;
    }
    if (!active || deaf || holding || !muted || !_wantMute) return;
    _press = source;
    // A lost release event must never leave the mic open indefinitely.
    _safety = Timer(const Duration(seconds: 60), releaseTalk);
    _notify();
    unawaited(_setMic(false));
  }

  void releaseTalk() {
    if (!holding) return;
    _press = null;
    _safety?.cancel();
    unawaited(_setMic(true));
  }

  void toggleDeaf() {
    if (!active) return;
    releaseTalk();
    deaf = !deaf;
    // Require an explicit unmute after resuming playback.
    unawaited(_setMic(true));
  }

  void apply(AudioOptions next) {
    if (!next.shortcuts && _press == 'key') releaseTalk();
    options = next;
    _configure();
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
    _inviteKey?.dispose();
    _inviteKey = null;
    locked = false;
    tickets = {};
    _pendingTicket?.complete(null);
    _pendingTicket = null;
    _safety?.cancel();
    _press = null;
    _micRequest++;
    deaf = false;
    _wantMute = true;
    localKeys = false;
    unawaited(_background(null));
    connecting = false;
    members = const [];
    levels.clear();
    _saved.clear();
    title = '';
    speaking = {};
    unstable = {};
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
