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

/// A local invitation never contains a host address. "local" is a reserved
/// token handled here, not a host name to look up. Neither form includes the shared password.
class Invite {
  const Invite(this.room, [this.destination, this.ticket]);
  final Ticket? ticket;
  final String room;
  final Destination? destination;
  String get text => ticket == null ? _base : '$_base#${ticket!.fragment}';
  String get _base =>
      destination?.invite(room) ??
      'lounge://local/${Uri.encodeComponent(room)}';

  static Invite parse(String value) {
    final raw = value.trim();
    if (raw.length > maxInviteLength) throw const FormatException();
    final split = raw.split('#');
    if (split.length > 2) throw const FormatException();
    final ticket = split.length == 2 ? Ticket.parse(split.last) : null;
    final (room, authority) = splitInvite(split.first);
    return Invite(
      room,
      authority == 'local' ? null : Destination.parse(authority),
      ticket,
    );
  }
}
