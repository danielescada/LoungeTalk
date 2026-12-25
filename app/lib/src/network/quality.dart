// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:math';

/// Samples the authenticated sequence space, including controls. Silences
/// omitted before encryption never increment this sequence. Count packets
/// over a whole interval so ordinary reordering doesn't look like loss.
class LinkQuality {
  int _high = 0, _previous = 0, _received = 0, _cooldown = 0;
  bool get limited => _cooldown > 0;

  void received(int sequence) {
    if (sequence <= _previous) return;
    _received++;
    _high = max(_high, sequence);
  }

  /// Run once per two-second heartbeat. Report changes only. Allow a small
  /// number of delayed packets and require a stable period before upgrading.
  bool sample(int idleMs) {
    final was = limited;
    final expected = _high - _previous;
    final gaps = expected - _received;
    if (idleMs >= 3500 ||
        (expected >= 20 && gaps >= 3 && gaps * 20 >= expected)) {
      _cooldown = 5;
    } else if (_cooldown > 0) {
      _cooldown--;
    }
    _previous = _high;
    _received = 0;
    return was != limited;
  }
}
