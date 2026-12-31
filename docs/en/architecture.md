# How LoungeTalk works

[Home](../../README.en.md) · [Português](../pt-BR/arquitetura.md)

## One host per call

Every guest sends one encrypted audio stream to the host. The host decrypts each packet and encrypts a copy for every other guest. There is no second audio encoding step. The host's upload grows as more people join or talk at once. The limit is eight participants including the host.

Each call uses a separate Dart isolate for networking and audio. When the host leaves, the room closes. No other device takes over.

| Component | Source |
| --- | --- |
| Interface and translations | [UI](../../app/lib/src/ui/), [strings](../../app/lib/src/strings.dart) |
| Call lifecycle | [Session](../../app/lib/src/session.dart), [desktop tray](../../app/lib/src/desktop.dart) |
| Invitations | [Parser](../../app/lib/src/network/invite.dart), [QR](../../app/lib/src/ui/qr.dart), [reader](../../app/lib/src/ui/reader.dart) |
| UDP and authentication | [Lounge](../../app/lib/src/network/lounge.dart), [cryptography](../../app/lib/src/network/secure.dart) |
| Voice | [Audio engine](../../app/lib/src/audio/voice.dart), [native bridge](../../app/native/audio.c) |

## Finding and joining a room

The QR code encodes exactly the copied text. Camera, image import and paste all use `InviteInput.parse`. A regular invite opens locally after **Open invite**. One-time invites open locally on receipt. Both require a separate **Join Lounge** action before any network traffic. Older numeric and local links are still accepted.

A local invite carries the room name. The client sends a generic IPv4 broadcast and checks replies against the room credentials. A direct invite carries a numeric address and port. The client only accepts replies from that destination. A timeout never switches to local discovery.

The host listens on UDP port 42850. The room name and password authenticate the session using SRP-6a. Each direction uses a separate key for ChaCha20-Poly1305. Control and audio packets carry sequence numbers to reject replays. See [security and privacy](../../SECURITY.md#security-and-privacy) for the trust model.

<details>
<summary>Authentication and packet protection</summary>

- The implementation uses [dsrp](https://pub.dev/packages/dsrp), SHA-256 and the fixed 3072-bit group from [RFC 5054](https://www.rfc-editor.org/rfc/rfc5054#appendix-A). The room name is part of the authentication identity.
- Argon2id uses 19,456 KiB, two iterations, parallelism one and a fresh 32-byte salt for each room. The password is never sent over UDP.
- HKDF-SHA-256 derives keys for each direction. The [cryptography](https://pub.dev/packages/cryptography) package provides ChaCha20-Poly1305. Each receiver checks authentication before updating its 63-packet replay window.
- The host identifies a sender by its authenticated channel. Packet size, admission attempts and audio queues are bounded. These limits cannot prevent network saturation.

</details>

## Encrypted invitations (0.0.7)

The payload is UTF-8 with newline-separated fields. The first field is `local` or a numeric address with port. The second is the room name. Only one-time invites have a third field, the admission credential. Each field excludes newlines. Encoding uses unpadded base64url. Links are limited to 450 characters.

- `lounge://p1/` precedes the encoded salt and encrypted payload. The host derives a 32-byte key once per room from the UTF-8 password and an independent random 16-byte salt using Argon2id (19 MiB, two passes, one lane). The prefix is Argon2 associated data. Derivation runs on a separate isolate. The session destroys its key on exit.
- `lounge://t1/` precedes the encoded encrypted payload. The fragment after `#` carries an independent random 32-byte key. Keeping the entire link grants access to the destination even after the host has revoked admission.

Both use XChaCha20-Poly1305 with the exact prefix as associated data. The encrypted payload consists of a fresh 24-byte nonce, ciphertext and a 16-byte tag. Parsing validates the authenticated fields before accepting a destination. Invalid envelopes never trigger discovery. The UDP protocol is unchanged. See the [interoperability and QR tests](../../app/test/invite_test.dart).

## Admission (0.0.5)

The single-use credential contains a public selector and a random 32-character secret. Only the selector appears in discovery padding. The guest uses the secret for the normal SRP exchange with a separate verifier. The host derives it outside the audio worker. The first authenticated status with a free slot consumes the verifier before assignment of a member ID, without an asynchronous gap. The deadline is rechecked at admission. Locking discards outstanding verifiers and incomplete handshakes. The shared room verifier stays in memory until the host closes the room.

## Short outages (0.0.4)

The peers check authenticated control messages every two seconds. A gap of at least five seconds marks the connection as unstable. The guest retries the original host for up to 30 seconds while suppressing outgoing voice. A new UDP source must authenticate a path request and answer an encrypted random challenge within five seconds. The existing session keeps its keys, sequence counters, replay window and participant ID. Explicit departure closes it immediately. No stored password or new room discovery is involved.

## Audio and bandwidth

The native bridge supplies mono audio at 24 kHz in 20 ms frames. Opus uses variable bitrate and discontinuous transmission to reduce traffic during silence. Each listener controls their own mix. Muting the microphone stops capture. Muting someone releases the local decoder and requests that the host stop sending that stream to you. The request is encrypted, renewed every two seconds and expires after nine seconds without an update. Local filtering works with older hosts.

**Auto** starts at 24 kb/s. Three or more missing packets in a two-second interval of at least 20 packets and an estimated loss of 5% or more, or a control gap of 3.5 seconds, lower the target to 16 kb/s. Five stable intervals restore the original target. The host reports guest uplink loss in the encrypted roster. Each speaker encodes only once.

The receive queue reuses six slots per speaker and adjusts initial buffering between one and three frames. The encoder is released when its owner is alone. Tray mode suppresses speaker indicators and allows the audio timer to sleep when idle. Stale samples are discarded before encoding resumes. Eight consecutive frames below about −78 dBFS trigger a native encoding skip until the next signal. Ordinary background noise still goes through Opus.

The [bandwidth test](../../app/test/bandwidth_test.dart) measured one stream on Linux x86_64 with synthetic noise followed by silence. Numbers are in kb/s and include IPv4 and UDP overhead.

| Setting | Opus target | Noise | Silence |
| --- | ---: | ---: | ---: |
| Economy | 16 | 37.37 | 0.53 |
| Balanced | 24 | 43.00 | 0.59 |
| High | 40 | 58.41 | 0.72 |

Real calls vary with speech, network conditions, and the number of active speakers. The measurements exclude control traffic, link-layer headers, and VPN overhead.

To repeat the measurement from `app/`, run `flutter test --no-pub --dart-define=MEASURE=true test/bandwidth_test.dart`.
