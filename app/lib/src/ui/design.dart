// SPDX-License-Identifier: AGPL-3.0-only
import 'package:material_ui/material_ui.dart';

import '../strings.dart';

/// A single source for all surfaces, including dialogs and bottom sheets.
/// In OLED the canvas and the main panel use true black.
enum Appearance {
  light(T.light, Icons.light_mode_outlined),
  dark(T.dark, Icons.dark_mode_outlined),
  oled(T.oled, Icons.contrast_rounded);

  const Appearance(this.label, this.icon);
  final T label;
  final IconData icon;
  bool get day => this == light;
  Color get base => switch (this) {
    light => const Color(0xfff1f4f8),
    dark => const Color(0xff191c21),
    oled => Colors.black,
  };
  Color get panel => switch (this) {
    light => Colors.white,
    dark => const Color(0xff24282f),
    oled => Colors.black,
  };
  Color get field => switch (this) {
    light => const Color(0xfffafbfd),
    dark => const Color(0xff1d2127),
    oled => const Color(0xff0c0c0c),
  };
  Color get soft => switch (this) {
    light => const Color(0xffeaf0f6),
    dark => const Color(0xff303740),
    oled => const Color(0xff1c1c1e),
  };
  Color get line => switch (this) {
    light => const Color(0xffd3dce7),
    dark => const Color(0xff454b55),
    oled => const Color(0xff353538),
  };
  Color get ink => day ? const Color(0xff213045) : const Color(0xffeef1f5);
  Color get secondary =>
      day ? const Color(0xff56677d) : const Color(0xffb6becb);
  Color get accent => switch (this) {
    light => const Color(0xff43688f),
    dark => const Color(0xffa4c4e6),
    oled => const Color(0xffa5bed9),
  };
  Color get onAccent => day ? Colors.white : const Color(0xff122234);
  Color get active => day ? const Color(0xff226c59) : const Color(0xff88cbb5);
  Color get alert => day ? const Color(0xffa93f4f) : const Color(0xfff1a4aa);
  Color get selection => day
      ? Colors.white
      : this == oled
      ? const Color(0xff262629)
      : const Color(0xff414a57);
  TextStyle get labelStyle =>
      TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: ink);
  TextStyle get caption =>
      TextStyle(fontWeight: FontWeight.w500, fontSize: 13, color: secondary);
  TextStyle get heading => TextStyle(
    fontWeight: FontWeight.w800,
    fontSize: 24,
    letterSpacing: -.7,
    color: ink,
  );

  ThemeData theme() {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(11),
    );
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),
      borderSide: BorderSide(color: color),
    );
    final brightness = day ? Brightness.light : Brightness.dark;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: onAccent,
          surface: panel,
          onSurface: ink,
          onSurfaceVariant: secondary,
          secondary: active,
          error: alert,
          outline: line,
          outlineVariant: line,
          surfaceContainerHighest: soft,
          surfaceContainer: field,
          surfaceContainerLow: panel,
          surfaceContainerHigh: soft,
          surfaceTint: Colors.transparent,
        );
    return ThemeData(
      brightness: brightness,
      fontFamily: 'Manrope',
      scaffoldBackgroundColor: base,
      colorScheme: scheme,
      dividerColor: line,
      iconTheme: IconThemeData(color: ink),
      dialogTheme: DialogThemeData(
        backgroundColor: panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: line),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: this == oled ? field : panel,
        shape: shape,
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        inactiveTrackColor: line,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: field,
        hintStyle: caption.copyWith(fontSize: 14),
        prefixIconColor: secondary,
        suffixIconColor: secondary,
        border: border(line),
        enabledBorder: border(line),
        focusedBorder: border(accent),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 15,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: labelStyle.copyWith(fontFamily: 'Manrope'),
          shape: shape,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          foregroundColor: onAccent,
          backgroundColor: accent,
          textStyle: const TextStyle(
            fontFamily: 'Manrope',
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
          minimumSize: const Size(60, 52),
          shape: shape,
        ),
      ),
    );
  }
}

class AppearanceScope extends InheritedWidget {
  const AppearanceScope({
    super.key,
    required this.mode,
    required this.change,
    required super.child,
  });
  final Appearance mode;
  final ValueChanged<Appearance> change;

  static AppearanceScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearanceScope>()!;
  @override
  bool updateShouldNotify(AppearanceScope oldWidget) => oldWidget.mode != mode;
}

extension Palette on BuildContext {
  Appearance get palette => AppearanceScope.of(this).mode;
}

class LoungeArt extends StatelessWidget {
  const LoungeArt({super.key, this.alignment = Alignment.center});
  final Alignment alignment;
  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/lounge.png',
    width: double.infinity,
    height: double.infinity,
    alignment: alignment,
    fit: BoxFit.cover,
    excludeFromSemantics: true,
    filterQuality: FilterQuality.medium,
  );
}

class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.error = false});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            error
                ? Icons.info_outline_rounded
                : Icons.check_circle_outline_rounded,
            size: 18,
            color: error ? context.palette.alert : context.palette.active,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: context.palette.caption.copyWith(
                color: error ? context.palette.alert : context.palette.active,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class PanelDialog extends StatelessWidget {
  const PanelDialog({
    super.key,
    required this.title,
    required this.children,
    required this.close,
  });
  final String title, close;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: Text(title, style: context.palette.heading)),
                IconButton(
                  tooltip: close,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ...children,
          ],
        ),
      ),
    ),
  );
}
