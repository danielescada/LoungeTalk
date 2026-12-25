// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/desktop.dart';
import 'src/session.dart';
import 'src/strings.dart';
import 'src/ui/design.dart';
import 'src/ui/home.dart';

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final session = Session();
  final locale = binding.platformDispatcher.locale.languageCode;
  final language = languages.containsKey(locale) ? locale : 'en';
  final desktop = Desktop.supported ? Desktop(session, language) : null;
  await desktop?.init();
  LicenseRegistry.addLicense(() async* {
    for (final (name, path) in [
      ('LoungeTalk', 'LICENSE'),
      ('Manrope', 'assets/fonts/OFL.txt'),
      ('Opus', 'assets/opus-license.txt'),
      ('miniaudio', 'assets/miniaudio-license.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString(path));
    }
  });
  runApp(LoungeApp(session: session, initial: language, desktop: desktop));
}

class LoungeApp extends StatefulWidget {
  const LoungeApp({
    super.key,
    required this.session,
    this.initial = 'pt',
    this.desktop,
    this.initialMode,
  });
  final Session session;
  final String initial;
  final Appearance? initialMode;
  final Desktop? desktop;
  @override
  State<LoungeApp> createState() => _LoungeAppState();
}

class _LoungeAppState extends State<LoungeApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      widget.session.releaseTalk();
    }
    if (state == AppLifecycleState.detached) unawaited(widget.session.leave());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  late var lang = widget.initial;
  late Appearance? selection = widget.initialMode;
  late final themes = {
    for (final mode in Appearance.values) mode: mode.theme(),
  };
  @override
  Widget build(BuildContext context) {
    final mode =
        selection ??
        (MediaQuery.platformBrightnessOf(context) == Brightness.dark
            ? Appearance.dark
            : Appearance.light);
    return AppearanceScope(
      mode: mode,
      change: (value) => setState(() => selection = value),
      child: MaterialApp(
        title: 'LoungeTalk',
        debugShowCheckedModeBanner: false,
        theme: themes[mode],
        themeAnimationDuration: Duration.zero,
        locale: Locale(lang),
        supportedLocales: languages.keys.map((l) => Locale(l)),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Home(
          session: widget.session,
          desktop: widget.desktop,
          changeLanguage: (v) {
            setState(() => lang = v);
            widget.desktop
              ?..language = v
              ..refresh();
          },
        ),
      ),
    );
  }
}
