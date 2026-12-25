// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:io';

import 'package:desktop_tray/desktop_tray.dart';
import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

import 'session.dart';
import 'shortcuts.dart';
import 'strings.dart';

/// Keep the call accessible even when a Linux desktop has no tray host.
class Desktop with WindowListener, DesktopTrayListener {
  Desktop(this.session, this.language);
  final Session session;
  String language;
  final hidden = ValueNotifier(false);
  bool available = false;
  bool _quitting = false;
  (bool, bool, bool, bool, String)? _previous;
  late final keys = CallKeys(session);

  static bool get supported =>
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  Future<void> init() async {
    await windowManager.ensureInitialized();
    windowManager.addListener(this);
    await windowManager.setPreventClose(true);
    session.addListener(refresh);
    try {
      if (!await desktopTray.checkAvailable()) return;
      await desktopTray.setIcon('assets/tray.png');
      await desktopTray.setToolTip('LoungeTalk');
      desktopTray.addListener(this);
      await _menu();
      available = true;
    } catch (_) {
      available = false;
    }
  }

  void refresh() {
    unawaited(keys.refresh(language));
    if (!available || _quitting) return;
    unawaited(
      _menu().catchError((Object error) async {
        available = false;
        await restore();
      }),
    );
  }

  Future<void> _menu() async {
    final state = (
      session.active,
      session.muted,
      session.deaf,
      session.reconnecting,
      language,
    );
    if (_previous == state) return;
    _previous = state;
    final icon = !session.active
        ? 'tray'
        : session.reconnecting
        ? 'reconnecting'
        : session.deaf
        ? 'deaf'
        : session.muted
        ? 'muted'
        : 'mic';
    await desktopTray.setIcon('assets/$icon.png');
    if (_previous != state) return;
    String t(T key) => key.inLanguage(language);
    await desktopTray.setContextMenu(
      TrayMenu(
        items: [
          TrayMenuItem(key: 'show', label: t(T.restore)),
          if (session.active && !session.deaf)
            TrayMenuItem(
              key: 'mic',
              label: t(session.muted ? T.unmute : T.mute),
            ),
          if (session.active)
            TrayMenuItem(
              key: 'deaf',
              label: t(session.deaf ? T.undeafen : T.deafen),
            ),
          TrayMenuItem.separator(),
          TrayMenuItem(key: 'quit', label: t(T.quit)),
        ],
      ),
    );
  }

  Future<void> restore() async {
    session.setVisible(true);
    hidden.value = false;
    await windowManager.show();
    await windowManager.focus();
  }

  Future<void> hide() async {
    if (available && await desktopTray.checkAvailable()) {
      await windowManager.hide();
      session.setVisible(false);
      hidden.value = true;
    } else {
      await windowManager.minimize();
    }
  }

  Future<void> quit() async {
    if (_quitting) return;
    _quitting = true;
    await session.leave();
    try {
      if (available) await desktopTray.destroy();
    } finally {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    }
  }

  @override
  void onWindowClose() {
    if (_quitting) return;
    if (session.active && available) {
      unawaited(hide());
    } else {
      unawaited(quit());
    }
  }

  @override
  void onTrayIconMouseDown() => unawaited(restore());
  @override
  void onTrayIconRightMouseDown() => unawaited(desktopTray.popUpContextMenu());
  @override
  void onTrayMenuItemClick(TrayMenuItem item) {
    switch (item.key) {
      case 'show':
        unawaited(restore());
      case 'mic':
        unawaited(session.toggleMic());
      case 'deaf':
        session.toggleDeaf();
      case 'quit':
        unawaited(quit());
    }
  }
}
