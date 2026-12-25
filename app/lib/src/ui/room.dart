// SPDX-License-Identifier: AGPL-3.0-only
import 'package:material_ui/material_ui.dart';

import '../network/address.dart';
import '../network/lounge.dart';
import '../session.dart';
import '../strings.dart';
import 'design.dart';
import 'dialogs.dart';
import 'invite_dialog.dart';

class RoomView extends StatelessWidget {
  const RoomView(this.session, {super.key});
  final Session session;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final compact = MediaQuery.sizeOf(context).width < 620;
    final pad = compact ? 16.0 : 30.0;
    final muted = session.muted;
    final end = t(session.host ? T.end : T.leave);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.palette.panel,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: context.palette.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              const Positioned.fill(
                child: LoungeArt(alignment: Alignment(0, -.77)),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xf31b2b3d), Color(0x801b2b3d)],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: pad, vertical: 32),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.circle,
                                size: 10,
                                color: session.reconnecting
                                    ? const Color(0xffffc380)
                                    : const Color(0xff93dec3),
                              ),
                              const SizedBox(width: 9),
                              Flexible(
                                child: Text(
                                  session.reconnecting
                                      ? t(T.recovering)
                                      : session.locked
                                      ? t(T.lockedRoom)
                                      : session.members.length == 1
                                      ? t(T.waiting)
                                      : t(T.privacy),
                                  style: context.palette.caption.copyWith(
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            session.title,
                            style: context.palette.heading.copyWith(
                              fontSize: compact ? 24 : 34,
                              color: Colors.white,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    if (session.host)
                      IconButton(
                        tooltip: t(session.locked ? T.unlockRoom : T.lockRoom),
                        color: Colors.white,
                        icon: Icon(
                          session.locked
                              ? Icons.lock_rounded
                              : Icons.lock_open_rounded,
                        ),
                        onPressed: () async {
                          if (session.locked) {
                            session.lock(false);
                            return;
                          }
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(t(T.lockRoom)),
                              content: Text(t(T.lockInfo)),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: Text(t(T.cancel)),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: Text(t(T.lockRoom)),
                                ),
                              ],
                            ),
                          );
                          if (ok == true && context.mounted) session.lock(true);
                        },
                      ),
                    if (session.host && !session.locked) ...[
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => InviteDialog(session),
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 46),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        icon: const Icon(
                          Icons.person_add_alt_1_rounded,
                          size: 21,
                        ),
                        label: Text(
                          t(T.invite),
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 22, pad, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (session.localKeys) Note(t(T.localKeys)),
                if (session.warning != null)
                  Note(t(explain(session.warning!)), error: true),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        t(T.participants),
                        style: context.palette.labelStyle.copyWith(
                          fontSize: 16,
                        ),
                      ),
                    ),
                    Text(
                      '${session.members.length} / $capacity',
                      style: context.palette.caption,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                for (final member in session.members)
                  _MemberTile(member, session),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: EdgeInsets.all(pad),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                if (!session.deaf)
                  FilledButton.icon(
                    onPressed: session.holding ? null : session.toggleMic,
                    style: FilledButton.styleFrom(
                      backgroundColor: muted
                          ? context.palette.accent
                          : context.palette.soft,
                      foregroundColor: muted
                          ? context.palette.onAccent
                          : context.palette.ink,
                    ),
                    icon: Icon(
                      muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    ),
                    label: Text(t(muted ? T.unmute : T.mute)),
                  ),
                if (!session.deaf && (muted || session.holding))
                  Tooltip(
                    message: t(T.hold),
                    child: Listener(
                      onPointerDown: (e) => session.hold(e.pointer, true),
                      onPointerUp: (e) => session.hold(e.pointer, false),
                      onPointerCancel: (e) => session.hold(e.pointer, false),
                      child: Material(
                        color: session.holding
                            ? context.palette.active
                            : context.palette.soft,
                        borderRadius: BorderRadius.circular(16),
                        child: const SizedBox.square(
                          dimension: 52,
                          child: Icon(Icons.record_voice_over_rounded),
                        ),
                      ),
                    ),
                  ),
                IconButton.filledTonal(
                  tooltip: t(session.deaf ? T.undeafen : T.deafen),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(52),
                  ),
                  onPressed: session.toggleDeaf,
                  icon: Icon(
                    session.deaf
                        ? Icons.headset_off_rounded
                        : Icons.headphones_rounded,
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => confirmLeave(context, session),
                  style: FilledButton.styleFrom(
                    backgroundColor: context.palette.alert.withValues(
                      alpha: .13,
                    ),
                    foregroundColor: context.palette.alert,
                  ),
                  icon: const Icon(Icons.call_end_rounded),
                  label: Text(end),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile(this.member, this.session);
  final Member member;
  final Session session;
  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final id = member.id;
    final me = id == session.me;
    final muted = me ? session.muted : member.muted;
    final level = session.levels[id] ?? 1.0;
    final talking = session.speaking.contains(id) && !muted && level != 0;
    final color = [
      context.palette.accent,
      context.palette.day ? const Color(0xff645d87) : const Color(0xffc9bfdf),
      context.palette.active,
      context.palette.day ? const Color(0xff805936) : const Color(0xffd3b699),
    ][id % 4];
    final compact = MediaQuery.sizeOf(context).width < 620;
    final tags = [
      if (me) t(T.you),
      if (session.unstable.contains(id)) t(T.unstable),
      if (id == 0) t(T.host),
      if (talking) t(T.talking),
      if (muted) t(T.muted),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            alignment: Alignment.center,
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: .14),
              border: Border.all(
                color: talking ? context.palette.active : Colors.transparent,
                width: 2,
              ),
            ),
            child: Text(
              member.name.characters.first.toUpperCase(),
              style: context.palette.heading.copyWith(
                color: color,
                fontSize: 18,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  member.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.palette.labelStyle.copyWith(fontSize: 16),
                ),
                if (tags.isNotEmpty)
                  Text(
                    tags.join(' · '),
                    style: context.palette.caption.copyWith(
                      color: talking
                          ? context.palette.active
                          : context.palette.secondary,
                    ),
                  ),
              ],
            ),
          ),
          if (!me) ...[
            SizedBox(
              width: compact ? 90 : 170,
              child: Slider(
                value: level,
                onChanged: (v) => session.volume(id, v),
                semanticFormatterCallback: (v) => '${(v * 100).round()}%',
              ),
            ),
            if (!compact)
              SizedBox(
                width: 48,
                child: Text(
                  '${(level * 100).round()}%',
                  style: context.palette.caption,
                ),
              ),
            IconButton(
              tooltip: t(level == 0 ? T.hear : T.silence),
              onPressed: () => session.silence(id),
              icon: Icon(
                level == 0
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_outlined,
                color: level == 0
                    ? context.palette.alert
                    : context.palette.secondary,
              ),
            ),
          ] else
            IconButton(
              onPressed: session.deaf || session.holding
                  ? null
                  : session.toggleMic,
              tooltip: t(muted ? T.unmute : T.mute),
              icon: Icon(
                muted
                    ? Icons.mic_off_rounded
                    : talking
                    ? Icons.graphic_eq_rounded
                    : Icons.mic_rounded,
                color: muted
                    ? context.palette.alert
                    : talking
                    ? context.palette.active
                    : context.palette.secondary,
              ),
            ),
        ],
      ),
    );
  }
}
