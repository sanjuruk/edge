// The coach's saved chats: a sheet over the conversation.
//
// Reading one, starting one and deleting one all happen here, so the
// conversation page keeps two buttons: this sheet, and a new chat. The chats
// are files on this phone (coach_engine.dart), and the sheet says so.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../coach/coach_engine.dart' show CoachSessionMeta;
import '../../l10n/app_localizations.dart';
import '../../l10n/date_text.dart';
import '../../state/clock_format.dart' show formatClockOf;
import '../ui2.dart';
import 'detail_load.dart';

/// A chat's last message, as a local time.
DateTime _at(CoachSessionMeta s) =>
    DateTime.fromMillisecondsSinceEpoch(s.updatedAt);

/// Whole calendar days from [then] to [now], whatever the clocks did between.
int _daysAgo(DateTime then, DateTime now) =>
    DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(then.year, then.month, then.day))
        .inDays;

/// [sessions], newest first, under the words people look for them by: today,
/// yesterday, the last week, then a heading a month.
List<(String, List<CoachSessionMeta>)> coachChatGroups(
    List<CoachSessionMeta> sessions, DateTime now, AppLocalizations? l) {
  final code = l?.localeName ?? 'en';
  final out = <(String, List<CoachSessionMeta>)>[];
  for (final s in sessions) {
    final at = _at(s);
    final days = _daysAgo(at, now);
    final month = localizedDate(at, code,
        pattern: at.year == now.year ? 'LLLL' : 'LLLL yyyy');
    final heading = days <= 0
        ? l?.tabToday ?? 'Today'
        : days == 1
            ? l?.logWorkoutYesterday ?? 'Yesterday'
            : days <= 7
                ? l?.coachLastWeek ?? 'Last 7 days'
                : '${month[0].toUpperCase()}${month.substring(1)}';
    if (out.isEmpty || out.last.$1 != heading) out.add((heading, []));
    out.last.$2.add(s);
  }
  return out;
}

/// As much of the date as the heading above it leaves out.
String coachChatStamp(CoachSessionMeta s, DateTime now, AppLocalizations? l) {
  final at = _at(s);
  final code = l?.localeName ?? 'en';
  return switch (_daysAgo(at, now)) {
    <= 1 => formatClockOf(at),
    <= 7 => localizedDate(at, code, pattern: 'EEE'),
    _ => localizedDate(at, code, short: true),
  };
}

/// The model writes markdown; one line of it in a list is only noise.
String _plain(String s) =>
    s.replaceAll(RegExp(r'[*_`#>|]+'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// The past chats, by when. [locked] while a reply is coming in: the running
/// send writes into the open chat, so neither opening another one nor deleting
/// one may happen under it.
class CoachChatList extends StatelessWidget {
  final List<CoachSessionMeta> sessions;
  final bool locked;

  /// The chat behind the sheet.
  final String? current;

  /// A delete button on every row, for whoever doesn't swipe.
  final bool editing;
  final void Function(String id) onOpen;

  /// Asks first, then deletes.
  final Future<void> Function(String id) onDelete;

  /// Pinned in tests and the gallery.
  final DateTime? now;

  const CoachChatList({
    super.key,
    required this.sessions,
    required this.locked,
    this.current,
    this.editing = false,
    required this.onOpen,
    required this.onDelete,
    this.now,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final at = now ?? DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (heading, chats) in coachChatGroups(sessions, at, l)) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(S.x4, S.x4, S.x4, S.x2),
            child: Semantics(
              header: true,
              child: Text(heading,
                  style: F.cap.copyWith(
                      color: p.ink3, fontWeight: FontWeight.w600)),
            ),
          ),
          Surface(
            pad: EdgeInsets.zero,
            child: ClipRRect(
              borderRadius: R.rLg,
              child: Column(children: [
                for (final (i, s) in chats.indexed) ...[
                  if (i > 0)
                    Divider(color: p.line, height: 1, indent: S.x4),
                  _row(c, p, l, s, at),
                ],
              ]),
            ),
          ),
        ],
      ],
    );
  }

  Widget _row(BuildContext c, P p, AppLocalizations? l, CoachSessionMeta s,
      DateTime at) {
    final title =
        s.title.isEmpty ? (l?.coachUntitledChat ?? 'Untitled chat') : s.title;
    final delete = l?.coachDeleteChat(title) ?? 'Delete $title';
    final stamp = coachChatStamp(s, at, l);
    final preview = _plain(s.preview);
    final large = bigText(c);
    final open = s.id == current;
    final row = Semantics(
      selected: open,
      customSemanticsActions: locked
          ? null
          : {CustomSemanticsAction(label: delete): () => onDelete(s.id)},
      child: Pressable(
        onTap: locked ? null : () => onOpen(s.id),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
              S.x4, S.x3, editing ? S.x1 : S.x4, S.x3),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: F.body.copyWith(
                          color: locked ? p.ink3 : p.ink,
                          fontWeight: FontWeight.w600),
                      maxLines: large ? 2 : 1,
                      overflow: TextOverflow.ellipsis),
                  if (preview.isNotEmpty)
                    Text(preview,
                        style: F.cap.copyWith(color: p.ink3),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  if (large) Text(stamp, style: F.cap.copyWith(color: p.ink3)),
                ],
              ),
            ),
            if (open) ...[
              const SizedBox(width: S.x3),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                    color: p.on(C.purple), shape: BoxShape.circle),
              ),
            ],
            if (!large) ...[
              const SizedBox(width: S.x2),
              Text(stamp, style: F.cap.copyWith(color: p.ink3)),
            ],
            if (editing && !locked)
              Pressable(
                semanticLabel: delete,
                onTap: () => onDelete(s.id),
                child: Icon(LucideIcons.trash2, size: 18, color: p.on(C.red)),
              ),
          ]),
        ),
      ),
    );
    if (locked) return row;
    return Dismissible(
      key: ValueKey(s.id),
      direction: DismissDirection.endToStart,
      // The row slides back under the question; it leaves the list when the
      // answer is yes.
      confirmDismiss: (_) async {
        unawaited(onDelete(s.id));
        return false;
      },
      background: Container(
        color: p.fill(C.red),
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsets.symmetric(horizontal: S.x5),
        child: Icon(LucideIcons.trash2, size: 20, color: p.inkOnFill),
      ),
      child: row,
    );
  }
}

/// The sheet. It reads [chats]; what a tap does belongs to the coach screen,
/// which owns the open conversation.
class CoachChatsSheet extends StatefulWidget {
  final DetailLoad<List<CoachSessionMeta>> chats;
  final VoidCallback onRetry;
  final bool locked;
  final String? current;

  /// Null while a reply is coming in.
  final VoidCallback? onNew;
  final void Function(String id) onOpen;
  final Future<void> Function(String id) onDelete;
  final Future<void> Function() onDeleteAll;
  final VoidCallback onBriefing;

  const CoachChatsSheet({
    super.key,
    required this.chats,
    required this.onRetry,
    required this.locked,
    required this.current,
    required this.onNew,
    required this.onOpen,
    required this.onDelete,
    required this.onDeleteAll,
    required this.onBriefing,
  });

  @override
  State<CoachChatsSheet> createState() => _CoachChatsSheetState();
}

class _CoachChatsSheetState extends State<CoachChatsSheet> {
  final _query = TextEditingController();
  bool _editing = false;

  /// Deleted from this sheet. The list on hand still names them.
  final Set<String> _gone = {};

  /// Fewer than this are all in sight, and a search field is one more thing
  /// to read past.
  static const _searchFrom = 6;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _delete(CoachSessionMeta s) async {
    final l = AppLocalizations.of(context);
    final title =
        s.title.isEmpty ? (l?.coachUntitledChat ?? 'Untitled chat') : s.title;
    final ok = await askFirst(
      context,
      title: l?.coachDeleteThisChat ?? 'Delete this chat?',
      body: title,
      yes: l?.reportDelete ?? 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _gone.add(s.id));
    await widget.onDelete(s.id);
  }

  Future<void> _deleteAll(List<CoachSessionMeta> chats) async {
    final l = AppLocalizations.of(context);
    final ok = await askFirst(
      context,
      title: l?.coachDeleteAllChats ?? 'Delete all chats',
      body: l?.coachDestructiveWarning ??
          'This removes data from this device and cannot be undone.',
      yes: l?.reportDelete ?? 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _gone.addAll([for (final s in chats) s.id]);
      _editing = false;
    });
    await widget.onDeleteAll();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .9,
      maxChildSize: .9,
      builder: (c, scroll) => ShownScope(
        source: widget.chats,
        builder: (c) {
          final key = widget.chats.key;
          final any = (Shown.data<List<CoachSessionMeta>>(c, key) ?? const [])
              .any((s) => !_gone.contains(s.id));
          return Padding(
            padding:
                EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: Column(children: [
              _bar(p, l, any),
              Expanded(
                child: ListView(
                  controller: scroll,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x4),
                  children: [
                    if (Shown.failed(c, key))
                      StatusCard(
                        l?.wellnessLoadFailedTitle ?? 'This could not be read',
                        l?.wellnessLoadFailedBody ??
                            'Reading your stored data failed.',
                        fix: l?.coachTryAgainFix ?? 'Try again',
                        icon: LucideIcons.databaseZap,
                        onFix: widget.onRetry,
                      )
                    else
                      // Held, the chats last listed are the placeholder rows.
                      detailRegion<List<CoachSessionMeta>>(c, key,
                          value: Shown.data<List<CoachSessionMeta>>(c, key),
                          shape: () => widget.chats.last ?? const [],
                          body: (all) => Builder(
                              builder: (c) => _chats(c, p, l, [
                                    for (final s in all)
                                      if (!_gone.contains(s.id)) s
                                  ]))),
                  ],
                ),
              ),
              _foot(p, l),
            ]),
          );
        },
      ),
    );
  }

  Widget _bar(P p, AppLocalizations? l, bool any) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: S.x2),
        child: Row(children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: any && !widget.locked
                  ? TextButton(
                      onPressed: () => setState(() => _editing = !_editing),
                      child: Text(
                          _editing
                              ? l?.actionDone ?? 'Done'
                              : l?.activityEdit ?? 'Edit',
                          style: F.body.copyWith(color: p.ink2)),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
          Semantics(
            header: true,
            child: Text(l?.coachChats ?? 'Chats',
                style: F.head.copyWith(color: p.ink)),
          ),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Pressable(
                semanticLabel: l?.coachNewChat ?? 'New chat',
                onTap: widget.onNew,
                child: Icon(LucideIcons.squarePen,
                    size: 20, color: widget.onNew == null ? p.ink3 : p.ink),
              ),
            ),
          ),
        ]),
      );

  Widget _chats(BuildContext c, P p, AppLocalizations? l,
      List<CoachSessionMeta> all) {
    final note = F.cap.copyWith(color: p.ink3);
    if (all.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x8),
        // Held, nothing has said this is the first conversation.
        child: Text(
          Shown.placeholder(c, widget.chats.key)
              ? ''
              : l?.coachNoChatsYet ??
                  'Nothing yet — this is your first conversation.',
          textAlign: TextAlign.center,
          style: note,
        ),
      );
    }
    final needle = _query.text.trim().toLowerCase();
    final shown = [
      for (final s in all)
        if (needle.isEmpty ||
            '${s.title}\n${s.preview}'.toLowerCase().contains(needle))
          s
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (all.length >= _searchFrom) _search(p, l),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x8),
            child: Text(l?.coachNoChatMatch ?? 'No chat matches.',
                textAlign: TextAlign.center, style: note),
          ),
        CoachChatList(
          sessions: shown,
          locked: widget.locked,
          current: widget.current,
          editing: _editing,
          onOpen: widget.onOpen,
          onDelete: (id) => _delete(all.firstWhere((s) => s.id == id)),
        ),
        if (_editing && needle.isEmpty) ...[
          const SizedBox(height: S.x4),
          TextButton(
            onPressed: () => _deleteAll(all),
            child: Text(l?.coachDeleteAllChats ?? 'Delete all chats',
                style: F.body.copyWith(
                    color: p.on(C.red), fontWeight: FontWeight.w600)),
          ),
        ],
        const SizedBox(height: S.x4),
        Text(
          l?.coachChatsKept ?? 'Saved on this phone. The newest 30 are kept.',
          textAlign: TextAlign.center,
          style: note,
        ),
      ],
    );
  }

  Widget _search(P p, AppLocalizations? l) => Container(
        constraints: const BoxConstraints(minHeight: S.tap),
        margin: const EdgeInsets.only(top: S.x2),
        padding: const EdgeInsets.symmetric(horizontal: S.x4),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rPill),
        child: Row(children: [
          Icon(LucideIcons.search, size: 17, color: p.ink3),
          const SizedBox(width: S.x2),
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                label: l?.coachSearchChats ?? 'Search chats',
                child: TextField(
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  style: F.body.copyWith(color: p.ink),
                  cursorColor: p.tint,
                  autocorrect: false,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: S.x3),
                    hint: ExcludeSemantics(
                      child: Text(l?.coachSearchChats ?? 'Search chats',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: F.body.copyWith(color: p.ink3)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      );

  /// What was sent to the model stays one tap away, under every list.
  Widget _foot(P p, AppLocalizations? l) => DecoratedBox(
        decoration:
            BoxDecoration(border: Border(top: BorderSide(color: p.line))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x5),
            child: PlanRow(
              LucideIcons.fileText,
              C.n500,
              l?.coachBriefingMenuTitle ?? 'Briefing, and what was sent',
              '',
              sub: l?.coachBriefingMenuSub ??
                  'The exact snapshot that left this device',
              onTap: widget.onBriefing,
            ),
          ),
        ),
      );
}
