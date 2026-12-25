// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals, setEquals;

import 'address.dart';
import 'secure.dart';
import 'quality.dart';
import 'invite.dart';

typedef Member = ({int id, String name, bool muted});
typedef Endpoint = (InternetAddress, int);
typedef FrameHandler = void Function(int id, int frame, Uint8List opus);

enum Failure {
  unavailable,
  locked,
  ticket,
  password,
  full,
  timeout,
  closed,
  audio,
  microphone,
  invalid,
  network,
}

// Public handshake records. The application protocol is inside _sealed.
const _hello = 1,
    _challenge = 2,
    _proof = 3,
    _accept = 4,
    _reject = 5,
    _sealed = 6,
    _path = 7,
    _ticketHello = 8,
    _locked = 9,
    _spent = 10;
const _noTicket = 9, _preferences = 10;
const _probe = 6, _verifyPath = 7, _confirmPath = 8;
const _status = 1, _roster = 2, _audio = 3, _leave = 4, _full = 5;
const _prefix = [0x4c, 0x54, 1];
const _handshakeHeader = 16; // magic, kind, 12-byte guest token
const _helloLength = _handshakeHeader + 416;

class _Attempt {
  _Attempt(this.token, this.since, this.ticket);
  final String? ticket;
  final Uint8List token;
  final int since;
  ChallengeState? challenge;
  Uint8List? proof;
  Uint8List? reply;
}

class _Peer {
  _Peer(this.link, this.lastSeen, [this.ticket]);
  String? ticket;
  final SecureLink link;
  Member? member;
  int lastSeen;
  int lastControl = 0;
  final quality = LinkQuality();
  bool paused = false, requestedLow = false;
  int lastPreferences = 0, preferencesAt = 0;
  Set<int> ignored = {};
  Endpoint? candidate;
  Uint8List? challenge;
  int challengedAt = 0;
  int frames = 0;
  int lastRefill = 0;
}

// Avoid blocking the live call during Argon2id. Capture only these strings.
Future<RoomSecret> _verifier(String room, String password) =>
    Isolate.run(() => RoomSecret.create(room, password));

/// One UDP port per host. A guest sends one encoded copy, and the host
/// re-encrypts it for the other members without re-encoding it.
class Lounge {
  Lounge._(
    this.name,
    this.host,
    this._onChanged,
    this._onEnd,
    this._onFrame,
    this.muted,
  );
  final String name;
  final bool host;
  final void Function() _onChanged;
  final void Function(Failure) _onEnd;
  final FrameHandler _onFrame;
  final _clock = Stopwatch()..start();
  final _sockets = <InternetAddressType, RawDatagramSocket>{};
  final _pending = <Endpoint, _Attempt>{};
  final _peers = <Endpoint, _Peer>{};
  RoomSecret? _secret;
  late final String _room;
  bool _lockedRoom = false, _issuing = false;
  bool get locked => _lockedRoom;
  Set<String> get pendingTickets => _tickets.keys.toSet();
  int _generation = 0;
  final _tickets = <String, ({RoomSecret verifier, int expires})>{};

  void setLocked(bool value) {
    if (!host || _closed || value == locked) return;
    _lockedRoom = value;
    if (value) {
      _revokeAll();
      _pending.clear();
      for (final from in _peers.keys.toList()) {
        if (_peers[from]!.member == null) _drop(from);
      }
    }
    _onChanged();
  }

  Future<Ticket?> issueTicket({
    Duration lifetime = const Duration(minutes: 10),
  }) async {
    if (lifetime <= Duration.zero || lifetime > const Duration(minutes: 10)) {
      return null;
    }
    if (!host || _closed || locked || _secret == null || _issuing) return null;
    _expireTickets();
    if (_tickets.length >= capacity) return null;
    _issuing = true;
    final generation = _generation;
    try {
      final ticket = Ticket.generate();
      final secret = await _verifier(_room, ticket.secret);
      if (_closed ||
          locked ||
          generation != _generation ||
          _tickets.containsKey(ticket.id)) {
        secret.dispose();
        return null;
      }
      _tickets[ticket.id] = (
        verifier: secret,
        expires: _clock.elapsedMilliseconds + lifetime.inMilliseconds,
      );
      _onChanged();
      return ticket;
    } finally {
      _issuing = false;
    }
  }

  void _revokeAll() {
    _generation++;
    for (final value in _tickets.values) {
      value.verifier.dispose();
    }
    _tickets.clear();
  }

  void _expireTickets() {
    final now = _clock.elapsedMilliseconds;
    final count = _tickets.length;
    _tickets.removeWhere((_, ticket) {
      if (now < ticket.expires) return false;
      ticket.verifier.dispose();
      return true;
    });
    if (_tickets.length != count) _onChanged();
  }

  // No await between checking the ticket and assigning a member ID.
  bool _redeem(String id) {
    final ticket = _tickets.remove(id);
    if (ticket == null) return false;
    ticket.verifier.dispose();
    return _clock.elapsedMilliseconds < ticket.expires;
  }

  Timer? _timer;
  int _nextId = 1, _lastSweep = 0, _handshakes = 0;
  bool _closed = false;
  bool muted;
  int myId = 0;
  // Keep the transport keys and replay window only for this live call.
  static const _gap = 5000, _expiry = 30000;
  int _pathChecks = 0;
  Set<int> unstable = {};
  bool get reconnecting => !host && unstable.contains(0);
  bool _paused = false, _remoteLimited = false;
  final _ignored = <int>{};
  bool get constrained =>
      _remoteLimited ||
      _peers.values.any((p) => p.quality.limited || p.requestedLow);
  bool get hasListeners =>
      !reconnecting &&
      (!host ||
          _peers.values.any(
            (p) =>
                p.member != null &&
                !unstable.contains(p.member!.id) &&
                !p.paused &&
                !p.ignored.contains(0),
          ));

  // Local filtering is immediate, even with an older host or a lost update.
  void silence(int id, bool value) {
    if (id == myId || !members.any((m) => m.id == id)) return;
    if (value ? _ignored.add(id) : _ignored.remove(id)) _sendPreferences();
  }

  void pausePlayback(bool value) {
    if (value == _paused) return;
    _paused = value;
    _sendPreferences();
  }

  bool get _lowRequest => !host && _peers.values.any((p) => p.quality.limited);
  int _repeatPreferences = 0;
  void _sendPreferences({bool repeat = false}) {
    if (host || _closed || myId == 0) return;
    if (!repeat) {
      _repeatPreferences = 3;
    } else if (_repeatPreferences > 0) {
      _repeatPreferences--;
    } else if (!_paused && _ignored.isEmpty && !_lowRequest) {
      return;
    }
    _broadcast([
      _preferences,
      (_paused ? 1 : 0) | (_lowRequest ? 2 : 0),
      for (final id in _ignored) ...[id >> 8, id & 255],
    ]);
  }

  List<Member> members = const [];
  int get port => _sockets.values.first.port;
  void Function(Endpoint, int, Uint8List)? _handshake;
  Completer<void>? _joined;

  static Future<Lounge> connect({
    required bool host,
    required String room,
    required String password,
    required String name,
    Destination? destination,
    Ticket? ticket,
    bool muted = false,
    required void Function() onChanged,
    required void Function(Failure) onEnd,
    required FrameHandler onFrame,
    int port = loungePort,
    InternetAddress? bindAddress,
    InternetAddress? discoveryAddress,
    void Function(Lounge)? onOpening,
  }) async {
    if (!validLabel(name) ||
        !validRoom(room) ||
        (ticket != null && host) ||
        (ticket == null && password.trim().length < 8) ||
        password.length > 128) {
      throw Failure.invalid;
    }
    final lounge = Lounge._(name, host, onChanged, onEnd, onFrame, muted);
    lounge._room = room;
    try {
      onOpening?.call(lounge);
      if (host) {
        if (bindAddress != null) {
          await lounge._bind(bindAddress, port);
        } else {
          // Linux normally receives v4 as mapped addresses on the v6 socket.
          // Systems with separate stacks also need an explicit v4 socket.
          try {
            await lounge._bind(InternetAddress.anyIPv6, port);
          } on SocketException {
            // IPv6 can be disabled by the OS.
          }
          try {
            await lounge._bind(
              InternetAddress.anyIPv4,
              lounge._sockets.isEmpty ? port : lounge.port,
            );
          } on SocketException {
            if (lounge._sockets.isEmpty) rethrow;
          }
        }
        final secret = await RoomSecret.create(room, password);
        if (lounge._closed) {
          secret.dispose();
          throw Failure.closed;
        }
        lounge._secret = secret;
        lounge._publish();
      } else {
        final target =
            destination ??
            Destination(
              discoveryAddress ?? InternetAddress('255.255.255.255'),
              port,
            );
        final v6 = target.ip.type == InternetAddressType.IPv6;
        await lounge._bind(
          bindAddress ??
              (v6 ? InternetAddress.anyIPv6 : InternetAddress.anyIPv4),
          0,
        );
        if (destination == null) {
          lounge._sockets.values.first.broadcastEnabled = true;
        }
        await lounge._join(room, ticket?.secret ?? password, ticket?.id, (
          target.ip,
          target.port,
        ), destination == null);
      }
      if (lounge._closed) throw Failure.closed;
      lounge._timer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => lounge._tick(),
      );
      return lounge;
    } catch (e) {
      lounge.close();
      if (e is Failure) rethrow;
      if (e is SocketException) {
        throw host ? Failure.unavailable : Failure.network;
      }
      rethrow;
    }
  }

  Future<void> _bind(InternetAddress ip, int port) async {
    final socket = await RawDatagramSocket.bind(ip, port, reuseAddress: false);
    if (_closed) {
      socket.close();
      throw Failure.closed;
    }
    _sockets[ip.type] = socket;
    socket.writeEventsEnabled = false;
    socket.listen(
      (event) {
        if (event != RawSocketEvent.read || _closed) return;
        // Yield to audio and timers even during a burst.
        for (var i = 0; i < 32; i++) {
          final datagram = socket.receive();
          if (datagram == null || _closed) break;
          final data = datagram.data;
          if (data.length < 5 ||
              data.length > 1200 ||
              data[0] != _prefix[0] ||
              data[1] != _prefix[1] ||
              data[2] != _prefix[2]) {
            continue;
          }
          final from = (datagram.address, datagram.port);
          if (data[3] == _sealed) {
            _receive(from, Uint8List.sublistView(data, 4));
          } else if (host && data[3] == _path && data.length == 45) {
            _recover(from, Uint8List.sublistView(data, 4));
          } else if (data.length >= _handshakeHeader &&
              data.length <= _helloLength) {
            if (host) {
              unawaited(_authenticate(from, data));
            } else {
              _handshake?.call(from, data[3], data);
            }
          }
        }
      },
      onError: (Object error) {
        /* UDP reachability is decided by timeout. */
      },
    );
  }

  void _send(Endpoint to, List<int> bytes) {
    if (_closed) return;
    try {
      _sockets[to.$1.type]?.send(bytes, to.$1, to.$2);
    } on SocketException {
      /* A lost packet must not stall other members. */
    }
  }

  void _encrypted(Endpoint to, List<int> message) {
    final peer = _peers[to];
    if (peer == null) return;
    _writeRecord(peer, to, message);
  }

  void _writeRecord(
    _Peer peer,
    Endpoint to,
    List<int> message, {
    int type = _sealed,
  }) {
    final record = peer.link.seal(message, offset: 4)
      ..setAll(0, _prefix)
      ..[3] = type;
    _send(to, record);
  }

  /// Repeated challenges and proofs get the same reply, including when the
  /// previous reply was lost. A challenge is used for exactly one proof.
  Future<void> _authenticate(Endpoint from, Uint8List data) async {
    final now = _clock.elapsedMilliseconds;
    if (_secret == null) return;
    final type = data[3];
    final token = Uint8List.sublistView(data, 4, _handshakeHeader);
    final current = _pending[from];
    if ((type == _hello || type == _ticketHello) &&
        data.length == _helloLength) {
      if (locked) {
        _send(from, [..._prefix, _locked, ...token]);
        return;
      }
      final ticket = type == _ticketHello
          ? String.fromCharCodes(data, _handshakeHeader, _handshakeHeader + 16)
          : null;
      if (current != null && listEquals(current.token, token)) {
        if (current.reply != null) _send(from, current.reply!);
        return;
      }
      if (_peers.containsKey(from) || _pending.length >= 24) return;
      if (now - _lastSweep >= 1000) {
        _lastSweep = now;
        _handshakes = 0;
      }
      if (++_handshakes > 4 ||
          (current != null && now - current.since < 2000)) {
        return;
      }
      _expireTickets();
      final secret = ticket == null ? _secret : _tickets[ticket]?.verifier;
      if (secret == null) {
        _send(from, [..._prefix, _spent, ...token]);
        return;
      }
      final attempt = _Attempt(token, now, ticket);
      _pending[from] = attempt;
      final challenge = await secret.challenge();
      if (_pending[from] != attempt) return;
      attempt.challenge = challenge;
      attempt.reply = Uint8List.fromList([
        ..._prefix,
        _challenge,
        ...token,
        ...challenge.bytes,
      ]);
      _send(from, attempt.reply!);
    } else if (type == _proof &&
        current != null &&
        listEquals(current.token, token)) {
      if (current.proof != null) {
        if (current.reply != null && listEquals(data, current.proof)) {
          _send(from, current.reply!);
        }
        return;
      }
      final challenge = current.challenge;
      if (challenge == null) return;
      current.proof = data;
      current.reply = null;
      current.challenge = null;
      try {
        final (proof, link) = await challenge.verify(
          data.sublist(_handshakeHeader),
        );
        if (_pending[from] != current) {
          link.dispose();
          return;
        }
        _peers[from] = _Peer(link, now, current.ticket);
        current.reply = Uint8List.fromList([
          ..._prefix,
          _accept,
          ...token,
          ...proof,
        ]);
      } on Exception {
        current.reply = Uint8List.fromList([..._prefix, _reject, ...token]);
      }
      _send(from, current.reply!);
    }
  }

  Future<void> _join(
    String room,
    String password,
    String? ticket,
    Endpoint target,
    bool discover,
  ) async {
    final random = Random.secure();
    final token = List.generate(12, (_) => random.nextInt(256));
    final hello = Uint8List(_helloLength)
      ..setAll(0, [
        ..._prefix,
        ticket == null ? _hello : _ticketHello,
        ...token,
        if (ticket != null) ...ticket.codeUnits,
      ]);
    Failure? refused;
    final offers = <Endpoint, Uint8List>{};
    Endpoint? checking;
    Completer<Uint8List>? approval;
    _handshake = (from, type, data) {
      if ((!discover && from != target) ||
          from.$2 != target.$2 ||
          !listEquals(
            token,
            Uint8List.sublistView(data, 4, _handshakeHeader),
          )) {
        return;
      }
      if (type == _locked || type == _spent) {
        if (!discover) {
          refused = type == _locked ? Failure.locked : Failure.ticket;
        }
        return;
      }
      if (type == _challenge &&
          offers.length < 4 &&
          data.length > _handshakeHeader + 32) {
        offers.putIfAbsent(from, () => data.sublist(_handshakeHeader));
      } else if (from == checking &&
          approval != null &&
          !approval.isCompleted &&
          (type == _reject || type == _accept)) {
        approval.complete(data.sublist(_handshakeHeader));
      }
    };
    final tried = <Endpoint>{};
    var failure = ticket == null ? Failure.timeout : Failure.ticket;
    for (var retry = 0; retry < 10; retry++) {
      if (_closed) throw Failure.closed;
      if (refused != null && offers.isEmpty) throw refused!;
      if (offers.length == tried.length) {
        if (tried.isNotEmpty && (!discover || retry >= 3)) break;
        _send(target, hello);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        continue;
      }
      final from = offers.keys.firstWhere((x) => !tried.contains(x));
      tried.add(from);
      try {
        final user = await GuestProof.answer(room, password, offers[from]!);
        if (_closed) throw Failure.closed;
        checking = from;
        final approved = approval = Completer<Uint8List>();
        final proof = Uint8List.fromList([
          ..._prefix,
          _proof,
          ...token,
          ...user.bytes,
        ]);
        for (var n = 0; n < 6 && !approved.isCompleted; n++) {
          if (_closed) throw Failure.closed;
          _send(from, proof);
          await approved.future.timeout(
            const Duration(milliseconds: 500),
            onTimeout: () => Uint8List(0),
          );
        }
        if (!approved.isCompleted) continue;
        final link = await user.verify(await approved.future);
        if (_closed) {
          link.dispose();
          throw Failure.closed;
        }
        _peers[from] = _Peer(link, _clock.elapsedMilliseconds);
        _handshake = null;
        break;
      } on Exception {
        failure = ticket == null ? Failure.password : Failure.ticket;
      }
    }
    if (_peers.isEmpty) throw failure;
    final done = _joined = Completer<void>();
    final timer = Timer.periodic(
      const Duration(milliseconds: 400),
      (_) => _announce(),
    );
    _announce();
    try {
      await done.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw Failure.timeout,
      );
    } finally {
      timer.cancel();
      _joined = null;
    }
  }

  // The guest always talks to the original host. A NAT change can give
  // that same guest a different source port or address. Verify both session
  // ownership and the return path before moving an existing peer.
  void _recover(Endpoint from, Uint8List box) {
    if (_peers.containsKey(from) ||
        _pending.containsKey(from) ||
        ++_pathChecks > 32) {
      return;
    }
    final now = _clock.elapsedMilliseconds;
    for (final entry in _peers.entries) {
      final peer = entry.value;
      if (peer.member == null ||
          now - peer.lastSeen < _gap ||
          now - peer.lastSeen >= _expiry) {
        continue;
      }
      final opened = peer.link.open(box);
      if (opened == null) continue;
      final (seq, data) = opened;
      if (seq <= peer.lastControl) return;
      if (data.first == _probe) {
        final rng = Random.secure();
        final challenge = Uint8List.fromList(
          List.generate(16, (_) => rng.nextInt(256)),
        );
        peer
          ..challenge = challenge
          ..challengedAt = now
          ..candidate = from
          ..lastControl = seq;
        _writeRecord(peer, from, [_verifyPath, ...challenge]);
      } else if (data.first == _confirmPath &&
          peer.candidate == from &&
          now - peer.challengedAt < 5000 &&
          listEquals(peer.challenge, data.sublist(1))) {
        peer
          ..candidate = null
          ..challenge = null
          ..lastControl = seq
          ..lastSeen = now;
        _pending.remove(entry.key);
        _peers.remove(entry.key);
        _peers[from] = peer;
        unstable.remove(peer.member!.id);
        _publish();
      }
      return;
    }
  }

  void _receive(Endpoint from, Uint8List box) {
    final peer = _peers[from];
    if (peer == null) return;
    final now = _clock.elapsedMilliseconds;
    if (now - peer.lastRefill >= 1000) {
      peer.lastRefill = now;
      peer.frames = 0;
    }
    if (++peer.frames > (host ? 100 : 600)) return;
    final opened = peer.link.open(box);
    if (opened == null) return;
    final (seq, data) = opened;
    if (now - peer.lastSeen >= _expiry) return;
    peer.quality.received(seq);
    if (host && data.first == _preferences) {
      if (peer.member == null ||
          seq <= peer.lastPreferences ||
          data.length < 2 ||
          data.length > 2 * capacity ||
          data.length.isOdd ||
          data[1] > 3) {
        return;
      }
      final mask = ByteData.sublistView(data);
      final ignored = <int>{
        for (var i = 2; i < data.length; i += 2) mask.getUint16(i),
      };
      if (ignored.any((id) => !members.any((m) => m.id == id))) return;
      final hadListeners = hasListeners, wasLimited = constrained;
      peer
        ..preferencesAt = now
        ..lastPreferences = seq
        ..ignored = ignored
        ..paused = (data[1] & 1) != 0
        ..requestedLow = (data[1] & 2) != 0;
      if (hadListeners != hasListeners || wasLimited != constrained) {
        _onChanged();
      }
      return;
    }
    if (data.first == _audio) {
      if (reconnecting || (host && unstable.contains(peer.member?.id))) return;
      if (data.length < 8 || data.length > 263) return;
      final header = ByteData.sublistView(data);
      final sender = host ? peer.member?.id : header.getUint16(1);
      if (sender == null ||
          sender == myId ||
          !members.any((m) => m.id == sender && !m.muted)) {
        return;
      }
      if (host) {
        header.setUint16(1, sender);
        _broadcast(data, except: from);
      }
      if (!_paused && !_ignored.contains(sender)) {
        _onFrame(sender, header.getUint32(3), Uint8List.sublistView(data, 7));
      }
      return;
    }
    if (seq <= peer.lastControl) return;
    peer.lastControl = seq;
    if (!host &&
        data.first == _verifyPath &&
        data.length == 17 &&
        reconnecting) {
      _writeRecord(peer, from, [_confirmPath, ...data.skip(1)], type: _path);
    } else if (data.first == _leave) {
      if (host) {
        _drop(from);
        _publish();
      } else {
        _end(Failure.closed);
      }
    } else if (host &&
        data.first == _status &&
        data.length >= 3 &&
        data.length <= 66) {
      if (peer.member == null && members.length >= capacity) {
        _encrypted(from, [_full]);
        return;
      }
      final name = utf8.decode(data.sublist(2), allowMalformed: true);
      if (!validLabel(name)) return;
      if (peer.member == null && peer.ticket != null) {
        if (!_redeem(peer.ticket!)) {
          _encrypted(from, [_noTicket]);
          return;
        }
        peer.ticket = null;
      }
      final old = peer.member;
      peer.member = (
        id: old?.id ?? _allocateId(),
        name: old?.name ?? name,
        muted: data[1] != 0,
      );
      peer
        ..lastSeen = now
        ..candidate = null
        ..challenge = null;
      if (unstable.remove(peer.member!.id) || old != peer.member) {
        _publish();
      } else {
        _sendRoster(from);
      }
    } else if (!host && data.first == _roster) {
      _readRoster(data, peer);
    } else if (!host && data.first == _noTicket) {
      _end(Failure.ticket);
    } else if (!host && data.first == _full) {
      _end(Failure.full);
    }
  }

  int _allocateId() {
    while (members.any((m) => m.id == _nextId)) {
      _nextId = _nextId % 65535 + 1;
    }
    final id = _nextId;
    _nextId = _nextId % 65535 + 1;
    return id;
  }

  void _publish() {
    members = [
      (id: 0, name: name, muted: muted),
      for (final peer in _peers.values)
        if (peer.member != null) peer.member!,
    ];
    members.sort((a, b) => a.id.compareTo(b.id));
    for (final from in _peers.keys) {
      _sendRoster(from);
    }
    _onChanged();
  }

  void _sendRoster(Endpoint to) {
    final own = _peers[to]?.member;
    if (own == null) return;
    final data = BytesBuilder()..add([_roster, own.id >> 8, own.id & 255]);
    for (final m in members) {
      final label = utf8.encode(m.name);
      data
        ..add([
          m.id >> 8,
          m.id & 255,
          (m.muted ? 1 : 0) |
              (unstable.contains(m.id) ? 2 : 0) |
              (m.id == own.id && _peers[to]!.quality.limited ? 4 : 0),
          label.length,
        ])
        ..add(label);
    }
    _encrypted(to, data.takeBytes());
  }

  void _readRoster(Uint8List data, _Peer peer) {
    final issues = <int>{};
    bool remoteLimited = false;
    if (data.length < 3) return;
    final header = ByteData.sublistView(data);
    final own = header.getUint16(1);
    final next = <Member>[];
    var pos = 3;
    while (pos < data.length) {
      if (next.length >= capacity || pos + 4 > data.length) return;
      final id = header.getUint16(pos);
      final end = pos + 4 + data[pos + 3];
      if (end > data.length || next.any((m) => m.id == id)) return;
      final name = utf8.decode(
        data.sublist(pos + 4, end),
        allowMalformed: true,
      );
      if (!validLabel(name)) return;
      if ((data[pos + 2] & 2) != 0) issues.add(id);
      if (id == own) remoteLimited = (data[pos + 2] & 4) != 0;
      next.add((id: id, name: name, muted: (data[pos + 2] & 1) != 0));
      pos = end;
    }
    if (own == 0 ||
        next.isEmpty ||
        next.first.id != 0 ||
        !next.any((m) => m.id == own)) {
      return;
    }
    if (myId != 0 && own != myId) return;
    peer.lastSeen = _clock.elapsedMilliseconds;
    myId = own;
    if (!listEquals(next, members) ||
        !setEquals(unstable, issues) ||
        remoteLimited != _remoteLimited) {
      _remoteLimited = remoteLimited;
      _ignored.removeWhere((id) => !next.any((m) => m.id == id));
      unstable = issues;
      members = next;
      _onChanged();
    }
    if (_joined?.isCompleted == false) _joined!.complete();
  }

  void sendVoice(int index, Uint8List opus) {
    if (reconnecting ||
        muted ||
        members.length < 2 ||
        opus.isEmpty ||
        opus.length > 256) {
      return;
    }
    final data = Uint8List(7 + opus.length)
      ..[0] = _audio
      ..setAll(7, opus);
    ByteData.sublistView(data)
      ..setUint16(1, myId)
      ..setUint32(3, index);
    _broadcast(data);
  }

  void _broadcast(List<int> data, {Endpoint? except}) {
    final sender = host && data.first == _audio
        ? (data[1] << 8) | data[2]
        : null;
    for (final entry in _peers.entries) {
      if (sender != null &&
          (unstable.contains(entry.value.member?.id) ||
              entry.value.paused ||
              entry.value.ignored.contains(sender))) {
        continue;
      }
      if (entry.key != except && (!host || entry.value.member != null)) {
        _encrypted(entry.key, data);
      }
    }
  }

  void setMuted(bool value) {
    if (muted == value) return;
    muted = value;
    if (host) {
      _publish();
    } else {
      _announce();
    }
  }

  void _announce() =>
      _broadcast([_status, muted ? 1 : 0, ...utf8.encode(name)]);
  void _drop(Endpoint from) {
    _pending.remove(from);
    final peer = _peers.remove(from);
    final id = peer?.member?.id;
    if (id != null) {
      unstable.remove(id);
      _ignored.remove(id);
      for (final other in _peers.values) {
        other.ignored.remove(id);
      }
    }
    peer?.link.dispose();
  }

  void _tick() {
    final now = _clock.elapsedMilliseconds;
    _pending.removeWhere((_, a) => now - a.since > 15000);
    _pathChecks = 0;
    _expireTickets();
    if (host) {
      bool changed = false;
      for (final key in _peers.keys.toList()) {
        final peer = _peers[key]!;
        final elapsed = now - peer.lastSeen;
        if (peer.member != null && peer.quality.sample(elapsed)) changed = true;
        // Preferences are a short lease. A lost unmute must self-heal.
        if (now - peer.preferencesAt >= 9000 &&
            (peer.paused || peer.ignored.isNotEmpty || peer.requestedLow)) {
          peer.paused = peer.requestedLow = false;
          peer.ignored.clear();
          changed = true;
        }
        if (elapsed >= (peer.member == null ? 10000 : _expiry)) {
          _drop(key);
          changed = true;
        } else if (elapsed >= _gap &&
            peer.member != null &&
            unstable.add(peer.member!.id)) {
          changed = true;
        }
      }
      if (changed) _publish();
    } else {
      final entry = _peers.entries.single;
      final elapsed = now - entry.value.lastSeen;
      if (elapsed >= _expiry) {
        _end(Failure.timeout);
        return;
      }
      final adjusted = entry.value.quality.sample(elapsed);
      if (adjusted) _onChanged();
      if (elapsed >= _gap) {
        if (unstable.add(0)) _onChanged();
        _writeRecord(entry.value, entry.key, [
          _probe,
          ...List.filled(16, 0),
        ], type: _path);
      }
      _announce();
      _sendPreferences(repeat: !adjusted);
    }
  }

  void _end(Failure reason) {
    if (_joined?.isCompleted == false) {
      _joined!.completeError(reason);
    } else {
      _onEnd(reason);
    }
    close();
  }

  void close() {
    if (_closed) return;
    for (var i = 0; i < 3; i++) {
      _broadcast([_leave]);
    }
    _closed = true;
    if (_joined?.isCompleted == false) _joined!.completeError(Failure.closed);
    _timer?.cancel();
    _handshake = null;
    for (final socket in _sockets.values) {
      socket.close();
    }
    for (final peer in _peers.values) {
      peer.link.dispose();
    }
    _revokeAll();
    _secret?.dispose();
    _secret = null;
    _peers.clear();
    _pending.clear();
    unstable.clear();
    members = const [];
  }
}
