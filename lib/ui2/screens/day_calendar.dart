import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../../state/app_state.dart';
import '../../state/vitals_only.dart';
import '../ui2.dart';
import 'home_screen.dart' show hm, pointsOf, readinessBand;
import 'metric_detail.dart' show specOf;

/// What the small rings of the calendar can show.
enum DayScore {
  recovery('readiness', C.green),
  strain('strain', C.purple),
  sleep('sleep', C.blue);

  const DayScore(this.metric, this.color);
  final String metric;
  final Color color;

  String label(AppLocalizations? l) => switch (this) {
    recovery => l?.homeRingRecovery ?? 'Recovery',
    strain => l?.homeRingStrain ?? 'Strain',
    sleep => l?.homeRingSleep ?? 'Sleep',
  };

  Color colorOf(double v) => this == recovery ? readinessBand(v).color : color;

  String spoken(double v) => switch (this) {
    recovery => '${v.round()}',
    strain => displayFixed(v, 1),
    sleep => hm(v),
  };
}

/// One day's reading, and how far round its ring it goes.
typedef DayRing = ({double value, double lap});

/// Every stored day of [score] by its label. One read holds years of days.
Future<Map<String, DayRing>> loadDayRings(
  LocalRepository repo,
  DayScore score,
) async {
  Future<Map<String, double>> read(String key) async => {
    for (final p in pointsOf(await repo.getChart(key)))
      dayLabelOf(DateTime.fromMillisecondsSinceEpoch(p.t * 1000)): p.v,
  };
  final days = await read(specOf(score.metric).chartKey);
  // A night is measured against what it needed then, as on its own page.
  final need = score == DayScore.sleep
      ? await read('sleep_need_min')
      : const <String, double>{};
  return {
    for (final MapEntry(key: day, value: v) in days.entries)
      day: (
        value: v,
        lap:
            (v /
                    switch (score) {
                      DayScore.recovery => 100,
                      DayScore.strain => 21,
                      DayScore.sleep => need[day] ?? kDefaultSleepTargetMin,
                    })
                .clamp(0.0, 1.0),
      ),
  };
}

/// The month, to go to another day. Gives back its label, or null.
Future<String?> showDayCalendar(
  BuildContext c,
  List<String> days,
  String? day,
) {
  LocalRepository? repo;
  try {
    repo = c.read<AppState>().repo;
  } catch (_) {
    // No AppState above us (goldens): the days without their rings.
  }
  return showModalBottomSheet<String>(
    context: c,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    sheetAnimationStyle: sheetMotion(c),
    builder: (_) => DayCalendar(
      days: days,
      day: day,
      load: repo == null ? null : (score) => loadDayRings(repo!, score),
    ),
  );
}

class DayCalendar extends StatefulWidget {
  /// The days with something stored. Only these can be picked, and today.
  final List<String> days;

  /// The day on screen. Null is today.
  final String? day;
  final Future<Map<String, DayRing>> Function(DayScore)? load;
  final DateTime? now;
  const DayCalendar({
    super.key,
    required this.days,
    this.day,
    this.load,
    this.now,
  });

  @override
  State<DayCalendar> createState() => _DayCalendarState();
}

class _DayCalendarState extends State<DayCalendar> {
  late final DateTime _now = widget.now ?? DateTime.now();
  late final DateTime _thisMonth = DateTime(_now.year, _now.month);
  late final DateTime _firstMonth = () {
    final oldest = widget.days.fold<String?>(
      null,
      (a, b) => a == null || b.compareTo(a) < 0 ? b : a,
    );
    final d = DateTime.tryParse(oldest ?? '') ?? _now;
    return DateTime(d.year, d.month);
  }();
  late DateTime _month = () {
    final d = DateTime.tryParse(widget.day ?? '') ?? _now;
    return DateTime(d.year, d.month);
  }();

  /// Vitals only shows no scores, so the nights are all there is.
  late final List<DayScore> _scores = VitalsOnlyMode.instance.on
      ? const [DayScore.sleep]
      : DayScore.values;
  late DayScore _score = _scores.first;
  final _rings = <DayScore, Map<String, DayRing>>{};

  @override
  void initState() {
    super.initState();
    unawaited(_read(_score));
  }

  Future<void> _read(DayScore score) async {
    if (widget.load == null || _rings.containsKey(score)) return;
    try {
      final read = await widget.load!(score);
      if (mounted) setState(() => _rings[score] = read);
    } catch (_) {
      // The days can be picked without their rings.
    }
  }

  void _pick(DayScore score) {
    setState(() => _score = score);
    unawaited(_read(score));
  }

  void _turn(int months) =>
      setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final m = MaterialLocalizations.of(c);
    final have = widget.days.toSet();
    final first = m.firstDayOfWeekIndex;
    final lead = (_month.weekday - first + 7) % 7;
    final length = DateTime(_month.year, _month.month + 1, 0).day;

    Widget turn(IconData icon, String label, int by, bool can) => Semantics(
      container: true,
      enabled: can,
      child: Opacity(
        opacity: can ? 1 : .35,
        child: Pressable(
          onTap: can ? () => _turn(by) : null,
          semanticLabel: label,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: p.card2, shape: BoxShape.circle),
            child: Icon(icon, size: 20, color: p.ink),
          ),
        ),
      ),
    );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        S.x4,
        0,
        S.x4,
        S.x4 + MediaQuery.paddingOf(c).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: S.x1),
              Expanded(
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      m.formatMonthYear(_month),
                      style: F.t2.copyWith(color: p.ink),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: S.x2),
              turn(
                LucideIcons.chevronLeft,
                m.previousMonthTooltip,
                -1,
                _month.isAfter(_firstMonth),
              ),
              const SizedBox(width: S.x1),
              turn(
                LucideIcons.chevronRight,
                m.nextMonthTooltip,
                1,
                _month.isBefore(_thisMonth),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          if (_scores.length > 1)
            Wrap(
              spacing: S.x2,
              runSpacing: S.x2,
              children: [
                for (final s in _scores)
                  PickPill(
                    s.label(l),
                    picked: s == _score,
                    onTap: () => _pick(s),
                  ),
              ],
            ),
          const SizedBox(height: S.x2),
          ExcludeSemantics(
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        m.narrowWeekdays[(first + i) % 7],
                        style: F.over.copyWith(color: p.ink3),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: S.x1),
          // Always six weeks, so the arrows stay under the finger.
          for (var week = 0; week < 6; week++)
            Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: switch (week * 7 + i - lead + 1) {
                      final n when n >= 1 && n <= length => _cell(
                        c,
                        DateTime(_month.year, _month.month, n),
                        have,
                      ),
                      _ => _DayCell.gap(c),
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _cell(BuildContext c, DateTime date, Set<String> have) {
    final id = dayLabelOf(date);
    final today = dayLabelOf(_now);
    final stored = have.contains(id) || id == today;
    final rings = _rings[_score];
    return _DayCell(
      date,
      score: _score,
      ring: stored && rings != null ? rings[id] : null,
      future: id.compareTo(today) > 0,
      shown: id == (widget.day ?? today),
      onTap: stored ? () => Navigator.of(c).pop(id) : null,
    );
  }
}

/// One day: its ring over its number.
class _DayCell extends StatelessWidget {
  final DateTime date;
  final DayScore score;
  final DayRing? ring;
  final bool future, shown;
  final VoidCallback? onTap;
  const _DayCell(
    this.date, {
    required this.score,
    required this.ring,
    required this.future,
    required this.shown,
    required this.onTap,
  });

  static const _ring = 30.0;

  static double _numberHeight(BuildContext c) => MediaQuery.textScalerOf(
    c,
  ).clamp(maxScaleFactor: 1.6).scale(F.cap.fontSize! * F.cap.height!);

  static Widget gap(BuildContext c) =>
      SizedBox(height: _ring + _numberHeight(c) + 16);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final ring = this.ring;
    final ground = shown ? p.card2 : p.card;
    return Semantics(
      container: true,
      selected: shown,
      enabled: onTap != null,
      child: Pressable(
        onTap: onTap,
        semanticLabel: [
          MaterialLocalizations.of(c).formatFullDate(date),
          if (ring != null)
            '${score.label(l)} ${score.spoken(ring.value)}'
          else if (!future && onTap == null)
            l?.homeNoDataThisDayTitle ?? 'No data for this day',
        ].join('. '),
        child: ExcludeSemantics(
          child: Container(
            height: _ring + _numberHeight(c) + 12,
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(color: ground, borderRadius: R.rLg),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox.square(
                  dimension: _ring,
                  child: future
                      ? null
                      : CustomPaint(
                          painter: Ring(
                            ring?.lap ?? 0,
                            p.mark(
                              ring == null
                                  ? score.color
                                  : score.colorOf(ring.value),
                            ),
                            p.track,
                            stroke: 4.5,
                            solid: true,
                            glass: true,
                            background: ground,
                          ),
                        ),
                ),
                const SizedBox(height: 3),
                SizedBox(
                  height: _numberHeight(c),
                  child: FittedBox(
                    child: Text(
                      '${date.day}',
                      style: F.cap.copyWith(
                        color: shown
                            ? p.on(C.green)
                            : onTap == null
                            ? p.ink3
                            : p.ink,
                        fontWeight: shown ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
