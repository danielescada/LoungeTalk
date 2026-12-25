// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/services.dart';

import 'session.dart';
import 'strings.dart';

/// Register only the three requested keys, and only within an active call.
class CallKeys {
  CallKeys(this.session) {
    _channel.setMethodCallHandler((call) async => dispatch(call.method));
    HardwareKeyboard.instance.addHandler(_local);
  }
  final Session session;
  static const _channel = MethodChannel('org.loungetalk/keys');
  bool _enabled = false;
  _Portal? _portal;
  int _generation = 0;
  void dispatch(String action) {
    if (!_enabled || !session.active || !session.options.shortcuts) return;
    switch (action) {
      case 'talk':
        session.hold('key', true);
      case 'release':
        session.hold('key', false);
      case 'mute':
        unawaited(session.toggleMic());
      case 'deaf':
        session.toggleDeaf();
    }
  }

  bool _local(KeyEvent event) {
    if (!_enabled || !session.localKeys) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.f8) {
      if (event is KeyDownEvent) dispatch('talk');
      if (event is KeyUpEvent) dispatch('release');
    } else if (key == LogicalKeyboardKey.f9 || key == LogicalKeyboardKey.f10) {
      if (event is KeyDownEvent) {
        dispatch(key == LogicalKeyboardKey.f9 ? 'mute' : 'deaf');
      }
    } else {
      return false;
    }
    return true;
  }

  Future<void> refresh(String language) async {
    final enabled = session.active && session.options.shortcuts;
    if (enabled == _enabled) return;
    _enabled = enabled;
    final generation = ++_generation;
    bool registered = false;
    try {
      if (Platform.isLinux && Platform.environment['WAYLAND_DISPLAY'] != null) {
        if (enabled) {
          final portal = _portal = _Portal();
          await portal.bind(language, (action) {
            if (generation == _generation) dispatch(action);
          });
          registered = true;
        } else {
          final old = _portal;
          _portal = null;
          await old?.close();
        }
      } else {
        registered =
            await _channel.invokeMethod<bool>(enabled ? 'enable' : 'disable') ??
            false;
      }
    } catch (_) {
      // A compositor can decline shortcuts, or another app may own a key.
    }
    if (generation == _generation) {
      session.shortcutFallback(enabled && !registered);
    }
  }
}

/// Wayland delegates global key registration and consent to the desktop.
class _Portal {
  static const name = 'org.freedesktop.portal.Desktop',
      interface = 'org.freedesktop.portal.GlobalShortcuts';
  final bus = DBusClient.session();
  late final remote = DBusRemoteObject(
    bus,
    name: name,
    path: DBusObjectPath('/org/freedesktop/portal/desktop'),
  );
  StreamSubscription<DBusSignal>? events;
  bool closed = false;

  Future<Map<String, DBusValue>> _request(
    String method,
    List<DBusValue> args,
  ) async {
    if (closed) throw StateError('closed');
    final result = Completer<DBusSignal>();
    final token = 'lt$method';
    final owner = bus.uniqueName.substring(1).replaceAll('.', '_');
    final path = DBusObjectPath(
      '/org/freedesktop/portal/desktop/request/$owner/$token',
    );
    final sub =
        DBusSignalStream(
          bus,
          sender: name,
          path: path,
          interface: 'org.freedesktop.portal.Request',
          name: 'Response',
        ).listen((s) {
          if (!result.isCompleted) result.complete(s);
        }, onError: (_) {});
    try {
      final response = await remote.callMethod(interface, method, [
        ...args,
        DBusDict.stringVariant({
          'handle_token': DBusString(token),
          if (method == 'CreateSession')
            'session_handle_token': const DBusString('ltcall'),
        }),
      ]);
      if (response.returnValues.single.asObjectPath() != path) {
        throw StateError('request path');
      }
      final signal = await result.future.timeout(const Duration(seconds: 45));
      if (signal.values.first.asUint32() != 0) throw StateError('declined');
      return signal.values.last.asStringVariantDict();
    } finally {
      await sub.cancel();
    }
  }

  Future<void> bind(String language, void Function(String) dispatch) async {
    await bus.getNameOwner(name);
    final created = await _request('CreateSession', []);
    final session = DBusObjectPath(created['session_handle']!.asString());
    final shortcuts = DBusArray(DBusSignature('(sa{sv})'), [
      for (final (action, key, label) in [
        ('talk', 'F8', T.hold),
        ('mute', 'F9', T.mic),
        ('deaf', 'F10', T.deafen),
      ])
        DBusStruct([
          DBusString(action),
          DBusDict.stringVariant({
            'description': DBusString(label.inLanguage(language)),
            'preferred_trigger': DBusString(key),
          }),
        ]),
    ]);
    final bound = await _request('BindShortcuts', [
      session,
      shortcuts,
      const DBusString(''),
    ]);
    if (closed || (bound['shortcuts'] as DBusArray).children.length != 3) {
      throw StateError('unbound');
    }
    events =
        DBusSignalStream(
          bus,
          sender: name,
          path: remote.path,
          interface: interface,
        ).listen(
          (s) {
            if (s.name != 'Activated' && s.name != 'Deactivated') return;
            if (s.values.length < 2 || s.values.first != session) return;
            final id = s.values[1].asString();
            if (s.name == 'Activated') {
              dispatch(id);
            } else if (id == 'talk') {
              dispatch('release');
            }
          },
          onError: (_) {
            dispatch('release');
          },
        );
  }

  Future<void> close() async {
    closed = true;
    await events?.cancel();
    await bus.close();
  }
}
