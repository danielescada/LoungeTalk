// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../network/address.dart';
import '../network/invite.dart';
import '../strings.dart';
import '../session.dart';
import 'design.dart';
import 'qr.dart';

class InviteDialog extends StatefulWidget {
  const InviteDialog(this.session, {super.key});
  final Session session;
  String get room => session.title;
  @override
  State<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<InviteDialog> {
  final _ip = TextEditingController();
  List<Destination> _addresses = [];
  bool _direct = Platform.isIOS && !const bool.fromEnvironment('IOS_BROADCAST');
  T? _notice;
  Ticket? _ticket;
  bool _busy = false;
  Future<void> _issue() async {
    setState(() {
      _busy = true;
      _text = null;
      _painter = null;
      _notice = null;
    });
    final ticket = await widget.session.issueTicket();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ticket = ticket;
      _refresh();
      if (ticket == null) {
        _notice = T.ticketLimit;
      }
    });
  }

  String? _text;
  InvitePainter? _painter;

  void _checkValidity() {
    if (!widget.session.active || widget.session.locked) {
      setState(() {
        _text = null;
        _ticket = null;
        _painter = null;
      });
      return;
    }
    if (_ticket == null || widget.session.tickets.contains(_ticket!.id)) return;
    setState(() {
      _ticket = null;
      _refresh();
      _notice = T.ticketEnded;
    });
  }

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_checkValidity);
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
    if (_busy) return;
    _text = null;
    if (!_direct || _ip.text.trim().isNotEmpty) {
      try {
        final destination = _direct ? Destination.parse(_ip.text) : null;
        _text = widget.session.invitation(destination, _ticket);
      } on FormatException {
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
    widget.session.removeListener(_checkValidity);
    _ip.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    final current = _text;
    if (current == null) return;
    await Clipboard.setData(ClipboardData(text: current));
    if (mounted && _text == current) {
      setState(() => _notice = _ticket == null ? T.copied : T.ticketCopied);
    }
  }

  Future<void> _save() async {
    final current = _painter;
    if (current == null) return;
    try {
      if (await saveQr(current) && mounted && _painter == current) {
        setState(() => _notice = _ticket == null ? T.qrSaved : T.ticketReady);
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
        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(t(T.oneTime), style: colors.labelStyle),
          value: _busy || _ticket != null,
          onChanged: _busy
              ? null
              : (v) {
                  if (v) {
                    _issue();
                  } else {
                    setState(() {
                      _ticket = null;
                      _refresh();
                    });
                  }
                },
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_notice == T.ticketLimit || _notice == T.ticketEnded)
          Note(t(_notice!), error: true),
        Text(
          t(
            _busy || _ticket != null
                ? T.ticketHint
                : (_direct ? T.directQr : T.lanQr),
          ),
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
          if (_ticket == null && !_busy)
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
        if (_notice != null &&
            _notice != T.ticketLimit &&
            _notice != T.ticketEnded)
          Note(
            t(_notice!),
            error:
                _notice == T.ticketLimit ||
                _notice == T.invalidIP ||
                _notice == T.saveError,
          ),
      ],
    );
  }
}
