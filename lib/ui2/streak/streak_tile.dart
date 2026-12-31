// streak_tile.dart: the awards' one line on the Activity tab, and their mark.
//
// A side note under the sessions: the award held in its ring and "3 workouts
// this week". How far the next award is stands on the page behind it
// ([openStreak]).

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../grammar.dart';
import '../skeleton/shown.dart';
import '../theme.dart';
import 'award_tier.dart';
import 'streak_badge.dart';
import 'streak_logic.dart';
import 'streak_strings.dart';

/// [Fast]: it is drawn from the workout list, which the load model behind the
/// cards does not read.
class StreakLine extends StatelessWidget {
  final StreakData data;
  final VoidCallback? onTap;
  const StreakLine(this.data, {super.key, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final d = data;
    // A week that has only begun shows the count so far, not a zero.
    final text = d.isNew
        ? (l?.awardsNone ?? 'Earn your first award')
        : d.thisWeek > 0
            ? workoutsThisWeekText(l, d.thisWeek)
            : workoutsText(l, d.total);
    return Fast(
      child: Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
        onTap: onTap,
        // The badge says the rest without words.
        semanticLabel: [
          text,
          if (AwardTier.at(d.tier) case final tier?) awardTierName(l, tier),
        ].join('. '),
        child: ExcludeSemantics(
          child: Row(children: [
            StreakHomeBadge(d),
            const SizedBox(width: S.x3),
            Expanded(child: Text(text, style: F.body.copyWith(color: p.ink))),
            const SizedBox(width: S.x2),
            Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
          ]),
        ),
      ),
    );
  }
}

/// The mark on Activity's line and the awards page: the award held, or the
/// first one still open. Its ring fills toward the next award.
class StreakHomeBadge extends StatelessWidget {
  final StreakData data;
  final double size;
  const StreakHomeBadge(this.data, {super.key, this.size = 30});

  @override
  Widget build(BuildContext c) {
    final next = data.next;
    return ExcludeSemantics(
      child: StreakBadge(
        AwardTier.at(data.tier) ?? AwardTier.spark,
        size: size,
        look: data.tier < 0 ? BadgeLook.next : BadgeLook.earned,
        progress: next?.fraction ?? 1,
      ),
    );
  }
}
