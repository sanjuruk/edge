// streak_gallery_award.dart: gallery cases for the five streak awards.
//
// One case per award and theme: locked, next, earned, and earned with today's
// mark at the two sizes the app uses. Nothing here reads a database or Provider.

import 'package:flutter/material.dart';

import '../theme.dart';
import 'award_tier.dart';
import 'streak_badge.dart';

Map<String, Widget> awardGalleryCases() => {
  for (final t in AwardTier.values)
    for (final dark in [false, true])
      'award_${t.name}_${dark ? 'dark' : 'light'}': _case(t, dark),
};

Widget _case(AwardTier t, bool dark) => Theme(
  data: buildTheme(dark ? Brightness.dark : Brightness.light),
  child: Builder(
    builder: (c) => Container(
      color: P.of(c).card,
      padding: const EdgeInsets.all(S.x2),
      child: Wrap(
        spacing: S.x3,
        runSpacing: S.x3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          StreakBadge(t, size: 60, look: BadgeLook.locked),
          StreakBadge(t, size: 60, look: BadgeLook.next, progress: .6),
          StreakBadge(t, size: 60),
          StreakBadge(t, size: 52, progress: .4, today: true),
          StreakBadge(t, size: 30, progress: .4, today: false),
        ],
      ),
    ),
  ),
);
