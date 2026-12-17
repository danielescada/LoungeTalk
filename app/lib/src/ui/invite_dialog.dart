// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../network/address.dart';
import '../network/invite.dart';
import '../strings.dart';
import 'design.dart';
import 'qr.dart';

class InviteDialog extends StatefulWidget {
  const InviteDialog(this.room, {super.key});
  final String room;
  @override
  State<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<InviteDialog> {
  final _ip = TextEditingController();
  List<Destination> _addresses = [];
  bool _direct = Platform.isIOS && !const bool.fromEnvironment('IOS_BROADCAST');
  T? _notice;
  late final _local = Invite(widget.room).text;
  String? _text;
  InvitePainter? _painter;

  @override
  void initState() {
    super.initState();
    _refresh();
    if (_direct) _load();
  }

  Future<void> _load() async {
    try {
      final list = await Destination.local();
      if (mounted) setState(() => _addresses = list);
    } on SocketException {
      /* A numeric address can still be entered. */
    }
  }

  void _refresh() {
    _notice = null;
    if (!_direct) {
      _text = _local;
    } else if (_ip.text.trim().isEmpty) {
      _text = null;
    } else {
      try {
        _text = Invite(widget.room, Destination.parse(_ip.text)).text;
      } catch (_) {
        _text = null;
        _notice = T.invalidIP;
      }
    }
    if (_text != _painter?.value) {
      _painter = _text == null ? null : InvitePainter(_text!);
    }
  }

  void _switch(bool direct) {
    if (_direct == direct) return;
    setState(() {
      _direct = direct;
      _refresh();
    });
    if (direct && _addresses.isEmpty) _load();
  }

  @override
  void dispose() {
    _ip.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    final current = _text;
    if (current == null) return;
    await Clipboard.setData(ClipboardData(text: current));
    if (mounted && _text == current) setState(() => _notice = T.copied);
  }

  Future<void> _save() async {
    final current = _painter;
    if (current == null) return;
    try {
      if (await saveQr(current) && mounted && _painter == current) {
        setState(() => _notice = T.qrSaved);
      }
    } catch (_) {
      if (mounted) setState(() => _notice = T.saveError);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final colors = context.palette;
    final painter = _painter;
    final ios = Platform.isIOS && !const bool.fromEnvironment('IOS_BROADCAST');
    return PanelDialog(
      title: t(T.invite),
      close: t(T.close),
      children: [
        SelectableText(
          widget.room,
          style: colors.heading.copyWith(color: colors.accent, fontSize: 18),
        ),
        const SizedBox(height: 14),
        if (!ios) ...[
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(t(T.noIP))),
              ButtonSegment(value: true, label: Text(t(T.direct))),
            ],
            selected: {_direct},
            onSelectionChanged: (items) => _switch(items.single),
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: colors.soft,
              selectedForegroundColor: colors.ink,
            ),
          ),
          const SizedBox(height: 14),
        ],
        Text(
          t(_direct ? T.directQr : T.lanQr),
          style: colors.caption.copyWith(fontSize: 14),
        ),
        if (_direct) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _ip,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            onChanged: (_) => setState(_refresh),
            decoration: InputDecoration(
              labelText: t(T.address),
              hintText: '192.168.1.42',
              prefixIcon: const Icon(Icons.router_outlined, size: 20),
              suffixIcon: _addresses.isEmpty
                  ? null
                  : PopupMenuButton<Destination>(
                      tooltip: t(T.local),
                      icon: const Icon(Icons.expand_more_rounded),
                      itemBuilder: (_) => [
                        for (final d in _addresses)
                          PopupMenuItem(
                            value: d,
                            child: Text(d.ip.address, style: colors.caption),
                          ),
                      ],
                      onSelected: (d) => setState(() {
                        _ip.text = d.ip.address;
                        _refresh();
                      }),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          Text(t(T.remoteInfo), style: colors.caption),
        ],
        if (painter != null) ...[
          const SizedBox(height: 16),
          Center(
            child: Semantics(
              label: t(T.readQr),
              image: true,
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('invite-qr'),
                  painter: painter,
                  size: const Size.square(225),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _copy,
            icon: const Icon(Icons.copy_rounded, size: 20),
            label: Text(t(T.copy)),
          ),
          if (!Platform.isAndroid && !Platform.isIOS)
            TextButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.download_outlined),
              label: Text(t(T.saveQr)),
            ),
        ],
        if (_notice != null)
          Note(
            t(_notice!),
            error: _notice == T.invalidIP || _notice == T.saveError,
          ),
      ],
    );
  }
}
