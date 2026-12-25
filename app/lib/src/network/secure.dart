// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:dsrp/dsrp.dart';
import 'package:dsrp/util/bytes.dart' show generateRandomBytes;

// RFC 5054 Appendix A, 3072-bit group. Neither side accepts cryptographic
// parameters from the wire. Only the 32-byte salt, A, B and proofs cross it.
final _prime = BigInt.parse(
  'FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E08'
  '8A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B'
  '302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9'
  'A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE6'
  '49286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8'
  'FD24CF5F83655D23DCA3AD961C62F356208552BB9ED529077096966D'
  '670C354E4ABC9804F1746C08CA18217C32905E462E36CE3BE39E772C'
  '180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF695581718'
  '3995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D'
  '04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7D'
  'B3970F85A6E1E4C7ABF5AE8CDB0933D71E8C94E04A25619DCEE3D226'
  '1AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200C'
  'BBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFC'
  'E0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF',
  radix: 16,
);
final _generator = BigInt.from(5);
Kdf _kdf() =>
    createArgon2idKdf(parallelism: 1, memoryInKB: 19456, iterations: 2);
String _identity(String room) =>
    'LoungeTalk/1/${base64Url.encode(utf8.encode(room))}';

/// Host retains the verifier only for the lifetime of this room.
class RoomSecret {
  RoomSecret._(this._id, this._verifier);
  final String _id;
  final SaltedVerificationKey _verifier;

  static Future<RoomSecret> create(String room, String password) async {
    final id = _identity(room);
    return RoomSecret._(
      id,
      await User.createSaltedVerificationKey(
        userId: id,
        password: password,
        safePrime: _prime,
        generator: _generator,
        customKdf: _kdf(),
      ),
    );
  }

  Future<ChallengeState> challenge() async {
    final server = Server(
      userId: _id,
      salt: _verifier.salt,
      verifierKey: _verifier.key,
      safePrime: _prime,
      generator: _generator,
    );
    final offer = await server.createChallenge(
      ephemeralServerPrivateKeyBytes: generateRandomBytes(48),
    );
    return ChallengeState._(
      server,
      Uint8List.fromList([
        ...offer.verifierKeySalt,
        ...offer.ephemeralServerPublicKey,
      ]),
    );
  }

  void dispose() => _verifier.erase();
}

void _validatePublic(Uint8List value) {
  if (value.isEmpty ||
      value.length > 384 ||
      value.first == 0 ||
      value.toBigInt() >= _prime) {
    throw const FormatException('Invalid SRP public key');
  }
}

class ChallengeState {
  ChallengeState._(this._server, this.bytes);
  final Server _server;
  final Uint8List bytes;

  Future<(Uint8List, SecureLink)> verify(Uint8List reply) async {
    if (reply.length <= 32) throw const FormatException();
    final public = reply.sublist(32);
    _validatePublic(public);
    final proof = await _server.verifySession(
      userSessionKeyVerifier: reply.sublist(0, 32),
      ephemeralUserPublicKey: public,
    );
    return (proof, await SecureLink.derive(_server.sessionKey!, host: true));
  }
}

class GuestProof {
  GuestProof._(this._user, this.bytes);
  final User _user;
  final Uint8List bytes;

  static Future<GuestProof> answer(
    String room,
    String password,
    Uint8List offer,
  ) async {
    if (offer.length <= 32) throw const FormatException();
    final public = offer.sublist(32);
    _validatePublic(public);
    final challenge = Challenge.fromServer(
      generator: _generator,
      safePrime: _prime,
      ephemeralServerPublicKey: public,
      verifierKeySalt: offer.sublist(0, 32),
      hashFunctionChoice: HashFunctionChoice.sha256,
    );
    final user = await User.fromUserCredsAndChallenge(
      userId: _identity(room),
      password: password,
      challenge: challenge,
      customKdf: _kdf(),
      ephemeralUserPrivateKey: generateRandomBytes(48),
    );
    final proof = user.getUserSessionVerifiers();
    return GuestProof._(
      user,
      Uint8List.fromList([
        ...proof.sessionKeyVerifier,
        ...proof.ephemeralUserPublicKey,
      ]),
    );
  }

  Future<SecureLink> verify(Uint8List proof) async {
    await _user.verifySession(proof);
    return SecureLink.derive(_user.sessionKey, host: false);
  }
}

/// Each connection has fresh, independent directional keys. The sequence
/// number doubles as the unique nonce and is authenticated by the AEAD.
class SecureLink {
  SecureLink._(this._send, this._receive);
  final SecretKeyData _send, _receive;
  static const _aead = DartChacha20.poly1305Aead();
  int _out = 0, _highest = 0, _seen = 0;

  static Future<SecureLink> derive(
    Uint8List session, {
    required bool host,
  }) async {
    final master = SecretKeyData(session, overwriteWhenDestroyed: true);
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    Future<SecretKeyData> key(String direction) async {
      final derived = await hkdf.deriveKey(
        secretKey: master,
        info: utf8.encode('LoungeTalk/1/$direction'),
      );
      return (await derived.extract()).copy();
    }

    try {
      final up = await key('guest-to-host'), down = await key('host-to-guest');
      return host ? SecureLink._(down, up) : SecureLink._(up, down);
    } finally {
      master.destroy();
      session.fillRange(0, session.length, 0);
    }
  }

  // Reserve optional space for the transport header in the same allocation.
  Uint8List seal(List<int> plain, {int offset = 0}) {
    if (_out == 0x7fffffffffffffff) throw StateError('Nonce space exhausted');
    final nonce = ByteData(12)..setInt64(4, ++_out);
    final box = _aead.encryptSync(
      plain,
      secretKey: _send,
      nonce: nonce.buffer.asUint8List(),
    );
    final bytes = Uint8List(offset + 8 + plain.length + 16);
    bytes.setRange(offset, offset + 8, box.nonce, 4);
    bytes.setRange(offset + 8, offset + 8 + plain.length, box.cipherText);
    bytes.setRange(bytes.length - 16, bytes.length, box.mac.bytes);
    return bytes;
  }

  /// Permit modest UDP reordering. Advance the window only after verification.
  (int, Uint8List)? open(Uint8List bytes) {
    if (bytes.length < 25 || bytes.length > 1200) return null;
    final seq = ByteData.sublistView(bytes).getInt64(0);
    final delta = _highest - seq;
    if (seq <= 0 ||
        delta >= 63 ||
        (delta >= 0 && (_seen & (1 << delta)) != 0)) {
      return null;
    }
    final nonce = ByteData(12)..setInt64(4, seq);
    final box = SecretBox(
      Uint8List.sublistView(bytes, 8, bytes.length - 16),
      nonce: nonce.buffer.asUint8List(),
      mac: Mac(Uint8List.sublistView(bytes, bytes.length - 16)),
    );
    try {
      final data = _aead.decryptSync(box, secretKey: _receive);
      if (delta < 0) {
        _highest = seq;
        _seen = (_seen << -delta) | 1;
      } else {
        _seen |= 1 << delta;
      }
      return (seq, data is Uint8List ? data : Uint8List.fromList(data));
    } on SecretBoxAuthenticationError {
      return null;
    }
  }

  void dispose() {
    _send.destroy();
    _receive.destroy();
  }
}
