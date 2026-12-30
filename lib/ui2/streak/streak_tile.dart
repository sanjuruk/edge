// streak_tile.dart: the streak's one line on the Activity tab, and its mark.
//
// A side note under the sessions: the award held in its ring, with today's
// tick, and "12 day streak". How far the next award is, and what a streak
// takes, are on the page behind it ([openStreak]).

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
    final text = d.days > 0
        ? streakDaysText(l, d.days)
        : d.best > 0
            ? (l?.streakAgain ?? 'Start a new streak')
            : (l?.streakNone ?? 'Start your first streak');
    return Fast(
      child: Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
        onTap: onTap,
        // The badge says the rest without words.
        semanticLabel: [
          d.tier < 0
              ? text
              : streakTierA11y(l, AwardTier.values[d.tier], d.days),
          if (d.days > 0)
            d.doneToday
                ? (l?.streakDone ?? 'Done today')
                : (l?.streakOpen ?? 'Today still open'),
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

/// The streak's mark, on Activity's line and the streak page:
/// the award held, or the first one still open, with today's tick.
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
        progress: next == null ? 1 : data.days / next.need,
        today: data.days == 0 ? null : data.doneToday,
      ),
    );
  }
}
