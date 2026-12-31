// The award in a ring: what the mark says, the invitation, and the celebration.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/streak/award_tier.dart';
import 'package:openstrap_edge/ui2/streak/streak_badge.dart';
import 'package:openstrap_edge/ui2/streak/streak_gallery_screens.dart';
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

StreakBadgePainter _painter(WidgetTester t) => t
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((p) => p.painter)
    .whereType<StreakBadgePainter>()
    .single;

void main() {
  setUpAll(loadFonts);

  testWidgets('the ring runs toward the next award', (t) async {
    Future<void> at(int total, {int earned = -1}) => t.pumpWidget(
        _app(StreakHomeBadge(awardsFixture(total, earned: earned))));
    for (final (total, earned, want) in [
      (0, -1, (AwardTier.spark, BadgeLook.next, 0.0)),
      (5, -1, (AwardTier.spark, BadgeLook.next, 5 / 7)),
      (12, -1, (AwardTier.spark, BadgeLook.earned, 12 / 30)),
      (12, 1, (AwardTier.fire, BadgeLook.earned, 12 / 60)),
      (400, -1, (AwardTier.phoenix, BadgeLook.earned, 1.0)),
    ]) {
      await at(total, earned: earned);
      expect((_badge(t).tier, _badge(t).look, _badge(t).progress), want);
    }
  });

  testWidgets('the awards page: whole words on a narrow phone, an invitation at 0',
      (t) async {
    for (final (width, scale) in [(390.0, 1.0), (360.0, 1.3), (320.0, 1.3)]) {
      for (final total in [9, 1365]) {
        await t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: width - 32,
                  child: StreakSheetBody(awardsFixture(total)),
                ),
              ),
            ),
          ),
        ));
        final why = '$total at $width, $scale';
        expect(t.getSize(find.text('workouts')).height,
            lessThan(F.head.fontSize! * scale * 2),
            reason: why);
        expect(t.takeException(), isNull, reason: why);
      }
    }
    await t.pumpWidget(_app(SingleChildScrollView(
        child: StreakSheetBody(awardsFixture(0)))));
    expect(find.text('7 workouts earn you Spark.'), findsOneWidget);
  });

  Widget sheet() => StreakUnlockSheet(
      tier: AwardTier.fire,
      workouts: 30,
      next: awardsFixture(30).next,
      onDone: () {});

  testWidgets('the celebration closes the ring, lights the award and stops',
      (t) async {
    await t.pumpWidget(_app(sheet()));
    expect((_painter(t).progress, _painter(t).lit), (0, 0));
    await t.pump(const Duration(milliseconds: 500));
    expect(_painter(t).progress, inExclusiveRange(0, 1));
    expect(_painter(t).lit, 0);
    await t.pump(const Duration(milliseconds: 1000));
    expect((_painter(t).progress, _painter(t).lit), (1, 1));
    // The award is named, not only drawn.
    expect(find.text('Fire'), findsOneWidget);
    // Nothing keeps drawing once it is over.
    await t.pump(const Duration(milliseconds: 1300));
    await t.pump();
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a tap on the badge jumps to the end', (t) async {
    await t.pumpWidget(_app(sheet()));
    await t.pump(const Duration(milliseconds: 100));
    await t.tapAt(t.getCenter(find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is StreakBadgePainter)));
    await t.pump(const Duration(milliseconds: 20));
    await t.pump();
    expect((_painter(t).progress, _painter(t).lit), (1, 1));
  });

  testWidgets('with reduced motion it opens finished', (t) async {
    await t.pumpWidget(_app(sheet(), still: true));
    expect((_painter(t).progress, _painter(t).lit), (1, 1));
    expect(find.text('Done').hitTestable(), findsOneWidget);
    await t.pump(const Duration(milliseconds: 20));
    expect(t.binding.hasScheduledFrame, isFalse);
  });
}
