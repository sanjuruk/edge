// The awards are a pushed page with the app's back bar, not a bottom sheet:
// a sheet that fills a tall scroll view cannot be swiped away.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/streak/award_tier.dart';
import 'package:openstrap_edge/ui2/streak/streak_badge.dart';
import 'package:openstrap_edge/ui2/streak/streak_gallery_screens.dart';
import 'package:openstrap_edge/ui2/streak/streak_logic.dart';
import 'package:openstrap_edge/ui2/streak/streak_sheet.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

StreakData _run(int total) => awardsFixture(total);

Future<void> _open(WidgetTester t, StreakData d, {double textScale = 1}) async {
  await t.pumpWidget(MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: buildTheme(Brightness.light),
    builder: (c, child) => MediaQuery(
      data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Builder(
      builder: (c) => Scaffold(
        body: TextButton(onPressed: () => openStreak(c, d), child: const Text('open')),
      ),
    ),
  ));
  await t.tap(find.text('open'));
  await _settle(t);
}

// The emblems move for as long as they show, so the page never "settles": pump
// the route transition by time instead.
Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 700));
}

void main() {
  testWidgets('opens as a page with a back button, and back returns', (t) async {
    await _open(t, _run(40));
    expect(find.byType(StreakScreen), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byIcon(LucideIcons.arrowLeft), findsOneWidget);
    await t.tap(find.byIcon(LucideIcons.arrowLeft));
    await _settle(t);
    expect(find.byType(StreakScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('the share icon shows once a tier is held, not before', (t) async {
    await _open(t, _run(40));
    expect(find.byIcon(LucideIcons.share), findsOneWidget);
    await t.tap(find.byIcon(LucideIcons.arrowLeft));
    await _settle(t);
    await _open(t, _run(3));
    expect(find.byIcon(LucideIcons.share), findsNothing);
  });

  void screen(WidgetTester t, Size size) {
    t.view.physicalSize = size * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  for (final total in [40, 3]) {
    testWidgets('$total workouts: the award, centred, above the count',
        (t) async {
      screen(t, const Size(390, 844));
      await _open(t, _run(total));
      final box = t.getRect(find.byType(StreakBadge).first);
      final badge = t.widget<StreakBadge>(find.byType(StreakBadge).first);
      expect(badge.tier, total == 40 ? AwardTier.fire : AwardTier.spark);
      expect(badge.look, total == 40 ? BadgeLook.earned : BadgeLook.next);
      expect(badge.progress, closeTo(total == 40 ? 40 / 60 : 3 / 7, 1e-9));
      expect(box.center.dx, closeTo(195, .5));
      expect(t.getTopLeft(find.text('$total').first).dy, greaterThan(box.bottom));
      // And one for each tier on the shelf.
      expect(
          find.byType(StreakBadge), findsNWidgets(1 + AwardTier.values.length));
    });
  }

  for (final (name, size) in [
    ('320 wide', const Size(320, 568)),
    ('a phone on its side', const Size(844, 390)),
  ]) {
    testWidgets('$name with large text: nothing overflows, the end is reachable',
        (t) async {
      screen(t, size);
      await _open(t, _run(40), textScale: 3.1);
      expect(t.takeException(), isNull);
      final page = t
          .state<ScrollableState>(find
              .descendant(
                  of: find.byType(StreakScreen),
                  matching: find.byType(Scrollable))
              .first)
          .position;
      expect(page.maxScrollExtent, greaterThan(0));
      page.jumpTo(page.maxScrollExtent);
      await t.pump();
      expect(t.takeException(), isNull);
      expect(t.getRect(find.byType(StreakSheetBody)).bottom,
          lessThanOrEqualTo(size.height));
    });
  }
}
