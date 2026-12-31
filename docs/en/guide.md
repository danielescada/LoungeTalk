# Using LoungeTalk

[Home](../../README.en.md) · [Português](../pt-BR/uso.md)

Encrypted invites require [v0.0.7](build.md) or later on both devices. This version also reads older QR codes and text invites.

## Install

Download the file for your device from the [0.0.6 release page](https://github.com/danielescada/LoungeTalk/releases/tag/v0.0.6).

- **Linux x86_64** — allow the AppImage to run as a program in its file properties, then open it. If FUSE cannot mount it, open a terminal in the download folder and run `./LoungeTalk-0.0.6-Linux-x86_64.AppImage --appimage-extract-and-run`.
- **Android 7 or later** — open the universal APK. This release uses the same signing key as the previous public release. You may need to uninstall development builds signed with a different key.

To check a download, compare its SHA-256 hash with the entry in `SHA256SUMS.txt` on the release page. You can also [build from source](build.md).

## Host a room

1. Select **Create Lounge**. Enter a room name and password or use the dice buttons. A nickname is optional.
2. Keep the password somewhere safe before opening the room. **Copy password** appears when you use the generator. You cannot retrieve the password from inside the room.
3. Select **Open Lounge**, then **Invite**. The QR code and copied text contain the same encrypted invite. Use a strong, unique password and send it separately.

| Where are the guests? | Option | What to share |
| --- | --- | --- |
| Same network with discovery enabled | **Local, no IP** | The room name or local invite. |
| Another network, iPhone or iPad | **With IP** | An invite containing a host address the guests can reach. |
| Same Wi-Fi, discovery failed | **With IP** | An invite with the host's local IP, if the network allows devices to communicate. |

## One-time invites and room lock

Open **Invite**, choose an address and enable **One-time invite**. Share the QR or the complete text privately, including the part after `#`. Anyone with a copy can see the destination. Both formats grant the same single entry for up to ten minutes. The guest reviews the destination and joins without the shared password. Editing the destination or room name clears the credential.

Generate a new invite for each guest. Closing the dialog keeps issued invites valid. Up to eight can be outstanding. The padlock blocks new entries and revokes all unused one-time invites. Unlocking enables the original password again. Existing participants can reconnect while locked.

## Join

Select **Join**. Paste the invite in the room name field or select the QR scanner. Open a PNG or JPEG image, or use the camera on mobile. For a regular encrypted invite, enter the room password and select **Open invite**. If the password or invite is wrong, the app stops locally. Check both and try again.

One-time invites open immediately. Review the room and, for a direct invite, expand **IP address** to check the host and port. Only **Join Lounge** starts a connection. On a local network you can still enter a room name and password directly.

<img src="../screenshots/en/mobile.png" width="280" alt="Narrow room layout with microphone and volume controls">

## During a call

- **Mute** turns off your microphone. **Mute for me** and each person's volume slider affect only what you hear.
- Use the gear icon to select the microphone, output, volume, and voice quality. Start with **Balanced**. Try **Economy** on a poor connection. Headphones help prevent echo.
- On desktops with a system tray, closing the window keeps the call running. Without a tray, closing the window quits the app. Android shows a notification during background calls.
- **Leave** disconnects you. If you're hosting, **End Lounge** ends the call for everyone.

## Voice controls

Before joining, open settings and select **Test microphone**. Speak for two seconds to hear your voice locally using the selected devices and levels. The sample is discarded after playback.

While muted, hold the voice button to speak for up to 60 seconds per press. Release to mute again. The headphones button stops both playback and capture. Resuming playback leaves the microphone muted. The tray icon shows the call state.

On desktop, enable **Global shortcuts** in settings. Hold F8 to speak, use F9 to toggle your microphone and F10 to deafen. Registration lasts only for the call. On Wayland, confirm the bindings in the desktop portal. If registration fails, the app displays a notice and the shortcuts work in the foreground.

## Automatic quality

**Auto** switches the target for your voice between 16 and 24 kb/s as network conditions change. When you mute someone or pause playback, the app requests that the host stop sending those streams to you.

## Reconnecting

If the connection drops, leave the app open. It tries the same host for up to 30 seconds. Your previous microphone state applies when audio resumes. You can mute or leave while waiting. If the host closes the room or changes address, ask for a fresh invitation.

## Trouble connecting?

**On the same network**, check local network permissions and try the host's local IP. Guest Wi-Fi networks may isolate devices.

**Over the internet**, the host needs inbound UDP on port 42850. Use a reachable global IPv6 address or a public IPv4 address with port forwarding where needed. The private address shown by the app usually works only on the local network. LoungeTalk does not contact an external service to find your public IP or change your router settings.

If your ISP uses carrier-grade NAT and you have no reachable address, ask another participant to host. Generate a new invite if your IP changes.

[Security and privacy](../../SECURITY.md#security-and-privacy) · [Networking and audio](architecture.md)
