// SPDX-License-Identifier: AGPL-3.0-only
// Run this file alone. The four live clients share a loopback-only room.
// flutter test --dart-define=GALLERY=true test/screenshots.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/invite.dart';
import 'package:lounge_talk/src/session.dart';
import 'package:lounge_talk/src/strings.dart';
import 'package:lounge_talk/src/ui/design.dart';
import 'package:material_ui/material_ui.dart';

import 'session_test.dart' show until;
import 'ui_test.dart' show capture, loadFonts, mount;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);
  for (final lang in ['pt', 'en']) {
    testWidgets('Capture the live LoungeTalk interface in $lang', (
      tester,
    ) async {
      String t(T label) => label.inLanguage(lang);
      final title = lang == 'pt' ? 'Noite de jogos' : 'Game night';
      final password = rollCredential();
      final peers = List.generate(4, (_) => Session(virtual: true));
      final host = peers.first;
      final lobby = Session(virtual: true);
      addTearDown(lobby.dispose);
      for (final session in peers) {
        addTearDown(session.dispose);
      }
      await mount(tester, lobby, const Size(1120, 760), lang);
      await tester.enterText(find.byKey(const ValueKey(T.lounge)), title);
      await tester.enterText(find.byKey(const ValueKey(T.password)), password);
      await tester.enterText(find.byKey(const ValueKey(T.nickname)), 'Marina');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey(T.password)))
            .obscureText,
        isTrue,
      );
      await capture(tester, '$lang-start');

      await tester.runAsync(() async {
        for (var i = 0; i < peers.length; i++) {
          final peer = peers[i];
          await peer.start(
            room: title,
            name: ['Marina', 'Theo', 'Clara', 'Ravi'][i],
            password: password,
            create: i == 0,
            startMuted: i == 2,
            destination: i == 0
                ? null
                : Destination(InternetAddress.loopbackIPv4),
          );
          await until(() => !peer.connecting);
          expect(peer.error, isNull);
        }
        await until(() => peers.every((p) => p.members.length == peers.length));
      });
      expect(host.members, hasLength(4));
      host.volume(peers[1].me, .75);
      host.volume(peers[3].me, .90);
      await mount(tester, host, const Size(1120, 760), lang);
      await tester.tap(find.byTooltip(t(T.appearance)));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<Appearance>, t(T.dark)),
      );
      await tester.pumpAndSettle();
      await capture(tester, '$lang-room');
      await tester.tap(find.text(t(T.invite)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('invite-qr')), findsOneWidget);
      await capture(tester, '$lang-invite');
      await mount(tester, host, const Size(390, 820), lang);
      await capture(tester, '$lang-mobile');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        for (final peer in peers.reversed) {
          await peer.leave();
        }
      });
    });
  }
}
