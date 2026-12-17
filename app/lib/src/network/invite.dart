// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:math';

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

/// A local invitation never contains a host address. "local" is a reserved
/// token handled here, not a host name to look up. Neither form has a password.
class Invite {
  const Invite(this.room, [this.destination]);
  final String room;
  final Destination? destination;
  String get text =>
      destination?.invite(room) ??
      'lounge://local/${Uri.encodeComponent(room)}';

  static Invite parse(String value) {
    final (room, authority) = splitInvite(value);
    return Invite(
      room,
      authority == 'local' ? null : Destination.parse(authority),
    );
  }
}
