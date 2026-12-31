// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import 'address.dart';

const _alphabet =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
final _random = Random.secure();

/// Rejection sampling keeps all eligible 32-character strings equally likely.
String rollCredential() {
  while (true) {
    final value = List.generate(
      32,
      (_) => _alphabet[_random.nextInt(_alphabet.length)],
    ).join();
    if (value.contains(RegExp('[a-z]')) &&
        value.contains(RegExp('[A-Z]')) &&
        value.contains(RegExp('[0-9]'))) {
      return value;
    }
  }
}

/// A bearer credential. Only the public selector goes in a discovery packet.
/// Never print this object or include its secret in a diagnostic message.
class Ticket {
  const Ticket._(this.id, this.secret);
  factory Ticket.generate() =>
      Ticket._(rollCredential().substring(0, 16), rollCredential());
  final String id, secret;
  static final _pattern = RegExp(
    r'^once=([a-zA-Z0-9]{16})\.([a-zA-Z0-9]{32})$',
  );
  factory Ticket.parse(String fragment) {
    final match = _pattern.firstMatch(fragment);
    if (match == null) throw const FormatException();
    return Ticket._(match[1]!, match[2]!);
  }
  String get fragment => 'once=$id.$secret';
}

const _passwordPrefix = 'lounge://p1/';
const _ticketPrefix = 'lounge://t1/';
const _saltLength = 16;
const _cipher = DartXchacha20.poly1305Aead();

String _encode(List<int> data) => base64Url.encode(data).replaceAll('=', '');

Uint8List _decode(String value) {
  // Reject noncanonical padding, percent escapes and alternate alphabets.
  if (value.isEmpty || value.contains('%')) throw const FormatException();
  final bytes = base64Url.decode(base64Url.normalize(value));
  if (_encode(bytes) != value) throw const FormatException();
  return bytes;
}

/// A dedicated key per hosted session, independent of SRP. Changing the
/// address never runs a password KDF on the UI or audio thread.
class InviteKey {
  InviteKey._(this._salt, this._key);
  final Uint8List _salt;
  final SecretKeyData _key;

  static Future<InviteKey> create(String password) {
    final salt = Uint8List.fromList(
      List.generate(_saltLength, (_) => _random.nextInt(256)),
    );
    return _derive(password, salt);
  }

  static Future<InviteKey> _derive(String password, Uint8List salt) {
    if (password.trim().length < 8 || password.length > 128) {
      throw const FormatException();
    }
    return Isolate.run(() async {
      const kdf = DartArgon2id(
        parallelism: 1,
        memory: 19456,
        iterations: 2,
        hashLength: 32,
      );
      final input = SecretKeyData(
        utf8.encode(password),
        overwriteWhenDestroyed: true,
      );
      try {
        final key = await kdf.deriveKey(
          secretKey: input,
          nonce: salt,
          associatedData: _passwordPrefix.codeUnits,
        );
        return InviteKey._(salt, (await key.extract()).copy());
      } finally {
        input.destroy();
      }
    });
  }

  String seal(Invite invite) {
    if (!validRoom(invite.room)) throw const FormatException();
    final ticket = invite.ticket;
    final payload = utf8.encode(
      [
        invite.destination?.address ?? 'local',
        invite.room,
        if (ticket != null) ticket.fragment,
      ].join('\n'),
    );
    // A ticket works without the password via an independent random key
    // in its fragment. Never put the room's invite key in a link.
    final bearer = ticket == null ? null : SecretKeyData.random(length: 32);
    final prefix = bearer == null ? _passwordPrefix : _ticketPrefix;
    try {
      final box = _cipher.encryptSync(
        payload,
        secretKey: bearer ?? _key,
        nonce: _cipher.newNonce(),
        aad: prefix.codeUnits,
      );
      final packed = box.concatenation();
      return bearer == null
          ? '$prefix${_encode([..._salt, ...packed])}'
          : '$prefix${_encode(packed)}#${_encode(bearer.bytes)}';
    } finally {
      payload.fillRange(0, payload.length, 0);
      bearer?.destroy();
    }
  }

  void dispose() => _key.destroy();
}

/// Scanning, importing and pasting all enter here. Parsing never contacts
/// a host, requests permissions or runs a password KDF.
sealed class InviteInput {
  const InviteInput();

  static InviteInput parse(String value) {
    final raw = value.trim();
    if (raw.length > maxInviteLength) throw const FormatException();
    if (raw.startsWith(_passwordPrefix)) {
      final bytes = _decode(raw.substring(_passwordPrefix.length));
      if (bytes.length <= _saltLength) throw const FormatException();
      return LockedInvite._(
        bytes.sublist(0, _saltLength),
        _box(bytes.sublist(_saltLength)),
      );
    }
    if (raw.startsWith(_ticketPrefix)) {
      final parts = raw.substring(_ticketPrefix.length).split('#');
      if (parts.length != 2) throw const FormatException();
      final box = _box(_decode(parts.first));
      final bytes = _decode(parts.last);
      if (bytes.length != _cipher.secretKeyLength) {
        throw const FormatException();
      }
      final key = SecretKeyData(bytes, overwriteWhenDestroyed: true);
      try {
        return _open(box, key, _ticketPrefix);
      } finally {
        key.destroy();
      }
    }

    // Read-only compatibility for explicit numeric/local pre-0.0.7 links.
    final split = raw.split('#');
    if (split.length > 2) throw const FormatException();
    final ticket = split.length == 2 ? Ticket.parse(split.last) : null;
    final (room, authority) = splitInvite(split.first);
    return Invite(room, _destination(authority), ticket);
  }

  static Destination? _destination(String authority) =>
      authority == 'local' ? null : Destination.parse(authority);

  static SecretBox _box(Uint8List bytes) {
    final macLength = _cipher.macAlgorithm.macLength;
    // Smallest valid plaintext is "local", newline and a one-byte room.
    if (bytes.length < _cipher.nonceLength + macLength + 7) {
      throw const FormatException();
    }
    return SecretBox.fromConcatenation(
      bytes,
      nonceLength: _cipher.nonceLength,
      macLength: macLength,
    );
  }

  static Invite _open(SecretBox box, SecretKeyData key, String prefix) {
    final List<int> plain;
    try {
      plain = _cipher.decryptSync(box, secretKey: key, aad: prefix.codeUnits);
    } on SecretBoxAuthenticationError {
      throw const FormatException();
    }
    try {
      // Newlines are forbidden in all three fields. Unlike URI escaping,
      // this stays within the QR limit even for a 96-byte Unicode label.
      final parts = utf8.decode(plain).split('\n');
      final once = prefix == _ticketPrefix;
      if (parts.length != (once ? 3 : 2) || !validRoom(parts[1])) {
        throw const FormatException();
      }
      return Invite._opened(
        parts[1],
        _destination(parts[0]),
        once ? Ticket.parse(parts[2]) : null,
      );
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }
}

final class LockedInvite extends InviteInput {
  const LockedInvite._(this._salt, this._box);
  final Uint8List _salt;
  final SecretBox _box;

  Future<Invite> unlock(String password) async {
    final key = await InviteKey._derive(password, _salt);
    try {
      return InviteInput._open(_box, key._key, _passwordPrefix);
    } finally {
      key.dispose();
    }
  }
}

final class Invite extends InviteInput {
  const Invite(this.room, [this.destination, this.ticket]) : encrypted = false;
  const Invite._opened(this.room, this.destination, this.ticket)
    : encrypted = true;
  final String room;
  final Destination? destination;
  final Ticket? ticket;
  final bool encrypted;
}
