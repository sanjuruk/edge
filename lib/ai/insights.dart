// What moved over the last few days, and one thing to do about it. PURE.
//
// The nightly sweep judges ONE day against its history. This judges a RUN: the
// same reading outside the person's own usual on every one of the last few
// days. One odd night is noise and stays silent here.
//
// Nothing is computed that the app does not already store, nothing needs an AI
// provider, and no line names a cause. An empty list is the normal answer.

import 'dart:math' as math;

import '../data/day_label.dart';
import 'nightly_sweep.dart' show sweepMedian;

enum InsightKind {
  restingHrUp,
  hrvDown,
  breathingUp,
  sleepShort,
  sleepLate,
  strainUp,
  stepsDown,
  restingHrDown,
  hrvUp,
}

enum InsightAdvice {
  easyToday,
  easierSoon,

  /// Carries the plan's own bedtime when there is one.
  bed,
  walk,
  keepGoing,
  watch,
}

class Insight {
  const Insight(this.kind, this.change, this.days, this.advice);

  final InsightKind kind;

  /// How far from the usual, always positive, in the metric's own unit
  /// (minutes for the sleep kinds).
  final double change;

  /// How many days it has been so.
  final int days;

  /// Null when a stronger line on the same list already gives it.
  final InsightAdvice? advice;
}

/// The days a run must hold before it is said.
const int kInsightRun = 3;

/// Good news waits longer: it asks for nothing, so it has to be sure.
const int kInsightGoodRun = 5;

/// The most recent days are never part of the usual they are judged against.
const int _held = 7;
const int _usualWindow = 42;
const int _usualMin = 14;

typedef DayValues = Map<String, double>;

String _back(String day, int n) {
  final d = DateTime.parse(day);
  return dayLabelOf(DateTime(d.year, d.month, d.day - n));
}

({double middle, double spread})? _usual(DayValues v, String last) {
  final h = [
    for (var i = _held; i < _held + _usualWindow; i++) ?v[_back(last, i)],
  ];
  if (h.length < _usualMin) return null;
  final m = sweepMedian(h);
  return (
    middle: m,
    spread: 1.4826 * sweepMedian([for (final x in h) (x - m).abs()]),
  );
}

/// The run ending on [last] that sits past the usual by more than its own
/// spread and more than [least], every day. A missing day ends it.
({double change, int days, double strength})? _run(
  DayValues? v,
  String last, {
  required bool up,
  required double Function(double usual) least,
  int days = kInsightRun,
}) {
  if (v == null) return null;
  final u = _usual(v, last);
  if (u == null) return null;
  final bar = math.max(u.spread, least(u.middle));
  if (bar <= 0) return null;
  final off = <double>[];
  for (var i = 0; i < _held; i++) {
    final x = v[_back(last, i)];
    if (x == null) break;
    final d = up ? x - u.middle : u.middle - x;
    if (d < bar) break;
    off.add(d);
  }
  if (off.length < days) return null;
  final mean = off.reduce((a, b) => a + b) / off.length;
  return (change: mean, days: off.length, strength: mean / bar);
}

/// At most one insight each about the body, sleep and activity, strongest
/// first; good news only when there is nothing else.
///
/// [series] is keyed by stored series key (`rhr`, `rmssd`, …), day label to
/// value. [recoveryTier] is Today's own band, 0 (rest) to 3, so the advice can
/// never argue with the headline above it. [quiet] kinds are left out: the
/// screen already says them, or the day answers them. [scores] false is Vitals
/// only.
List<Insight> findInsights(
  Map<String, DayValues> series, {
  required String today,
  int? recoveryTier,
  bool evening = false,
  bool scores = true,
  Set<InsightKind> quiet = const {},
}) {
  final yesterday = _back(today, 1);
  ({Insight insight, double strength})? best(
      List<(InsightKind, ({double change, int days, double strength})?)> of,
      InsightAdvice advice) {
    ({Insight insight, double strength})? top;
    for (final (kind, r) in of) {
      if (r == null || quiet.contains(kind)) continue;
      if (top == null || r.strength > top.strength) {
        top = (
          insight: Insight(kind, r.change, r.days, advice),
          strength: r.strength,
        );
      }
    }
    return top;
  }

  final easy = recoveryTier != null && recoveryTier <= 1;
  final sleep = best([
    (
      InsightKind.sleepShort,
      _run(series['tst_min'], today, up: false, least: (_) => 40),
    ),
    (
      InsightKind.sleepLate,
      _run(
          series['sleep_onset_sec']?.map((d, s) => MapEntry(d, s / 60)), today,
          up: true, least: (_) => 40),
    ),
  ], InsightAdvice.bed);
  final body = best([
    (
      InsightKind.restingHrUp,
      _run(series['rhr'], today, up: true, least: (_) => 3),
    ),
    (
      InsightKind.hrvDown,
      _run(series['rmssd'], today, up: false, least: (u) => u * .1),
    ),
    (
      InsightKind.breathingUp,
      _run(series['resp_rate'], today, up: true, least: (_) => .7),
    ),
  ],
      !scores
          ? InsightAdvice.watch
          : easy && !evening
              ? InsightAdvice.easyToday
              // Said once: the sleep line already sends them to bed.
              : sleep == null
                  ? InsightAdvice.bed
                  : InsightAdvice.watch);
  final active = best([
    // Today is still being counted, so these end yesterday.
    if (scores)
      (
        InsightKind.strainUp,
        _run(series['strain'], yesterday, up: true, least: (_) => 2),
      ),
    // Steps are optional on a rest day, and the plan says so. In the evening
    // there is no day left to walk in.
    if (recoveryTier != 0 && !evening)
      (
        InsightKind.stepsDown,
        _run(series['steps'], yesterday,
            up: false, least: (u) => math.max(1500, u * .25)),
      ),
  ], InsightAdvice.walk);

  final out = [?sleep, ?body, ?active]
    ..sort((a, b) => b.strength.compareTo(a.strength));
  if (out.isNotEmpty) {
    final said = <InsightAdvice>{};
    return [
      for (final (:insight, strength: _) in out)
        () {
          final advice = insight.kind != InsightKind.strainUp
              ? insight.advice
              : easy && !evening
                  ? InsightAdvice.easyToday
                  : InsightAdvice.easierSoon;
          return Insight(insight.kind, insight.change, insight.days,
              said.add(advice!) ? advice : null);
        }(),
    ];
  }
  final good = best([
    (
      InsightKind.restingHrDown,
      _run(series['rhr'], today,
          up: false, least: (_) => 2, days: kInsightGoodRun),
    ),
    (
      InsightKind.hrvUp,
      _run(series['rmssd'], today,
          up: true, least: (u) => u * .1, days: kInsightGoodRun),
    ),
  ], InsightAdvice.keepGoing);
  return [?good?.insight];
}
