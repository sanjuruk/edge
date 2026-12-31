// streak_logic.dart: the workout awards as a pure function of the workouts.
//
// Rule: every finished workout counts, for good. An award is earned at a
// number of workouts, so a rest day costs nothing and there is no run to break.
// (Until Dec 2026 this was a streak of workout days, hence the file names.)
//
// The numbers are recomputed from sessions, so importing or adding a workout
// changes them. Only the highest award is stored, see streak_unlock_gate.dart.
// No dart:ui, no Flutter, no I/O.

import 'dart:math' as math;

import '../../data/day_label.dart';

/// Finished workouts that earn an award, in order.
const List<int> kAwardWorkouts = [7, 30, 60, 180, 365];

/// How many weeks the heat map looks back.
const int kStreakWeeks = 26;

/// Index of the award earned at [workouts], or -1 before the first.
int tierIndexOf(int workouts) =>
    kAwardWorkouts.lastIndexWhere((need) => workouts >= need);

/// Where the count stands against the next award.
class NextTier {
  /// Index of the next award.
  final int tier;

  /// Workouts it needs.
  final int need;

  /// Workouts still to go.
  final int left;

  /// How far the ring toward it is filled, 0..1.
  final double fraction;

  const NextTier(this.tier, this.need, this.left, this.fraction);
}

/// How warm the next locked tier's ember is, 0..0.85. Cold when far away, and
/// the last two workouts add a step (a coal about to catch). Uses the progress
/// toward the award's own count, not the bar's fraction.
double lockWarmth(int workouts, int need) {
  final left = need - workouts;
  if (left <= 0) return 0.85;
  final p = workouts / need;
  final w = 0.5 * p * p + (left == 1 ? 0.38 : (left == 2 ? 0.2 : 0));
  return w > 0.85 ? 0.85 : w;
}

/// The reduce-motion version of [lockWarmth]: fixed steps, nothing animates.
double lockWarmthStep(double warmth) {
  if (warmth <= 0) return 0;
  if (warmth < 0.12) return 0.08;
  if (warmth < 0.3) return 0.2;
  if (warmth < 0.5) return 0.38;
  if (warmth < 0.7) return 0.6;
  return 0.82;
}

/// Heat-map level for a day's workout minutes: 0 empty, 1 is 1-19 minutes,
/// 2 is 20-39, 3 is 40-59, 4 is 60 or more. Fixed, not relative to the user.
int heatLevelOf(int minutes) {
  if (minutes <= 0) return 0;
  if (minutes < 20) return 1;
  if (minutes < 40) return 2;
  if (minutes < 60) return 3;
  return 4;
}

/// Everything the line, page, heat map and share card read.
class StreakData {
  /// Finished workouts, ever.
  final int total;

  /// Finished workouts since Monday.
  final int thisWeek;

  /// Highest award earned (-1 before the first). Never lower than an award
  /// already given, also when workouts are deleted later.
  final int tier;

  /// Whether the workout that reached [tier] is from the last seven days. An
  /// older one was imported or added later: the award stands, without the
  /// celebration.
  final bool fresh;

  /// Workout minutes by local day label, for the last [kStreakWeeks] weeks.
  final Map<String, int> minutes;

  /// Local label of today.
  final String today;

  /// Days with a workout in the heat-map window, and the window's length in
  /// days (25 whole weeks plus the days of this week so far).
  final int activeDays;
  final int windowDays;

  /// Workouts in the window.
  final int workouts;

  const StreakData({
    required this.total,
    required this.thisWeek,
    required this.tier,
    this.fresh = false,
    required this.minutes,
    required this.today,
    required this.activeDays,
    required this.windowDays,
    required this.workouts,
  });

  /// Nothing done and nothing earned: the invitation.
  bool get isNew => total == 0 && tier < 0;

  /// The award after the highest one earned; null at the top.
  NextTier? get next {
    final i = tier + 1;
    if (i >= kAwardWorkouts.length) return null;
    final need = kAwardWorkouts[i];
    return NextTier(i, need, need - total, total / need);
  }
}

/// Builds [StreakData] from workout minutes keyed by local day label
/// ('YYYY-MM-DD') and the workout count per day. [today] is the local label
/// of today and [weekday] its weekday (Monday = 1). Days after [today] are
/// ignored. [earned] is the highest award given before, -1 for none.
StreakData buildStreak({
  required Map<String, int> minutesByDay,
  required Map<String, int> workoutsByDay,
  required String today,
  required int weekday,
  int earned = -1,
}) {
  final windowDays = (kStreakWeeks - 1) * 7 + weekday;
  final windowStart = dayLabelBefore(today, windowDays - 1)!;
  final monday = dayLabelBefore(today, weekday - 1)!;
  bool within(String day, String from) =>
      day.compareTo(from) >= 0 && day.compareTo(today) <= 0;
  var total = 0, week = 0, active = 0, inWindow = 0;
  workoutsByDay.forEach((day, n) {
    if (n <= 0 || day.compareTo(today) > 0) return;
    total += n;
    if (within(day, monday)) week += n;
    if (within(day, windowStart)) {
      active++;
      inWindow += n;
    }
  });
  // The day of the workout that reached the award, oldest first.
  var fresh = false;
  final reached = tierIndexOf(total);
  if (reached >= 0) {
    final weekAgo = dayLabelBefore(today, 6)!;
    var n = 0;
    for (final day in workoutsByDay.keys.toList()..sort()) {
      n += math.max(0, workoutsByDay[day]!);
      if (n < kAwardWorkouts[reached]) continue;
      fresh = within(day, weekAgo);
      break;
    }
  }
  return StreakData(
    total: total,
    thisWeek: week,
    tier: math.max(reached, earned),
    fresh: fresh,
    minutes: {
      for (final e in minutesByDay.entries)
        if (within(e.key, windowStart)) e.key: e.value,
    },
    today: today,
    activeDays: active,
    windowDays: windowDays,
    workouts: inWindow,
  );
}
