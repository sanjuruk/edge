// streak_loader.dart: reads the stored workouts and counts them.
//
// One narrow query (LocalRepository.workoutStartsForStreak), grouped by LOCAL calendar
// day with the same helper the rest of the day model uses. Calendar days, not
// the journal's "Day rolls over at" setting: the Activity tab's week strip and
// the strain days follow the calendar too, so the count agrees with them.

import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import 'streak_logic.dart';
import 'streak_unlock_gate.dart';

/// Builds [StreakData] from raw workout starts. Pure, so it is testable
/// without a database. A workout counts as at least one minute so a counted
/// day never shows as an empty heat-map cell.
StreakData streakFromStarts(
  Iterable<({int startTs, int? minutes})> starts, {
  DateTime? now,
  int earned = -1,
}) {
  final at = now ?? DateTime.now();
  final minutes = <String, int>{};
  final workouts = <String, int>{};
  // The same workout recorded twice, by the band and by another app or watch,
  // counts once: it starts before the one counted last was half over.
  var lastStart = 0, lastEnd = 0;
  for (final w in starts.toList()
    ..sort((a, b) => a.startTs.compareTo(b.startTs))) {
    final day = dayLabelOf(DateTime.fromMillisecondsSinceEpoch(w.startTs * 1000));
    final m = (w.minutes ?? 0) < 1 ? 1 : w.minutes!;
    minutes[day] = (minutes[day] ?? 0) + m;
    final end = w.startTs + m * 60;
    if (w.startTs < (lastStart + lastEnd) / 2) {
      if (end > lastEnd) lastEnd = end;
      continue;
    }
    lastStart = w.startTs;
    lastEnd = end;
    workouts[day] = (workouts[day] ?? 0) + 1;
  }
  return buildStreak(
    minutesByDay: minutes,
    workoutsByDay: workouts,
    today: todayLabel(at),
    weekday: at.weekday,
    earned: earned,
  );
}

/// The awards as they stand now, or null when there is no repository or it
/// cannot be read (the line then stays out of the way rather than showing a
/// wrong zero). Reads through [repo], never the database directly, so a screen
/// handed a fake repository stays out of storage.
Future<StreakData?> loadStreak(LocalRepository? repo, {DateTime? now}) async {
  if (repo == null) return null;
  try {
    return streakFromStarts(await repo.workoutStartsForStreak(),
        now: now, earned: earnedAward());
  } catch (_) {
    return null;
  }
}
