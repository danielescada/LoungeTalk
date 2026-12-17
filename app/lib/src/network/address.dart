// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:convert';
import 'dart:io';

const loungePort = 42850;
const capacity = 8;

bool validLabel(String value, {int bytes = 64}) =>
    value.trim().isNotEmpty &&
    utf8.encode(value).length <= bytes &&
    !RegExp(r'[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]').hasMatch(value);

// A room also has to round-trip as a single URI path segment.
bool validRoom(String value) =>
    value != '.' &&
    value != '..' &&
    value == value.trim() &&
    !looksLikeInvite(value) &&
    validLabel(value, bytes: 96);

// Never interpret a broken invitation or a foreign URL as a LAN room name.
final _scheme = RegExp(
  r'^(?:lounge:|[a-z][a-z0-9+.\-]*://)',
  caseSensitive: false,
);
bool looksLikeInvite(String value) => _scheme.hasMatch(value);

const maxInviteLength = 450;
final _invite = RegExp(r'^lounge://([^/?#@\\\s]+)/([^/?#\\]+)$');

/// Split the original authority before any URI normalization. Uri.parse can
/// silently remove a port of zero, turn an empty port into the default port,
/// or fix a broken percent escape. An invitation must do none of these.
(String, String) splitInvite(String value) {
  final raw = value.trim();
  if (raw.length > maxInviteLength) throw const FormatException();
  final match = _invite.firstMatch(raw);
  if (match == null) throw const FormatException();
  final authority = match[1]!;
  final String room;
  try {
    room = Uri.decodeComponent(match[2]!);
  } on ArgumentError {
    throw const FormatException();
  }
  if (!validRoom(room)) throw const FormatException();
  return (room, authority);
}

/// Numeric addresses only. A pasted invitation cannot cause an external DNS
/// lookup. An empty address means anonymous discovery on the local network.
class Destination {
  const Destination(this.ip, [this.port = loungePort]);
  final InternetAddress ip;
  final int port;
  String get address => ip.type == InternetAddressType.IPv6
      ? '[${ip.address}]:$port'
      : '${ip.address}:$port';
  String invite(String room) =>
      'lounge://$address/${Uri.encodeComponent(room)}';

  static final _endpoint = RegExp(
    r'^(?:\[([0-9a-fA-F:.]+)\]|([0-9.]+))(?::([0-9]{1,5}))?$',
  );

  static Destination parse(String value) {
    final raw = value.trim();
    final match = _endpoint.firstMatch(raw);
    // A bare IPv6 literal has no port. Only [IPv6]:port specifies one.
    final literal = match == null ? raw : (match[1] ?? match[2]!);
    if (literal.contains('%')) throw const FormatException();
    final ip = InternetAddress.tryParse(literal);
    if (ip == null ||
        (match?[2] == null) != (ip.type == InternetAddressType.IPv6)) {
      throw const FormatException();
    }
    final port = match?[3];
    return _validate(ip, port == null ? loungePort : int.parse(port));
  }

  static Destination _validate(InternetAddress ip, int port) {
    // Normalize IPv4-mapped IPv6 addresses before checking the destination.
    final bytes = ip.rawAddress;
    if (bytes.length == 16 &&
        bytes[10] == 255 &&
        bytes[11] == 255 &&
        bytes.take(10).every((b) => b == 0)) {
      ip = InternetAddress.fromRawAddress(bytes.sublist(12));
    }
    if (port < 1 ||
        port > 65535 ||
        ip.isMulticast ||
        ip == InternetAddress('255.255.255.255') ||
        ip == InternetAddress.anyIPv4 ||
        ip == InternetAddress.anyIPv6) {
      throw const FormatException();
    }
    return Destination(ip, port);
  }

  static (String, Destination) parseInvite(String value) {
    final (room, authority) = splitInvite(value);
    return (room, parse(authority));
  }

  static Future<List<Destination>> local() async {
    final interfaces = await NetworkInterface.list();
    return [
      for (final adapter in interfaces)
        for (final ip in adapter.addresses)
          if (!ip.isLoopback && !ip.isLinkLocal) Destination(ip),
    ];
  }
}
