# LoungeTalk

[Português](README.md) · **English**

Talk with **up to eight people** while you play, study, or browse. One person hosts the voice room on their own device. Nobody needs an account. When the host closes the room, the call ends for everyone.

**[Download v0.0.7](https://github.com/danielescada/LoungeTalk/releases/tag/v0.0.7)** · [Linux x86_64 (AppImage)](https://github.com/danielescada/LoungeTalk/releases/download/v0.0.7/LoungeTalk-0.0.7-Linux-x86_64.AppImage) · [Android (APK)](https://github.com/danielescada/LoungeTalk/releases/download/v0.0.7/LoungeTalk-0.0.7-Android-universal.apk)

<picture>
  <source media="(max-width: 600px)" srcset="docs/screenshots/en/mobile.png">
  <img src="docs/screenshots/en/room.png" alt="Game night lounge with four participants, one muted microphone and individual volume controls" width="820">
</picture>

## Start talking

1. Choose **Create Lounge** and enter a name and password. Each dice button generates 32 random letters and digits. Save the password and select **Open Lounge**.
2. Select **Invite**. Choose **Local, no IP** on the same network or **With IP** over the internet. Show the QR code or copy the text. Send the password separately or create a **one-time invite** valid for ten minutes.
3. Guests select **Join** and scan the QR code or paste the invite. With a regular encrypted invite, enter the password and select **Open invite**. Review the room, then select **Join Lounge**.

Encrypted invitations require [v0.0.7](docs/en/build.md) or later. One-time invites open without a password. Anyone with a copy can see the destination, so share them privately.

| Create a room | Invite friends |
| --- | --- |
| ![Room name, password and nickname fields](docs/screenshots/en/start.png) | ![Local QR code and copy invite button](docs/screenshots/en/invite.png) |

Adjust each voice or deafen. While muted, hold the voice button to speak. The host can lock the room. If your connection drops, the app tries to reconnect for up to 30 seconds.

Choose from three fixed voice quality settings and **Auto**, seven languages, and light, dark or OLED themes. On desktop, use the system tray and optional F8, F9 and F10 shortcuts.

## Privacy

Each guest connects directly to the host over an encrypted channel. The host hears the audio and forwards it to the other guests. Both sides can see the IP address used for the connection. For internet calls, the host must be reachable on **UDP port 42850**.

LoungeTalk does not record calls, keep a history, or send telemetry. Use a unique password and invite people you trust. The protocol has not been independently audited.

[User guide](docs/en/guide.md) · [Security](SECURITY.md#security-and-privacy) · [Build instructions](docs/en/build.md) · [Architecture](docs/en/architecture.md) · [AGPLv3](LICENSE)
