// streak_strings.dart: the words and number formats the award screens share.
//
// Pure presentation. Every string goes through AppLocalizations with an
// English fallback, so a widget built with no localizations (a bare test
// harness, a share card in the overlay) still reads.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/date_text.dart';
import 'award_tier.dart';

/// The award's display name: one word, translated per locale.
String awardTierName(AppLocalizations? l, AwardTier t) => switch (t) {
  AwardTier.spark => l?.streakTierSpark ?? 'Spark',
  AwardTier.fire => l?.streakTierFire ?? 'Fire',
  AwardTier.thunder => l?.streakTierThunder ?? 'Thunder',
  AwardTier.comet => l?.streakTierComet ?? 'Comet',
  AwardTier.phoenix => l?.streakTierPhoenix ?? 'Phoenix',
};

/// "48 workouts".
String workoutsText(AppLocalizations? l, int n) =>
    l?.welcomeWorkoutsCount(n) ?? (n == 1 ? '1 workout' : '$n workouts');

/// "3 workouts this week".
String workoutsThisWeekText(AppLocalizations? l, int n) =>
    l?.awardsThisWeek(n) ?? '${workoutsText(l, n)} this week';

/// "{tier} in {n} workouts": the next award and what is still to go.
String awardNextInText(AppLocalizations? l, AwardTier t, int left) =>
    l?.awardsNextIn(awardTierName(l, t), left) ??
    '${awardTierName(l, t)} in ${workoutsText(l, left)}';

/// "{n} of {need}".
String streakNextOfText(AppLocalizations? l, int n, int need) =>
    l?.streakNextOf(n, need) ?? '$n of $need';

/// Screen reader label of the award held and the workouts so far.
String awardHeldA11y(AppLocalizations? l, AwardTier t, int workouts) =>
    l?.awardsHeldA11y(awardTierName(l, t), workouts) ??
    '${awardTierName(l, t)} award. ${workoutsText(l, workouts)}.';

/// Locale code the date helpers want.
String streakLocaleOf(BuildContext c) =>
    AppLocalizations.of(c)?.localeName ??
    Localizations.localeOf(c).languageCode;

/// Abbreviated month name ("Jan") in the app's locale. Goes through
/// [localizedDate], which loads the date symbols on first use.
String streakMonthName(String code, DateTime d) =>
    localizedDate(d, code, pattern: 'MMM');

/// A numeral style held to the owner's letter-spacing floor of -0.02em. The
/// shipped F.n* numerals track tighter than that at the larger steps.
TextStyle streakNumStyle(TextStyle s) => s.copyWith(
  letterSpacing: math.max(s.letterSpacing ?? 0, -0.02 * s.fontSize!),
);
