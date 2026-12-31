// streak_badge.dart: a streak award where the app shows one: its emblem, and
// today's mark at the corner.
//
// The emblem is an [AwardHero]. This says which of its looks a place needs. The
// same badge is on Activity's line and the streak page.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme.dart';
import 'award_hero.dart';
import 'award_tier.dart';
import 'streak_logic.dart';

/// How an award is drawn: earned, the next one to earn, or further away.
enum BadgeLook { earned, next, locked }

class StreakBadge extends StatelessWidget {
  final AwardTier tier;

  /// The height, and the width of its place. The emblem is a little narrower.
  final double size;
  final BadgeLook look;

  /// How far the next award is, 0 to 1. Its ember glows warmer with it.
  final double progress;

  /// Today's mark at the corner: ticked, still open, or none when null.
  final bool? today;

  const StreakBadge(
    this.tier, {
    super.key,
    required this.size,
    this.look = BadgeLook.earned,
    this.progress = 1,
    this.today,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final need = tier.days;
    final dot = math.max(12.0, size * .34);
    final done = today ?? false;
    return SizedBox.square(
      dimension: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Center(
            child: AwardHero(
              tier: tier,
              size: size * 64 / 72,
              mode: switch (look) {
                // A small one stands still beside its text.
                BadgeLook.earned =>
                  size < 48 ? AwardMode.frozen : AwardMode.idle,
                _ => AwardMode.locked,
              },
              next: look == BadgeLook.next,
              warmth: look == BadgeLook.next
                  ? lockWarmth((progress * need).round(), need)
                  : 0,
            ),
          ),
        ),
        if (today != null)
          PositionedDirectional(
            end: -dot * .22,
            bottom: -dot * .22,
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? p.mark(C.green) : p.card,
                border: Border.all(
                    color: done ? p.card : p.ink3, width: dot * .1),
              ),
              child: done
                  ? Icon(LucideIcons.check, size: dot * .62, color: p.card)
                  : null,
            ),
          ),
      ]),
    );
  }
}
