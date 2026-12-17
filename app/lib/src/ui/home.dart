// SPDX-License-Identifier: AGPL-3.0-only
import 'package:material_ui/material_ui.dart';

import '../desktop.dart';
import '../session.dart';
import '../strings.dart';
import 'design.dart';
import 'dialogs.dart';
import 'lobby.dart';
import 'room.dart';

class Home extends StatelessWidget {
  const Home({
    super.key,
    required this.session,
    required this.changeLanguage,
    this.desktop,
  });
  final Session session;
  final Desktop? desktop;
  final ValueChanged<String> changeLanguage;

  @override
  Widget build(BuildContext context) {
    if (desktop == null) return _content(context);
    // Detach the room listener while hidden, keeping the navigator intact.
    return ValueListenableBuilder<bool>(
      valueListenable: desktop!.hidden,
      builder: (context, hidden, _) =>
          hidden ? const SizedBox.shrink() : _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final translate = context.t;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        return PopScope(
          canPop: !session.active && !session.connecting,
          onPopInvokedWithResult: (popped, result) {
            if (!popped) {
              if (session.active) {
                confirmLeave(context, session);
              } else {
                session.leave();
              }
            }
          },
          child: Scaffold(
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, box) {
                  final compact = box.maxWidth < 660;
                  final narrow = box.maxWidth < 850;
                  final pad = compact ? 16.0 : 32.0;
                  return SingleChildScrollView(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 1080,
                          minHeight: box.maxHeight,
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: pad),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: compact ? 12 : 20,
                                ),
                                child: Row(
                                  children: [
                                    Image.asset(
                                      'assets/brand.png',
                                      width: compact ? 34 : 40,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          'LoungeTalk',
                                          style: context.palette.heading
                                              .copyWith(
                                                fontSize: compact ? 21 : 25,
                                                letterSpacing: -.9,
                                              ),
                                        ),
                                      ),
                                    ),
                                    PopupMenuButton<String>(
                                      tooltip: translate(T.language),
                                      initialValue: context.language,
                                      onSelected: changeLanguage,
                                      itemBuilder: (_) => [
                                        for (final item in languages.entries)
                                          PopupMenuItem(
                                            value: item.key,
                                            child: Text(item.value),
                                          ),
                                      ],
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 12,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (!compact)
                                              Icon(
                                                Icons.language_rounded,
                                                size: 19,
                                                color:
                                                    context.palette.secondary,
                                              ),
                                            const SizedBox(width: 7),
                                            Text(
                                              compact
                                                  ? context.language
                                                        .toUpperCase()
                                                  : languages[context
                                                        .language]!,
                                              style: context.palette.labelStyle,
                                            ),
                                            Icon(
                                              Icons.keyboard_arrow_down_rounded,
                                              size: 18,
                                              color: context.palette.secondary,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    Container(
                                      height: 22,
                                      width: 1,
                                      color: context.palette.line,
                                      margin: EdgeInsets.symmetric(
                                        horizontal: compact ? 4 : 14,
                                      ),
                                    ),
                                    PopupMenuButton<Appearance>(
                                      tooltip: translate(T.appearance),
                                      icon: Icon(
                                        context.palette.icon,
                                        size: 22,
                                      ),
                                      onSelected: AppearanceScope.of(context)
                                          .change,
                                      itemBuilder: (_) => [
                                        for (final mode in Appearance.values)
                                          CheckedPopupMenuItem(
                                            value: mode,
                                            checked: mode == context.palette,
                                            child: Text(translate(mode.label)),
                                          ),
                                      ],
                                    ),
                                    if (session.active &&
                                        (desktop?.available ?? false))
                                      IconButton(
                                        onPressed: desktop!.hide,
                                        tooltip: translate(T.tray),
                                        icon: const Icon(
                                          Icons.expand_more_rounded,
                                        ),
                                      ),
                                    IconButton(
                                      onPressed: session.connecting
                                          ? null
                                          : () => showDialog<void>(
                                              context: context,
                                              builder: (_) =>
                                                  SettingsDialog(session),
                                            ),
                                      tooltip: translate(T.settings),
                                      icon: const Icon(
                                        Icons.settings_outlined,
                                        size: 23,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: narrow ? 530 : 980,
                                ),
                                child: session.active
                                    ? RoomView(session)
                                    : Lobby(session, narrow: narrow),
                              ),
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  vertical: compact ? 14 : 22,
                                ),
                                child: Wrap(
                                  alignment: WrapAlignment.center,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 12,
                                  runSpacing: 4,
                                  children: [
                                    Icon(
                                      Icons.lock_outline_rounded,
                                      color: context.palette.secondary,
                                      size: 16,
                                    ),
                                    Text(
                                      translate(T.privacy),
                                      style: context.palette.caption,
                                    ),
                                    Text('·', style: context.palette.caption),
                                    Text(
                                      translate(T.history),
                                      style: context.palette.caption,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
