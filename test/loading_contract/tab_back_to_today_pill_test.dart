import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/skeleton/reading_actions.dart';
import 'package:openstrap_edge/ui2/theme.dart';

import '../support/loading_tabs_repo.dart';

// why: Home and Sleep share one reading action: the centred red refresh pill
// when the stored read fails, with real repository reads behind it. The way
// back to today is in the header (today_rings_still_test.dart) and in the day
// bar (day_nav_today_test.dart).
// catches: a bare left-aligned link, or a failure that keeps the calendar icon.
typedef Tab = ({String name, Widget screen, String Function(String) key});

final tabs = <Tab>[
  (name: 'Home', screen: const HomeScreen(hour: 9),
      key: (d) => 'home:$d'),
  (name: 'Sleep', screen: SleepDetail(day: loadingYesterday),
      key: (d) => 'sleep:$d'),
];

Color ink(WidgetTester t, Color accent) =>
    P.of(t.element(find.byType(ReadingActions))).on(accent);

void expectCentred(WidgetTester t) {
  final slot = t.getRect(find.byType(ReadingActions));
  final pill = t.getRect(find.descendant(
      of: find.byType(ReadingActions), matching: find.byType(TextButton)));
  expect(pill.center.dx, moreOrLessEquals(slot.center.dx, epsilon: 0.5));
}

void main() {
  for (final tab in tabs) {
    testWidgets('${tab.name}: a failed read turns the pill into a red retry',
        (t) async {
      final repo = LoadingTabsRepo();
      final app = await mountLoadingTab(t, repo, tab.screen);
      selectLoadingDay(t, loadingOlder);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      final failed = repo.hold(tab.key(loadingOlder));
      app.bumpInsights();
      await t.pump();
      failed.completeError(StateError('stored read unavailable'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      final scope = find.byType(ReadingActions);
      expect(find.descendant(of: scope,
          matching: find.byIcon(LucideIcons.calendarDays)), findsNothing);
      final icon = find.descendant(of: scope,
          matching: find.byIcon(LucideIcons.refreshCw));
      expect(icon, findsOneWidget);
      final red = ink(t, C.red);
      expect(t.widget<Icon>(icon).color, red);
      expect(t.renderObject<RenderParagraph>(find.descendant(
          of: scope, matching: find.text('Try again'))).text.style?.color, red);
      expectCentred(t);
      await t.pumpWidget(const SizedBox());
    });
  }
}
