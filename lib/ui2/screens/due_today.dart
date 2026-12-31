// DUE TODAY — today's doses and habits at the top of the Log sheet, ticked in
// place. The same rows the Medication and Habits pages hold and the same
// writes; those pages are for how it went and for changing what is tracked.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/day_label.dart';
import '../../data/db.dart';
import '../../data/journal_fields.dart';
import '../../data/med_store.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../../state/prefs.dart';
import '../ui2.dart';
import 'wellness_screen.dart' show CheckDot;

/// One thing to tick: a dose, or a habit on its log day.
class DueItem {
  DueItem.dose(MedSlot this.slot)
      : habit = null,
        day = slot.date,
        done = slot.state == DoseState.taken;
  DueItem.habit(JournalFieldSpec this.habit, this.day, this.done) : slot = null;

  final MedSlot? slot;
  final JournalFieldSpec? habit;
  final String day;
  final bool done;

  String get name => slot?.def.label ?? habit!.label;

  DueItem ticked(bool on) => slot == null
      ? DueItem.habit(habit!, day, on)
      : DueItem.dose(MedSlot(
          def: slot!.def,
          date: slot!.date,
          slotMin: slot!.slotMin,
          remind: slot!.remind,
          state: on ? DoseState.taken : DoseState.missed));
}

/// Today's doses in time order, then the habits due on the log day, with what
/// is still open first. A dose skipped on purpose is decided, so it is not
/// here. A failed read lists nothing: the pages say it failed.
Future<List<DueItem>> loadDueToday(AppState app, {DateTime? now}) async {
  final repo = app.repo;
  if (repo == null) return const [];
  try {
    final at = now ?? DateTime.now();
    final day = todayLabel(at);
    final logDay = logDayLabel(at, Prefs.logDayRollover);
    final db = await LocalDb.instance;
    final slots = slotsForDay(
        await MedDb.defs(db), day, await MedDb.dosesForDay(db, day),
        now: at);
    final fields = await repo.getJournalFields();
    final values = await repo.getJournalMetrics(logDay);
    final on = DateTime.tryParse(logDay) ?? at;
    final all = [
      for (final s in slots)
        if (s.state != DoseState.skipped) DueItem.dose(s),
      for (final h in fields)
        if (h.custom && h.max == 1 && h.scheduledOn(on))
          DueItem.habit(h, logDay, (values[h.key]?.value ?? 0) >= 1),
    ];
    return [
      ...all.where((d) => !d.done),
      ...all.where((d) => d.done),
    ];
  } catch (_) {
    return const [];
  }
}

class DueToday extends StatefulWidget {
  const DueToday(this.items, {super.key, required this.app, this.onFailed});
  final List<DueItem> items;
  final AppState app;
  final VoidCallback? onFailed;

  /// Rows before "See all", so the tiles under them stay in reach.
  static const short = 4;

  @override
  State<DueToday> createState() => _DueTodayState();
}

class _DueTodayState extends State<DueToday> {
  late final List<DueItem> _items = [...widget.items];
  late bool _all = _items.length <= DueToday.short;

  // One write at a time: a journal write replaces the whole day.
  bool _writing = false;

  Future<void> _tick(int i) async {
    if (_writing) return;
    _writing = true;
    final item = _items[i];
    final on = !item.done;
    setState(() => _items[i] = item.ticked(on));
    try {
      if (item.slot case final s?) {
        await MedDb.mark(await LocalDb.instance,
            medKey: s.def.key, date: s.date, slotMin: s.slotMin, taken: on);
      } else {
        final key = item.habit!.key;
        await widget.app.repo!.editJournalMetrics(item.day, (next) {
          if (on) {
            next[key] = const JournalMetricValue(1);
          } else {
            next.remove(key);
          }
        });
      }
      // The reminders are armed ahead of time and do not look at the tick.
      unawaited(widget.app.refreshAiReminders());
    } catch (_) {
      if (mounted) setState(() => _items[i] = item);
      widget.onFailed?.call();
    } finally {
      _writing = false;
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final shown = _all ? _items.length : DueToday.short;
    return RowGroup([
      for (final (i, d) in _items.take(shown).indexed)
        Semantics(
          checked: d.done,
          enabled: true, // iOS dims a checkbox that leaves this out
          child: Pressable(
            onTap: () => _tick(i),
            semanticLabel: switch (d.slot) {
              final s? => l?.wellnessMedAtTime(d.name, s.timeLabel) ??
                  '${d.name} at ${s.timeLabel}',
              _ => d.name,
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x2),
              child: Row(children: [
                Icon(d.slot == null ? LucideIcons.repeat : LucideIcons.pill,
                    size: 20, color: p.on(d.slot == null ? C.blue : C.domMind)),
                const SizedBox(width: S.x3),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.name,
                            style: F.body.copyWith(
                                color: d.done ? p.ink3 : p.ink,
                                fontWeight: FontWeight.w600)),
                        if (d.slot case final s?)
                          Text(
                              [
                                if (s.def.doseValue != null ||
                                    s.def.doseUnit.isNotEmpty)
                                  s.def.doseLabel,
                                s.timeLabel,
                              ].join(' · '),
                              style: F.cap.copyWith(color: p.ink3)),
                      ]),
                ),
                const SizedBox(width: S.x3),
                CheckDot(on: d.done, onTap: null),
              ]),
            ),
          ),
        ),
      if (!_all)
        Pressable(
          onTap: () => setState(() => _all = true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x2),
            child: Center(
              child: Text(l?.healthSeeAll ?? 'See all',
                  style: F.body.copyWith(
                      color: p.on(C.green), fontWeight: FontWeight.w600)),
            ),
          ),
        ),
    ]);
  }
}
