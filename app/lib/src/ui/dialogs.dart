// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:isolate';

import 'package:material_ui/material_ui.dart';

import '../audio/voice.dart';
import '../session.dart';
import '../strings.dart';
import 'design.dart';

class SettingsDialog extends StatefulWidget {
  const SettingsDialog(this.session, {super.key});
  final Session session;
  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late AudioOptions current = widget.session.options;
  DeviceNames? devices;
  @override
  void initState() {
    super.initState();
    if (!widget.session.virtual) {
      Isolate.run(listDevices).then(
        (value) {
          if (mounted) setState(() => devices = value);
        },
        onError: (Object error) {
          // The system default stays available when enumeration is unsupported.
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    Widget device(
      T title,
      IconData icon,
      String value,
      List<String> list,
      ValueChanged<String> set,
    ) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t(title), style: context.palette.labelStyle),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: value,
            decoration: InputDecoration(
              prefixIcon: Icon(icon, size: 20),
              contentPadding: const EdgeInsets.symmetric(
                vertical: 10,
                horizontal: 14,
              ),
            ),
            items: [
              for (final name in {'', ...list, value})
                DropdownMenuItem(
                  value: name,
                  child: Text(
                    name.isEmpty ? t(T.defaultDevice) : name,
                    style: context.palette.labelStyle,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => set(v));
            },
          ),
        ],
      );
    }

    Widget level(T label, double value, double max, ValueChanged<double> set) =>
        Row(
          children: [
            Expanded(
              flex: 3,
              child: Text(t(label), style: context.palette.caption),
            ),
            Expanded(
              flex: 4,
              child: Slider(
                value: value,
                max: max,
                onChanged: (v) => setState(() => set(v)),
              ),
            ),
            Text('${(value * 100).round()}%', style: context.palette.caption),
          ],
        );
    return PanelDialog(
      title: t(T.settings),
      close: t(T.close),
      children: [
        device(
          T.mic,
          Icons.mic_none_rounded,
          current.input,
          devices?.input ?? [],
          (v) => current = current.copy(input: v),
        ),
        level(T.gain, current.gain, 2, (v) => current = current.copy(gain: v)),
        const SizedBox(height: 12),
        device(
          T.output,
          Icons.headphones_rounded,
          current.output,
          devices?.output ?? [],
          (v) => current = current.copy(output: v),
        ),
        level(
          T.volume,
          current.volume,
          1,
          (v) => current = current.copy(volume: v),
        ),
        const SizedBox(height: 12),
        Text(t(T.quality), style: context.palette.labelStyle),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final q in Quality.values)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Material(
                    color: q == current.quality
                        ? context.palette.accent
                        : context.palette.soft,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () =>
                          setState(() => current = current.copy(quality: q)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 11,
                          horizontal: 5,
                        ),
                        child: Column(
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                t([T.low, T.normal, T.high][q.index]),
                                style: context.palette.labelStyle.copyWith(
                                  color: q == current.quality
                                      ? context.palette.onAccent
                                      : context.palette.ink,
                                ),
                              ),
                            ),
                            Text(
                              '${q.bitrate ~/ 1000} kb/s',
                              style: context.palette.caption.copyWith(
                                fontSize: 12,
                                color: q == current.quality
                                    ? context.palette.onAccent
                                    : context.palette.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: () {
            widget.session.apply(current);
            Navigator.pop(context);
          },
          child: Text(t(T.save)),
        ),
        const SizedBox(height: 12),
        Text(t(T.info), style: context.palette.caption),
        TextButton(
          onPressed: () => showLicensePage(
            context: context,
            applicationName: 'LoungeTalk',
            applicationVersion: '0.0.2 • AGPLv3',
            applicationIcon: Image.asset('assets/brand.png', width: 50),
          ),
          child: Text('${t(T.license)} · AGPLv3'),
        ),
      ],
    );
  }
}

Future<void> confirmLeave(BuildContext context, Session session) async {
  if (!session.host) {
    await session.leave();
    return;
  }
  final t = context.t;
  final end = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(t(T.confirm)),
      content: Text(t(T.endInfo)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: Text(t(T.cancel)),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          style: FilledButton.styleFrom(backgroundColor: context.palette.alert),
          child: Text(t(T.end)),
        ),
      ],
    ),
  );
  if (end == true) await session.leave();
}
