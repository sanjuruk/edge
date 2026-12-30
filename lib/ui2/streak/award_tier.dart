// award_tier.dart: the five workout awards, in order.
//
// Every tier subject is a nature element or creature. The workouts they take
// come from kAwardWorkouts so the ladder lives in one place.

import 'streak_logic.dart';

enum AwardTier {
  spark,
  fire,
  thunder,
  comet,
  phoenix;

  /// Finished workouts that earn this award.
  int get need => kAwardWorkouts[index];

  /// The tier at [i], or null when [i] is -1 (no award yet).
  static AwardTier? at(int i) => i < 0 ? null : values[i];
}
