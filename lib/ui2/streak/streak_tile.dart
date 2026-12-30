// streak_tile.dart: the Activity-tab streak tile and the Home badge.
//
// One Surface after the quick-start tiles. Three states:
//   none   no streak (0 days): an invitation, and what the first award takes.
//   open   the streak is alive and today has no workout yet.
//   done   today already has a workout.
// The mark is the award held, its ring filling toward the next one
// ([StreakHomeBadge]); "{tier} in {n} days" says the same in words.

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

class StreakTile extends StatelessWidget {
  final StreakData data;
  final VoidCallback? onTap;
  const StreakTile(this.data, {super.key, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final d = data;
    final none = d.days == 0;
    final next = d.next;
    final status = none
        ? (l?.streakNoneSub(awardTierName(l, AwardTier.spark), AwardTier.spark.days) ??
            'Do a workout today. At ${AwardTier.spark.days} days you earn Spark.')
        : d.doneToday
        ? (l?.streakDone ?? 'Done today')
        : (l?.streakOpen ?? 'Today still open');

    final invite = d.best > 0
        ? (l?.streakAgain ?? 'Start a new streak')
        : (l?.streakNone ?? 'Start your first streak');
    final title = none
        ? Text(
            invite,
            style: F.head.copyWith(color: p.ink),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          )
        : streakCount(c, d.days, F.n34);

    final statusLine = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!none && d.doneToday) ...[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(LucideIcons.check, size: 14, color: p.on(C.green)),
          ),
          const SizedBox(width: S.x1),
        ],
        Flexible(
          child: Text(
            status,
            style: F.cap.copyWith(color: p.ink2),
          ),
        ),
      ],
    );

    // One label for the whole tile; the pieces inside are excluded so a screen
    // reader says it once.
    final label = [
      if (none)
        invite
      else if (d.tier >= 0)
        streakTierA11y(l, AwardTier.values[d.tier], d.days)
      else
        streakDaysText(l, d.days),
      status,
      if (!none && next != null)
        streakLockedA11y(l, AwardTier.values[next.tier], d.days, next: true),
    ].join('. ');

    return Surface(
      onTap: onTap,
      semanticLabel: label,
      child: ExcludeSemantics(
        child: Row(
          children: [
            StreakHomeBadge(d, size: 52),
            const SizedBox(width: S.x4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  statusLine,
                  if (!none && next != null)
                    Text(
                      streakNextInText(
                          l, AwardTier.values[next.tier], next.left),
                      style: F.cap.copyWith(color: p.ink3),
                    ),
                ],
              ),
            ),
            const SizedBox(width: S.x2),
            Icon(LucideIcons.chevronRight, size: 20, color: p.ink3),
          ],
        ),
      ),
    );
  }
}

/// The number and its unit: "12 day streak". Side by side on a baseline, or
/// stacked where they do not fit one line.
/// [center] is for the streak screen, where they stand under the award.
Widget streakCount(
  BuildContext c,
  int days,
  TextStyle numStyle, {
  double gap = S.x2,
  bool center = false,
}) {
  final p = P.of(c);
  final number = Text(
    '$days',
    style: streakNumStyle(numStyle).copyWith(color: p.ink),
    maxLines: 1,
  );
  final unit = Text(
    AppLocalizations.of(c)?.streakUnit(days) ?? 'day streak',
    style: F.head.copyWith(color: p.ink),
    textAlign: center ? TextAlign.center : null,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
  );
  final stacked = Column(
    crossAxisAlignment:
        center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
    children: [
      FittedBox(fit: BoxFit.scaleDown, child: number),
      unit,
    ],
  );
  if (bigText(c)) return stacked;
  return LayoutBuilder(builder: (c, box) {
    final both = TextPainter(
      text: TextSpan(style: DefaultTextStyle.of(c).style, children: [
        TextSpan(text: number.data, style: number.style),
        TextSpan(text: unit.data, style: unit.style),
      ]),
      textDirection: Directionality.of(c),
      textScaler: MediaQuery.textScalerOf(c),
    )..layout();
    final fits = both.width + gap <= box.maxWidth;
    both.dispose();
    if (!fits) return stacked;
    return Row(
      mainAxisAlignment:
          center ? MainAxisAlignment.center : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [number, SizedBox(width: gap), unit],
    );
  });
}

/// The streak's mark, on Today's line, the Activity tile and the streak page:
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

/// Today's streak, one line under the numbers. [Fast]: it is drawn from the
/// workout list, which the load model behind the cards does not read.
class StreakHomeCard extends StatelessWidget {
  final StreakData data;
  final VoidCallback onTap;
  const StreakHomeCard(this.data, {super.key, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final title = l?.streakTitle ?? 'Streak';
    final unit =
        l?.streakDaysUnit(data.days) ?? (data.days == 1 ? 'day' : 'days');
    final sub = data.days == 0
        ? (l?.streakHomeNoneSub ?? 'Record a workout (not private) to start one')
        : data.doneToday
            ? (l?.streakDone ?? 'Done today')
            : (l?.streakOpen ?? 'Today still open');
    return Fast(
      child: Pressable(
        onTap: onTap,
        semanticLabel: '$title. ${data.days} $unit. $sub',
        child: Surface(
          pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x3),
          child: Row(children: [
            StreakHomeBadge(data),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The number goes under the word when there is no room beside.
                  Wrap(spacing: S.x2, children: [
                    Text(title, style: F.body.copyWith(color: p.ink)),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('${data.days}',
                          style: F.body.copyWith(
                              color: p.ink, fontWeight: FontWeight.w700)),
                      const SizedBox(width: S.x1),
                      Text(unit, style: F.body.copyWith(color: p.ink3)),
                    ]),
                  ]),
                  Text(sub, style: F.cap.copyWith(color: p.ink3)),
                ],
              ),
            ),
            Icon(LucideIcons.chevronRight, size: 17, color: p.ink3),
          ]),
        ),
      ),
    );
  }
}
