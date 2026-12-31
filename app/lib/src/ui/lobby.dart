// SPDX-License-Identifier: AGPL-3.0-only
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../network/address.dart';
import '../network/invite.dart';
import 'reader.dart';
import '../session.dart';
import '../strings.dart';
import 'design.dart';

class Lobby extends StatefulWidget {
  const Lobby(this.session, {super.key, required this.narrow});
  final Session session;
  final bool narrow;
  @override
  State<Lobby> createState() => _LobbyState();
}

class _LobbyState extends State<Lobby> {
  final _room = TextEditingController(),
      _name = TextEditingController(),
      _password = TextEditingController(),
      _ip = TextEditingController();
  static final _inviteOnly =
      Platform.isIOS && !const bool.fromEnvironment('IOS_BROADCAST');
  bool create = true, hidden = true, muted = false, advanced = _inviteOnly;
  bool _typingInvite = false;
  LockedInvite? _locked;
  bool _unlocking = false, _privateAddress = false;
  Ticket? _ticket;
  T? problem;
  bool generated = false, copied = false;

  void _roll(TextEditingController target) {
    setState(() {
      target.text = rollCredential();
      target.selection = TextSelection.collapsed(offset: target.text.length);
      if (target == _password) {
        generated = true;
        copied = false;
        hidden = true;
      }
      problem = null;
      session.error = null;
    });
  }

  Future<void> _read() async {
    final input = await showDialog<InviteInput>(
      context: context,
      builder: (_) => const InviteReader(),
    );
    if (!mounted || input == null) return;
    _applyInvite(input);
  }

  // Scanning and pasting replace the entire destination, even when switching
  // from a direct invitation to LAN discovery. Neither starts a connection.
  void _applyInvite(InviteInput input) {
    setState(() {
      _typingInvite = false;
      session.error = null;
      problem = null;
      if (input is LockedInvite) {
        _locked = input;
        _ticket = null;
        _room.clear();
        _ip.clear();
        _privateAddress = false;
        advanced = _inviteOnly;
        hidden = true;
        return;
      }
      input as Invite;
      _locked = null;
      _ticket = input.ticket;
      if (_ticket != null) _password.clear();
      _room.text = input.room;
      _room.selection = TextSelection.collapsed(offset: input.room.length);
      _ip.text = input.destination?.address ?? '';
      _privateAddress = input.encrypted && input.destination != null;
      advanced = !_privateAddress && (input.destination != null || _inviteOnly);
      problem = input.destination == null && _inviteOnly ? T.needsIP : null;
    });
  }

  Future<void> _unlock(LockedInvite invite) async {
    if (_password.text.trim().length < 8) {
      setState(() => problem = T.minimum);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _unlocking = true);
    try {
      final opened = await invite.unlock(_password.text);
      // Always let the guest review the room before starting a connection.
      if (mounted && _locked == invite) _applyInvite(opened);
    } on FormatException {
      if (mounted && _locked == invite) setState(() => problem = T.badInvite);
    } finally {
      if (mounted) setState(() => _unlocking = false);
    }
  }

  void _editRoom(String value) {
    if (_ticket != null || _locked != null || _privateAddress) {
      setState(() {
        _ticket = null;
        _locked = null;
        // A new room must not silently reuse a hidden invite destination.
        if (_privateAddress) {
          _ip.clear();
          _privateAddress = false;
          // Require an explicit address or closing the editor to use LAN.
          advanced = true;
        }
      });
    }
    final text = value.trim();
    if (!text.startsWith('lounge://')) {
      _typingInvite = false;
    } else if (text == 'lounge://') {
      // Don't replace the URI after the first letter of a manually typed name.
      _typingInvite = true;
    } else if (!_typingInvite) {
      try {
        _applyInvite(InviteInput.parse(text));
      } on FormatException {
        // Keep incomplete or malformed text editable. Check it on submit.
      }
    }
  }

  Future<void> _copyPassword() async {
    final current = _password.text;
    await Clipboard.setData(ClipboardData(text: current));
    if (mounted && _password.text == current) setState(() => copied = true);
  }

  Session get session => widget.session;

  @override
  void dispose() {
    for (final controller in [_room, _name, _password, _ip]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (session.connecting || _unlocking) return;
    setState(() => problem = null);
    final room = _room.text.trim();
    Destination? destination;
    if (!create) {
      if (_locked case final invite?) {
        _unlock(invite);
        return;
      }
      try {
        if (looksLikeInvite(room)) {
          _applyInvite(InviteInput.parse(room));
          return;
        }
        if (_inviteOnly && _ip.text.trim().isEmpty) {
          setState(() => problem = T.needsIP);
          return;
        }
        // Folding the address editor must not turn a direct join into a
        // broadcast. A blank, open editor requires an explicit choice too.
        if (advanced || _ip.text.trim().isNotEmpty) {
          destination = Destination.parse(_ip.text);
        }
      } on FormatException {
        setState(() => problem = T.invalidIP);
        return;
      }
    }
    final name = _name.text.trim().isEmpty
        ? '${context.t(T.guest)} ${Random.secure().nextInt(900) + 100}'
        : _name.text.trim();
    if (!validRoom(room) || !validLabel(name)) {
      setState(() => problem = T.invalid);
      return;
    }
    final password = _password.text;
    if (_ticket == null && password.trim().length < 8) {
      setState(() => problem = T.minimum);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    session.start(
      room: room,
      name: name,
      password: password,
      ticket: _ticket,
      create: create,
      startMuted: muted,
      destination: destination,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final narrow = widget.narrow;
    final busy = session.connecting || _unlocking;
    final error =
        problem ?? (session.error == null ? null : explain(session.error!));
    Widget tab(bool host, IconData icon, T label) {
      final selected = create == host;
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          child: Material(
            color: selected ? context.palette.selection : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            child: InkWell(
              borderRadius: BorderRadius.circular(11),
              onTap: busy
                  ? null
                  : () {
                      if (selected) return;
                      setState(() {
                        if (!create) {
                          _password.clear();
                          generated = false;
                          copied = false;
                          _typingInvite = false;
                          _ticket = null;
                          _locked = null;
                          _privateAddress = false;
                          _ip.clear();
                          advanced = _inviteOnly;
                        }
                        create = host;
                        problem = null;
                        session.error = null;
                        hidden = true;
                      });
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 13,
                  horizontal: 5,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 20,
                        color: selected
                            ? context.palette.accent
                            : context.palette.secondary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        t(label),
                        style: context.palette.labelStyle.copyWith(
                          color: selected
                              ? context.palette.ink
                              : context.palette.secondary,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget input(
      TextEditingController controller,
      T label,
      T hint,
      IconData icon, {
      bool optional = false,
      bool secret = false,
    }) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(t(label), style: context.palette.labelStyle),
              ),
              if (optional) Text(t(T.optional), style: context.palette.caption),
              if (secret && create && generated)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: busy ? null : _copyPassword,
                  icon: Icon(
                    copied ? Icons.check_rounded : Icons.copy_rounded,
                    size: 15,
                  ),
                  label: Text(
                    t(copied ? T.passCopied : T.copyPass),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            key: ValueKey(label),
            controller: controller,
            enabled: !busy,
            obscureText: secret && hidden,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            autofillHints: null,
            smartQuotesType: SmartQuotesType.disabled,
            smartDashesType: SmartDashesType.disabled,
            maxLength: secret
                ? 128
                : controller == _room
                ? maxInviteLength
                : 40,
            style: context.palette.labelStyle.copyWith(
              fontWeight: FontWeight.w500,
              fontSize: 15,
            ),
            textInputAction: optional
                ? TextInputAction.done
                : TextInputAction.next,
            onSubmitted: optional ? (_) => _submit() : null,
            onChanged: (value) {
              if (error != null || (secret && generated)) {
                if (secret) generated = false;
                setState(() {
                  problem = null;
                  session.error = null;
                });
              }
              if (!create && controller == _room) _editRoom(value);
            },
            decoration: InputDecoration(
              counterText: '',
              hintText: secret && narrow ? t(T.shortMinimum) : t(hint),
              prefixIcon: Icon(icon, size: 21),
              suffixIcon: optional
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (secret)
                          IconButton(
                            tooltip: t(hidden ? T.show : T.hide),
                            onPressed: busy
                                ? null
                                : () => setState(() => hidden = !hidden),
                            icon: Icon(
                              hidden
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 20,
                            ),
                          ),
                        if (controller == _room && _locked != null)
                          IconButton(
                            tooltip: t(T.cancel),
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                    _locked = null;
                                    _password.clear();
                                    problem = null;
                                  }),
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                        if (create)
                          IconButton(
                            tooltip: t(secret ? T.rollPass : T.rollRoom),
                            onPressed: busy ? null : () => _roll(controller),
                            icon: Icon(
                              Icons.casino_outlined,
                              size: 22,
                              color: context.palette.accent,
                            ),
                          )
                        else if (!secret)
                          IconButton(
                            tooltip: t(T.readQr),
                            onPressed: busy ? null : _read,
                            icon: Icon(
                              Icons.qr_code_scanner_rounded,
                              color: context.palette.accent,
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ],
      );
    }

    final form = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: narrow ? 20 : 40,
        vertical: narrow ? 22 : 34,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: context.palette.soft,
              borderRadius: BorderRadius.circular(15),
            ),
            child: Row(
              children: [
                tab(true, Icons.add_circle_outline_rounded, T.create),
                tab(false, Icons.login_rounded, T.join),
              ],
            ),
          ),
          SizedBox(height: narrow ? 19 : 26),
          input(
            _room,
            create ? T.lounge : T.nameOrLink,
            create
                ? T.nameHint
                : _locked != null
                ? T.encryptedInvite
                : _inviteOnly
                ? T.nameOrLink
                : T.paste,
            _locked == null
                ? Icons.meeting_room_outlined
                : Icons.lock_outline_rounded,
          ),
          if (!create && _locked == null) ...[
            if (!_inviteOnly || _privateAddress)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: busy
                      ? null
                      : () => setState(() => advanced = !advanced),
                  label: Text(
                    _privateAddress
                        ? t(T.address)
                        : !advanced && _ip.text.trim().isNotEmpty
                        ? _ip.text.trim()
                        : t(T.advanced),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                  icon: Icon(
                    advanced
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                  ),
                ),
              ),
            if (advanced)
              TextField(
                key: const ValueKey('ip'),
                controller: _ip,
                enabled: !busy,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                onChanged: (_) {
                  if (_ticket != null) setState(() => _ticket = null);
                  if (error != null) {
                    setState(() {
                      problem = null;
                      session.error = null;
                    });
                  }
                },
                decoration: InputDecoration(
                  labelText: t(T.address),
                  hintText: '192.168.1.42',
                  prefixIcon: const Icon(Icons.router_outlined, size: 21),
                ),
              ),
          ],
          SizedBox(height: !create && !advanced && _locked == null ? 2 : 18),
          if (_ticket != null)
            Row(
              children: [
                Expanded(child: Note(t(T.ticketReady))),
                IconButton(
                  tooltip: t(T.cancel),
                  onPressed: busy ? null : () => setState(() => _ticket = null),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            )
          else
            input(
              _password,
              T.password,
              T.minimum,
              Icons.lock_outline_rounded,
              secret: true,
            ),
          if (create && generated && !copied)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(t(T.remember), style: context.palette.caption),
            ),
          const SizedBox(height: 18),
          input(
            _name,
            T.nickname,
            T.aliasHint,
            Icons.person_outline_rounded,
            optional: true,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.mic_off_outlined,
                color: context.palette.secondary,
                size: 19,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t(T.mutedStart),
                  style: context.palette.labelStyle.copyWith(
                    color: context.palette.secondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Switch(
                value: muted,
                onChanged: busy ? null : (v) => setState(() => muted = v),
              ),
            ],
          ),
          if (error != null) Note(t(error), error: true),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: busy ? null : _submit,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    t(
                      _locked != null
                          ? (_unlocking ? T.openingInvite : T.openInvite)
                          : busy
                          ? (create ? T.creating : T.connecting)
                          : (create ? T.open : T.enter),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(width: 12),
                if (busy)
                  const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  const Icon(Icons.arrow_forward_rounded, size: 22),
              ],
            ),
          ),
          if (session.connecting)
            TextButton(onPressed: session.leave, child: Text(t(T.cancel))),
        ],
      ),
    );
    final art = Stack(
      fit: StackFit.expand,
      children: [
        const LoungeArt(),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0xe6172434)],
              stops: [.7, 1],
            ),
          ),
        ),
        Positioned(
          left: 32,
          bottom: 32,
          right: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  t(T.tagline),
                  style: context.palette.heading.copyWith(
                    fontSize: 34,
                    letterSpacing: -1.25,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                t(T.tagline2),
                style: context.palette.caption.copyWith(
                  fontSize: 16,
                  color: const Color(0xffe1e0f1),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.palette.panel,
        borderRadius: BorderRadius.circular(narrow ? 18 : 22),
        border: Border.all(color: context.palette.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x130d2035),
            offset: Offset(0, 12),
            blurRadius: 36,
          ),
        ],
      ),
      child: narrow
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  height: MediaQuery.sizeOf(context).height < 700 ? 80 : 135,
                  width: double.infinity,
                  child: const LoungeArt(alignment: Alignment(0, -.15)),
                ),
                form,
              ],
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final left = constraints.maxWidth * .47;
                return Stack(
                  children: [
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: left,
                      child: art,
                    ),
                    Padding(
                      padding: EdgeInsets.only(left: left),
                      child: form,
                    ),
                  ],
                );
              },
            ),
    );
  }
}
