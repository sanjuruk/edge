// The award on its line and page: what the mark says, the invitation, and the
// celebration.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/ui2/streak/award_hero.dart';
import 'package:openstrap_edge/ui2/streak/award_tier.dart';
import 'package:openstrap_edge/ui2/streak/streak_badge.dart';
import 'package:openstrap_edge/ui2/streak/streak_gallery_screens.dart';
import 'package:openstrap_edge/ui2/streak/streak_logic.dart';
import 'package:openstrap_edge/ui2/streak/streak_sheet.dart';
import 'package:openstrap_edge/ui2/streak/streak_tile.dart';
import 'package:openstrap_edge/ui2/streak/streak_unlock_sheet.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import '../support/bundled_fonts.dart';

Widget _app(Widget w, {bool still = false}) => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Scaffold(body: Center(child: w)),
      ),
    );

StreakBadge _badge(WidgetTester t) =>
    t.widget<StreakBadge>(find.byType(StreakBadge));

AwardHero _emblem(WidgetTester t) => t.widget<AwardHero>(find.byType(AwardHero));

void main() {
  setUpAll(loadFonts);

  testWidgets('the emblem is the award held or the next one, the corner is today',
      (t) async {
    Future<void> at(int run, bool done) => t.pumpWidget(_app(StreakHomeBadge(
        streakFixture(run: run, doneToday: done, history: false))));
    await at(0, false);
    expect((_badge(t).look, _badge(t).progress, _badge(t).today),
        (BadgeLook.next, 0, null));
    expect((_emblem(t).mode, _emblem(t).warmth), (AwardMode.locked, 0));
    await at(5, false);
    expect((_badge(t).tier, _badge(t).look, _badge(t).progress, _badge(t).today),
        (AwardTier.spark, BadgeLook.next, 5 / 7, false));
    expect(_emblem(t).next, isTrue);
    expect(_emblem(t).warmth, lockWarmth(5, 7));
    await at(12, true);
    expect((_badge(t).tier, _badge(t).look, _badge(t).progress, _badge(t).today),
        (AwardTier.spark, BadgeLook.earned, 12 / 30, true));
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    // Beside a line of text it stands still.
    expect(_emblem(t).mode, AwardMode.frozen);
    await at(400, true);
    expect((_badge(t).tier, _badge(t).progress), (AwardTier.phoenix, 1));
  });

  testWidgets('after a streak has ended the line invites to a new one',
      (t) async {
    final d = buildStreak(
      minutesByDay: {for (final n in ['01', '02', '03']) '2026-12-$n': 30},
      workoutsByDay: {for (final n in ['01', '02', '03']) '2026-12-$n': 1},
      today: '2026-12-19',
      weekday: 6,
    );
    expect((d.days, d.best), (0, 3));
    await t.pumpWidget(_app(StreakLine(d)));
    expect(find.text('Start a new streak'), findsOneWidget);
    expect(find.text('Start your first streak'), findsNothing);
  });

  testWidgets('the streak page: whole words on a narrow phone, an invitation at 0',
      (t) async {
    for (final (width, scale) in [(390.0, 1.0), (360.0, 1.3), (320.0, 1.3)]) {
      for (final run in [9, 365]) {
        await t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: width - 32,
                  child: StreakSheetBody(streakFixture(run: run)),
                ),
              ),
            ),
          ),
        ));
        final why = '$run at $width, $scale';
        expect(t.getSize(find.text('day streak')).height,
            lessThan(F.head.fontSize! * scale * 2),
            reason: why);
        expect(t.takeException(), isNull, reason: why);
      }
    }
    await t.pumpWidget(_app(SingleChildScrollView(
        child: StreakSheetBody(streakFixture(run: 0, history: false)))));
    expect(find.text('Do a workout today. At 7 days you earn Spark.'),
        findsOneWidget);
    expect(find.text('Today still open'), findsNothing);
  });

  Widget sheet() => StreakUnlockSheet(
      tier: AwardTier.fire, days: 30, next: nextTierOf(30), onDone: () {});

  testWidgets('the celebration names the award', (t) async {
    await t.pumpWidget(_app(sheet()));
    await t.pump(const Duration(seconds: 4));
    expect(find.text('Fire'), findsOneWidget);
    expect(find.text('Done').hitTestable(), findsOneWidget);
  });

  testWidgets('with reduced motion it opens finished', (t) async {
    await t.pumpWidget(_app(sheet(), still: true));
    expect(find.text('Fire'), findsOneWidget);
    expect(find.text('Done').hitTestable(), findsOneWidget);
    await t.pump(const Duration(milliseconds: 20));
    expect(t.binding.hasScheduledFrame, isFalse);
  });
}
