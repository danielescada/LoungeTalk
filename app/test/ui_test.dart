import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lounge_talk/main.dart';
import 'package:lounge_talk/src/network/address.dart';
import 'package:lounge_talk/src/network/invite.dart';
import 'package:lounge_talk/src/session.dart';
import 'package:lounge_talk/src/ui/design.dart';
import 'package:lounge_talk/src/ui/reader.dart';
import 'package:lounge_talk/src/ui/qr.dart';
import 'package:lounge_talk/src/strings.dart';
import 'package:lounge_talk/src/ui/dialogs.dart';
import 'package:material_ui/material_ui.dart';

const _key = ValueKey('gallery');
const _pass = 'a private invitation';
late final InviteKey _inviteKey;

// Capture exactly what the form hands to the worker, without opening a socket
// or requesting access to the microphone during a widget test.
class _JoinRecorder extends Session {
  _JoinRecorder() : super(virtual: true);
  final joins = <Invite>[];

  @override
  Future<void> start({
    required String room,
    required String name,
    required String password,
    required bool create,
    required bool startMuted,
    Destination? destination,
    Ticket? ticket,
  }) async {
    expect(create, isFalse);
    if (ticket != null) expect(password, isEmpty);
    joins.add(Invite(room, destination, ticket));
  }
}

class _TicketIssuer extends Session {
  _TicketIssuer() : super(virtual: true) {
    host = true;
    title = 'Varanda';
    members = [(id: 0, name: 'Host', muted: true)];
  }

  @override
  String invitation(Destination? destination, Ticket? ticket) =>
      _inviteKey.seal(Invite(title, destination, ticket));

  @override
  Future<Ticket?> issueTicket() async {
    final ticket = Ticket.generate();
    tickets = {ticket.id};
    return ticket;
  }

  void consume() {
    tickets = {};
    notifyListeners();
  }
}

Future<void> loadFonts() async {
  for (final (family, path) in [
    ('Manrope', 'assets/fonts/Manrope.ttf'),
    ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
  ]) {
    await (FontLoader(family)..addFont(rootBundle.load(path))).load();
  }
}

Future<void> mount(
  WidgetTester tester,
  Session session,
  Size size, [
  String lang = 'pt',
]) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(const MaterialApp(home: Scaffold()));
  final context = tester.element(find.byType(Scaffold).first);
  await tester.runAsync(() async {
    await precacheImage(const AssetImage('assets/lounge.png'), context);
    await precacheImage(const AssetImage('assets/brand.png'), context);
  });
  await tester.pumpWidget(
    RepaintBoundary(
      key: _key,
      child: LoungeApp(initial: lang, session: session),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> capture(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('GALLERY')) return;
  final target = tester.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  await tester.runAsync(() async {
    final image = await target.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('build/previews')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Session room() => _TicketIssuer()
  ..host = true
  ..title = 'Noite de jogos'
  ..me = 0
  ..muted = false
  ..speaking = {1}
  ..members = [
    (id: 0, name: 'Daniel', muted: false),
    (id: 1, name: 'Clara', muted: false),
    (id: 2, name: 'Rafael', muted: true),
    (id: 3, name: 'Marina', muted: false),
  ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);
  setUpAll(() async => _inviteKey = await InviteKey.create(_pass));
  tearDownAll(() => _inviteKey.dispose());
  for (final lang in languages.keys) {
    testWidgets('entry and settings in $lang fit a narrow window', (
      tester,
    ) async {
      final s = Session(virtual: true);
      addTearDown(s.dispose);
      String t(T key) => key.inLanguage(lang);
      await mount(tester, s, const Size(360, 800), lang);
      if (lang == 'pt') await capture(tester, 'mobile');
      await tester.tap(find.text(t(T.join)));
      await tester.pumpAndSettle();
      expect(find.text(t(T.nameOrLink)), findsOneWidget);
      await tester.tap(find.text(t(T.advanced)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ip')), findsOneWidget);
      await tester.tap(find.byTooltip(t(T.settings)));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsDialog), findsOneWidget);
      await tester.tap(find.text(t(T.high)));
      await tester.pumpAndSettle();
      if (lang == 'pt') await capture(tester, 'settings');
      await tester.tap(find.text(t(T.save)));
      await tester.pumpAndSettle();
      expect(s.options.quality.bitrate, 40000);
    });
  }
  testWidgets('locked text and QR require local unlock and a separate join', (
    tester,
  ) async {
    final s = _JoinRecorder();
    addTearDown(s.dispose);
    await mount(tester, s, const Size(360, 800));
    await tester.tap(find.text(T.join.pt));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey(T.nameOrLink));
    final password = find.byKey(const ValueKey(T.password));
    final ip = find.byKey(const ValueKey('ip'));
    final address = Destination.parse('[2001:db8::5]:45231');
    final text = _inviteKey.seal(Invite('Café', address));
    await tester.enterText(field, text);
    await tester.pumpAndSettle();
    expect(find.text(T.encryptedInvite.pt), findsOneWidget);
    expect(find.text('Café'), findsNothing);
    expect(ip, findsNothing);

    Future<void> open(String pass) async {
      await tester.enterText(password, pass);
      final action = find.text(T.openInvite.pt);
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pump();
      // Argon2 runs on a real isolate, outside the test clock.
      for (
        var i = 0;
        i < 200 && find.text(T.openingInvite.pt).evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
    }

    await open('wrong password');
    expect(find.text(T.badInvite.pt), findsOneWidget);
    expect(find.text('Café'), findsNothing);
    expect(s.joins, isEmpty);
    await open(_pass);
    expect(find.text('Café'), findsOneWidget);
    expect(s.joins, isEmpty);
    expect(find.text(address.address), findsNothing);
    await tester.tap(find.text(T.address.pt));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(ip).controller!.text, address.address);
    await tester.tap(find.text(T.address.pt).first);
    await tester.pumpAndSettle();
    expect(ip, findsNothing);
    final join = find.text(T.enter.pt);
    await tester.ensureVisible(join);
    await tester.tap(join);
    expect(s.joins.single.destination!.address, address.address);

    final scanned = await tester.runAsync(
      () async => readQrImage(
        await InvitePainter(_inviteKey.seal(const Invite('LAN'))).png(),
      ),
    );
    await tester.tap(find.byTooltip(T.readQr.pt));
    await tester.pumpAndSettle();
    Navigator.pop(tester.element(find.byType(InviteReader)), scanned);
    await tester.pumpAndSettle();
    await open(_pass);
    expect(s.joins, hasLength(1));
    expect(find.text('LAN'), findsOneWidget);
    await tester.ensureVisible(join);
    await tester.tap(join);
    expect(s.joins.last.destination, isNull);
    expect(s.joins.last.room, 'LAN');
  });

  testWidgets('one-time paste needs confirmation, editing clears credential', (
    tester,
  ) async {
    final s = _JoinRecorder();
    addTearDown(s.dispose);
    await mount(tester, s, const Size(1120, 850));
    await tester.tap(find.text(T.join.pt));
    await tester.pumpAndSettle();
    final invite = Invite(
      'Varanda',
      Destination.parse('192.0.2.2'),
      Ticket.generate(),
    );
    final field = find.byKey(const ValueKey(T.nameOrLink));
    await tester.enterText(field, _inviteKey.seal(invite));
    await tester.pumpAndSettle();
    expect(find.text(T.ticketReady.pt), findsOneWidget);
    expect(find.byKey(const ValueKey(T.password)), findsNothing);
    expect(s.joins, isEmpty);
    await tester.tap(find.text(T.enter.pt));
    expect(s.joins.single.ticket!.fragment, invite.ticket!.fragment);
    expect(s.joins.single.destination!.address, invite.destination!.address);
    await tester.enterText(field, 'Different');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey(T.password)), findsOneWidget);
    final ip = tester.widget<TextField>(find.byKey(const ValueKey('ip')));
    expect(ip.controller!.text, isEmpty);
    await tester.tap(find.text(T.enter.pt));
    await tester.pumpAndSettle();
    expect(find.text(T.invalidIP.pt), findsOneWidget);
    expect(s.joins, hasLength(1));
  });
  testWidgets('hold cancellation and deafen keep the microphone off', (
    tester,
  ) async {
    final s = room()..muted = true;
    addTearDown(s.dispose);
    await mount(tester, s, const Size(360, 800));
    final hold = find.byTooltip(T.hold.pt);
    await tester.ensureVisible(hold);
    await tester.pumpAndSettle();
    final touch = await tester.startGesture(tester.getCenter(hold));
    await tester.pump();
    expect(s.holding, isTrue);
    await touch.cancel();
    await tester.pumpAndSettle();
    expect(s.holding, isFalse);
    await tester.tap(find.byTooltip(T.deafen.pt));
    await tester.pumpAndSettle();
    expect(s.deaf, isTrue);
    expect(hold, findsNothing);
    await tester.tap(find.byTooltip(T.undeafen.pt));
    await tester.pumpAndSettle();
    expect(s.muted, isTrue);
    expect(hold, findsOneWidget);
    s.hold('key', true);
    await tester.pump(const Duration(seconds: 61));
    expect(s.holding, isFalse);
  });
  testWidgets('used ticket disappears from the invite panel', (tester) async {
    final s = _TicketIssuer();
    addTearDown(s.dispose);
    await mount(tester, s, const Size(390, 820));
    await tester.tap(find.text(T.invite.pt));
    await tester.pumpAndSettle();
    await tester.tap(find.text(T.oneTime.pt));
    await tester.pumpAndSettle();
    String current() =>
        (tester
                    .widget<CustomPaint>(
                      find.byKey(const ValueKey('invite-qr')),
                    )
                    .painter
                as InvitePainter)
            .value;
    expect(
      (InviteInput.parse(current()) as Invite).ticket!.id,
      s.tickets.single,
    );
    s.consume();
    await tester.pumpAndSettle();
    expect(find.text(T.ticketEnded.pt), findsOneWidget);
    expect(InviteInput.parse(current()), isA<LockedInvite>());
  });

  testWidgets('desktop form, validation, password visibility and language', (
    tester,
  ) async {
    final s = Session(virtual: true);
    addTearDown(s.dispose);
    await mount(tester, s, const Size(1120, 760));
    await capture(tester, 'lobby');
    await tester.tap(find.text('Abrir Lounge'));
    await tester.pumpAndSettle();
    expect(find.text(T.invalid.pt), findsOneWidget);
    await tester.tap(find.byTooltip(T.show.pt));
    await tester.pumpAndSettle();
    expect(find.byTooltip(T.hide.pt), findsOneWidget);
    await tester.tap(find.byTooltip('Idioma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Open Lounge'), findsOneWidget);
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    await capture(tester, 'join');
  });

  testWidgets('theme changes preserve edited fields, OLED uses true black', (
    tester,
  ) async {
    final s = Session(virtual: true);
    addTearDown(s.dispose);
    await mount(tester, s, const Size(1120, 760));
    for (final mode in [Appearance.dark, Appearance.oled, Appearance.light]) {
      await tester.tap(find.byTooltip(T.appearance.pt));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<Appearance>, mode.label.pt),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(Scaffold));
      expect(context.palette, mode);
      if (mode == Appearance.oled) {
        expect(Theme.of(context).scaffoldBackgroundColor, Colors.black);
        expect(Theme.of(context).colorScheme.surface, Colors.black);
      }
      if (mode != Appearance.light) await capture(tester, mode.name);
    }
    await tester.tap(find.byTooltip(T.rollRoom.pt));
    await tester.tap(find.byTooltip(T.rollPass.pt));
    await tester.pumpAndSettle();
    TextField input(T label) =>
        tester.widget<TextField>(find.byKey(ValueKey(label)));
    final name = input(T.lounge).controller!.text,
        pass = input(T.password).controller!.text;
    expect(name, matches(r'^[a-zA-Z0-9]{32}$'));
    expect(pass, matches(r'^[a-zA-Z0-9]{32}$'));
    expect(pass, isNot(name));
    expect(input(T.password).obscureText, isTrue);
    await tester.tap(find.byTooltip(T.appearance.pt));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<Appearance>, 'OLED'),
    );
    await tester.pumpAndSettle();
    expect(input(T.lounge).controller!.text, name);
    expect(input(T.password).controller!.text, pass);
    await tester.tap(find.byTooltip(T.rollPass.pt));
    await tester.pumpAndSettle();
    expect(input(T.password).controller!.text, isNot(pass));
    expect(input(T.lounge).controller!.text, name);
  });

  testWidgets('scanning fills the form for review and clears stale addresses', (
    tester,
  ) async {
    final s = Session(virtual: true);
    addTearDown(s.dispose);
    await mount(tester, s, const Size(380, 800));
    await tester.tap(find.text(T.join.pt));
    await tester.pumpAndSettle();
    expect(find.byTooltip(T.rollPass.pt), findsNothing);
    for (final value in [
      'lounge://192.0.2.10:47800/Casa',
      'lounge://local/Varanda',
    ]) {
      await tester.tap(find.byTooltip(T.readQr.pt));
      await tester.pumpAndSettle();
      final ctx = tester.element(find.byType(InviteReader));
      Navigator.pop(ctx, InviteInput.parse(value));
      await tester.pumpAndSettle();
      expect(s.connecting, isFalse);
      expect(s.active, isFalse);
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey(T.nameOrLink)),
      );
      expect(field.controller!.text, (InviteInput.parse(value) as Invite).room);
      final address = find.byKey(const ValueKey('ip'));
      if (value.contains('local')) {
        expect(address, findsNothing);
      } else {
        expect(
          tester.widget<TextField>(address).controller!.text,
          '192.0.2.10:47800',
        );
      }
    }
  });

  testWidgets('pasted and scanned invites keep the route shown for review', (
    tester,
  ) async {
    final s = _JoinRecorder();
    addTearDown(s.dispose);
    await mount(tester, s, const Size(1120, 850));
    await tester.tap(find.text(T.join.pt));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey(T.nameOrLink));
    final ip = find.byKey(const ValueKey('ip'));
    final enter = find.text(T.enter.pt);
    await tester.enterText(
      find.byKey(const ValueKey(T.password)),
      'example password',
    );
    const direct = 'lounge://[2001:db8::2]:45111/Caf%C3%A9%20%2F%20Jogos';
    const local = 'lounge://local/Varanda';
    for (final scan in [false, true]) {
      for (final value in [direct, local]) {
        final previous = s.joins.length;
        if (scan) {
          await tester.tap(find.byTooltip(T.readQr.pt));
          await tester.pumpAndSettle();
          Navigator.pop(
            tester.element(find.byType(InviteReader)),
            InviteInput.parse(value),
          );
        } else {
          await tester.enterText(field, ' $value ');
        }
        await tester.pumpAndSettle();
        expect(s.joins, hasLength(previous));
        expect(
          tester.widget<TextField>(field).controller!.text,
          (InviteInput.parse(value) as Invite).room,
        );
        if (value == direct) {
          expect(
            tester.widget<TextField>(ip).controller!.text,
            '[2001:db8::2]:45111',
          );
          await tester.tap(find.text(T.advanced.pt));
          await tester.pumpAndSettle();
          expect(find.text('[2001:db8::2]:45111'), findsOneWidget);
        }
        expect(ip, findsNothing);
        await tester.tap(enter);
        await tester.pumpAndSettle();
        expect(s.joins, hasLength(previous + 1));
        final parsed = InviteInput.parse(value) as Invite;
        expect(s.joins.last.room, parsed.room);
        expect(s.joins.last.destination?.address, parsed.destination?.address);
      }
    }
    for (final bad in [
      'lounge://127.0.0.1:0/X',
      'https://example.org/room',
      'lounge:/local/test',
    ]) {
      await tester.enterText(field, bad);
      await tester.tap(enter);
      await tester.pumpAndSettle();
      expect(find.text(T.invalidIP.pt), findsOneWidget);
    }
    await tester.enterText(field, direct);
    await tester.pumpAndSettle();
    await tester.enterText(ip, '');
    await tester.tap(enter);
    await tester.pumpAndSettle();
    expect(find.text(T.invalidIP.pt), findsOneWidget);
    expect(s.joins, hasLength(4));
  });

  testWidgets(
    'clipboard text matches the actual QR pixels for LAN, IPv4 and IPv6',
    (tester) async {
      final s = room();
      addTearDown(s.dispose);
      await mount(tester, s, const Size(1120, 960));
      String? clipboard;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.tap(find.text(T.invite.pt));
      await tester.pumpAndSettle();
      for (final (host, once) in [
        ('local', false),
        ('192.0.2.1:48544', false),
        ('[2001:db8::1]:42850', false),
        ('[2001:db8::1]:42850', true),
      ]) {
        if (once) {
          await tester.tap(find.text(T.oneTime.pt));
          await tester.pumpAndSettle();
        }
        if (host != 'local') {
          if (find.byType(TextField).evaluate().isEmpty) {
            await tester.tap(find.text(T.direct.pt));
            await tester.pumpAndSettle();
          }
          await tester.enterText(find.byType(TextField), host);
          await tester.pumpAndSettle();
        }
        clipboard = null;
        await tester.tap(find.text(T.copy.pt));
        await tester.pumpAndSettle();
        expect(clipboard, startsWith(once ? 'lounge://t1/' : 'lounge://p1/'));
        if (host != 'local') expect(clipboard, isNot(contains(host)));
        final canvas = find.byKey(const ValueKey('invite-qr'));
        final qr = tester.renderObject<RenderRepaintBoundary>(
          find
              .ancestor(of: canvas, matching: find.byType(RepaintBoundary))
              .first,
        );
        final scanned = await tester.runAsync(() async {
          final image = await qr.toImage();
          try {
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            return await readQrImage(data!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
        final painter =
            tester.widget<CustomPaint>(canvas).painter as InvitePainter;
        expect(painter.value, clipboard);
        if (once) {
          final pasted = InviteInput.parse(clipboard!) as Invite;
          expect((scanned as Invite).ticket!.fragment, pasted.ticket!.fragment);
          expect(scanned.destination!.address, host);
          expect(scanned.ticket!.id, s.tickets.single);
          continue;
        }
        final decoded = await tester.runAsync(
          () => (scanned as LockedInvite).unlock(_pass),
        );
        expect(decoded!.room, s.title);
        expect(decoded.destination?.address ?? 'local', host);
      }
    },
  );

  for (final width in [360.0, 1120.0]) {
    testWidgets('local and direct QR with no preselected IP at width $width', (
      tester,
    ) async {
      final s = room();
      addTearDown(s.dispose);
      await mount(tester, s, Size(width, 800));
      await tester.tap(find.text(T.invite.pt));
      await tester.pumpAndSettle();
      final qr = find.byKey(const ValueKey('invite-qr'));
      String text() =>
          (tester.widget<CustomPaint>(qr).painter as InvitePainter).value;
      final local = await tester.runAsync(
        () => (InviteInput.parse(text()) as LockedInvite).unlock(_pass),
      );
      expect(local!.destination, isNull);
      await capture(tester, 'qr-${width.toInt()}');
      await tester.tap(find.text(T.direct.pt));
      await tester.pumpAndSettle();
      expect(qr, findsNothing);
      expect(find.text(T.directQr.pt), findsOneWidget);
      await tester.enterText(find.byType(TextField), '192.0.2.43');
      await tester.pumpAndSettle();
      final direct = await tester.runAsync(
        () => (InviteInput.parse(text()) as LockedInvite).unlock(_pass),
      );
      expect(direct!.destination!.address, '192.0.2.43:42850');
      await tester.enterText(find.byType(TextField), 'example.com');
      await tester.pumpAndSettle();
      expect(qr, findsNothing);
      expect(find.text(T.invalidIP.pt), findsOneWidget);
      await tester.tap(find.text(T.noIP.pt));
      await tester.pumpAndSettle();
      final restored = await tester.runAsync(
        () => (InviteInput.parse(text()) as LockedInvite).unlock(_pass),
      );
      expect(restored!.destination, isNull);
    });
  }
  for (final (width, height) in [(1120, 760), (360, 800)]) {
    testWidgets('room and per-person mute at $width', (tester) async {
      final s = room();
      addTearDown(s.dispose);
      await mount(tester, s, Size(width.toDouble(), height.toDouble()));
      await capture(tester, 'room-$width');
      await tester.tap(find.byTooltip(T.silence.pt).first);
      await tester.pumpAndSettle();
      expect(s.levels[1], 0);
      await tester.tap(find.byTooltip(T.hear.pt));
      await tester.pumpAndSettle();
      expect(s.levels[1], 1);
      await tester.ensureVisible(find.text(T.end.pt));
      await tester.tap(find.text(T.end.pt));
      await tester.pumpAndSettle();
      expect(find.text(T.confirm.pt), findsOneWidget);
      await tester.tap(find.text(T.end.pt).last);
      await tester.pumpAndSettle();
      expect(s.active, isFalse);
    });
  }
}
