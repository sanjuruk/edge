// streak_gallery_screens.dart: the gallery cases for the awards screens.
//
// The lead merges [streakScreensGalleryCases] into the component gallery, so
// the tile, the heat map, the share card and the sheet body are swept at every
// text scale like the rest of the grammar. Nothing here touches the database
// or Provider: the data is built from a fixed calendar with [buildStreak].

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/day_label.dart';
import '../../l10n/app_localizations.dart';
import '../theme.dart';
import 'streak_card.dart';
import 'streak_heatmap.dart';
import 'streak_logic.dart';
import 'streak_sheet.dart';
import 'streak_tile.dart';

/// A fixed "today" (a Saturday) so every case draws the same calendar.
const kStreakFixtureToday = '2026-12-19';

/// [total] finished workouts, [week] of them since Monday and the rest spread
/// over the weeks before. Built through [buildStreak], so the numbers are the
/// real rule's.
StreakData awardsFixture(int total, {int week = 3, int earned = -1}) {
  const today = kStreakFixtureToday;
  final weekday = DateTime.parse(today).weekday;
  final minutes = <String, int>{};
  final workouts = <String, int>{};
  void add(int back) {
    final label = dayLabelBefore(today, back)!;
    minutes[label] = 12 + (back * 17) % 70;
    workouts[label] = (workouts[label] ?? 0) + 1;
  }

  final now = math.min(week, total);
  for (var i = 0; i < now; i++) {
    add((i * 2) % weekday);
  }
  for (var i = 0; i < total - now; i++) {
    add(weekday + i * 5 ~/ 2);
  }
  return buildStreak(
    minutesByDay: minutes,
    workoutsByDay: workouts,
    today: today,
    weekday: weekday,
    earned: earned,
  );
}

/// The same child under another locale, to see long strings (German).
Widget _in(Locale locale, Widget child) => Localizations(
  locale: locale,
  delegates: const [
    AppLocalizations.delegate,
    DefaultWidgetsLocalizations.delegate,
  ],
  child: child,
);

/// The same child at a fixed text scale.
Widget _scaled(double scale, Widget child) => Builder(
  builder: (c) => MediaQuery(
    data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
    child: child,
  ),
);

Map<String, Widget> streakScreensGalleryCases() {
  final none = awardsFixture(0);
  final few = awardsFixture(4, week: 1);
  final some = awardsFixture(48);
  final quiet = awardsFixture(48, week: 0);
  final many = awardsFixture(1240, week: 5);
  void tap() {}
  return {
    'awards line, no workout': StreakLine(none, onTap: tap),
    'awards line, before the first award': StreakLine(few, onTap: tap),
    'awards line, a week with workouts': StreakLine(some, onTap: tap),
    'awards line, a week without': StreakLine(quiet, onTap: tap),
    'awards line, last award': StreakLine(many, onTap: tap),
    'awards line, long strings': _in(
      const Locale('de'),
      StreakLine(some, onTap: tap),
    ),
    'awards line, largest text': _scaled(3.1, StreakLine(some, onTap: tap)),
    'awards badge': Row(
      children: [
        StreakHomeBadge(few),
        const SizedBox(width: S.x4),
        StreakHomeBadge(some),
      ],
    ),
    'workout heat map, sheet': Builder(
      builder: (c) =>
          ColoredBox(color: P.of(c).card, child: StreakHeatMap(some)),
    ),
    'workout heat map, card': ColoredBox(
      color: C.n900,
      child: Padding(
        padding: const EdgeInsets.all(S.x4),
        child: StreakHeatMap(some, width: kHeatCardW, card: true),
      ),
    ),
    'awards card': StreakCard(some),
    'awards card, long strings': _in(const Locale('de'), StreakCard(many)),
    'awards page': Builder(
      builder: (c) => ColoredBox(
        color: P.of(c).card,
        child: Padding(
          padding: const EdgeInsets.all(S.x5),
          child: StreakSheetBody(some, onShare: (_) {}),
        ),
      ),
    ),
    'awards page, before the first award': Builder(
      builder: (c) => ColoredBox(
        color: P.of(c).card,
        child: Padding(
          padding: const EdgeInsets.all(S.x5),
          child: StreakSheetBody(few, onShare: (_) {}),
        ),
      ),
    ),
  };
}
