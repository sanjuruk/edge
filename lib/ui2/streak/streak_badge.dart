// streak_badge.dart: a workout award where the app shows one.
//
// The emblem is an [AwardHero]. This says which of its looks a place needs. The
// same badge is on Activity's line and the awards page.

import 'package:flutter/material.dart';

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

  const StreakBadge(
    this.tier, {
    super.key,
    required this.size,
    this.look = BadgeLook.earned,
    this.progress = 1,
  });

  @override
  Widget build(BuildContext c) {
    final need = tier.need;
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: AwardHero(
          tier: tier,
          size: size * 64 / 72,
          mode: switch (look) {
            // A small one stands still beside its text.
            BadgeLook.earned => size < 48 ? AwardMode.frozen : AwardMode.idle,
            _ => AwardMode.locked,
          },
          next: look == BadgeLook.next,
          warmth: look == BadgeLook.next
              ? lockWarmth((progress * need).round(), need)
              : 0,
        ),
      ),
    );
  }
}
