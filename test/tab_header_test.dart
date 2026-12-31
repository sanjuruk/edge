// One header on every tab: the profile stays put when the tab changes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/guide_r2_scenes.dart' show r2OpenDb;
import 'support/live_guide_harness.dart';

void main() {
  setUpAll(() => r2OpenDb('tab_header_test.db'));

  testWidgets('the profile button has one place on every tab', (t) async {
    tolerateKnownNextOverflows();
    final app = await pumpLiveGuideApp(t);
    await settleLiveGuide(t);
    final button = find.byType(ProfileButton).hitTestable();
    final home = t.getRect(button);
    for (final tab in ['Activity', 'Health']) {
      await t.tap(find.text(tab).last);
      await settleLiveGuide(t);
      expect(t.getRect(button), home, reason: tab);
    }
    app.dispose();
  });

  Widget host(double scale, Widget child) => MaterialApp(
        theme: buildTheme(Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 358, child: child),
            ),
          ),
        ),
      );

  testWidgets('a long greeting loses "Good", then the name; nothing moves',
      (t) async {
    Future<(Rect, double)> at(String line) async {
      await t.pumpWidget(host(
          1,
          TabHeader('Today',
              line: line,
              shorts: [line.replaceFirst('Good m', 'M'), 'Good day'],
              onTap: () {},
              actions: const SizedBox(
                  key: ValueKey('a'), width: 140, height: 44))));
      expect(t.takeException(), isNull);
      return (
        t.getRect(find.byKey(const ValueKey('a'))),
        t.getSize(find.byType(TabHeader)).height
      );
    }

    final short = await at('Hello');
    // The test font is a square a letter, so about 20 letters fit.
    expect(await at('Good morning, Alex'), short);
    expect(find.text('Good morning, Alex'), findsOneWidget);
    expect(await at('Good morning, Alexander'), short);
    expect(find.text('Morning, Alexander'), findsOneWidget);
    expect(await at('Good morning, Maximiliana-Konstantina'), short);
    expect(find.text('Good day'), findsOneWidget);
  });

  testWidgets('the day opens, and says so; a day with nowhere to go does not',
      (t) async {
    final semantics = t.ensureSemantics();
    var taps = 0;
    Widget header(VoidCallback? onTap) => host(
        1,
        TabHeader('Today',
            line: 'Health',
            onTap: onTap,
            tapLabel: 'Choose a day. Showing Today',
            actions: const SizedBox(width: 44, height: 44)));
    await t.pumpWidget(header(() => taps++));
    await t.tap(find.bySemanticsLabel('Choose a day. Showing Today'));
    expect(taps, 1);
    await t.pumpWidget(header(null));
    expect(find.bySemanticsLabel('Choose a day. Showing Today'), findsNothing);
    expect(find.text('Today'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a day with nowhere to go is not read as part of the button',
      (t) async {
    final semantics = t.ensureSemantics();
    await t.pumpWidget(host(
        1,
        // As on the tabs: the list gives the whole header one node.
        Semantics(
          container: true,
          child: TabHeader('Today',
              line: 'Activity',
              actions: Pressable(
                  onTap: () {},
                  semanticLabel: 'Profile and settings',
                  child: const SizedBox(width: 44, height: 44))),
        )));
    for (final label in ['Today', 'Activity', 'Profile and settings']) {
      expect(find.semantics.byLabel(label), findsOne, reason: label);
    }
    semantics.dispose();
  });

  testWidgets('news about now keeps its place on a past day, unseen', (t) async {
    final semantics = t.ensureSemantics();
    Future<double> height(bool now) async {
      await t.pumpWidget(host(
          1,
          TabHeader('Today',
              line: 'Hello',
              now: now,
              status: const Text('Synced through 8:12'),
              end: const Text('82%'),
              actions: const SizedBox(width: 44, height: 44))));
      return t.getSize(find.byType(TabHeader)).height;
    }

    final today = await height(true);
    expect(find.semantics.byLabel('Synced through 8:12'), findsOne);
    // The battery stands under the profile, at the end of the greeting.
    expect(t.getCenter(find.text('82%')).dy,
        moreOrLessEquals(t.getCenter(find.text('Hello')).dy, epsilon: 1));
    expect(t.getTopRight(find.text('82%')).dx, 358);
    expect(await height(false), today);
    expect(find.semantics.byLabel('Synced through 8:12'), findsNothing);
    expect(find.semantics.byLabel('82%'), findsNothing);
    expect(find.text('82%').hitTestable(), findsNothing);
    semantics.dispose();
  });

  testWidgets('large text shows the whole day and the buttons', (t) async {
    await t.pumpWidget(host(
        3.1,
        TabHeader('Wed, 1 Oct',
            line: 'Good morning, Alex',
            onTap: () {},
            status: const Text('Synced through 8:12'),
            end: const Text('82%'),
            actions: const SizedBox(width: 160, height: 44))));
    expect(t.takeException(), isNull);
    for (final text in ['Wed, 1 Oct', 'Good morning, Alex']) {
      expect(t.getRect(find.text(text)).right, lessThanOrEqualTo(358.1));
      expect(t.getRect(find.text(text)).left, moreOrLessEquals(4, epsilon: .1));
    }
  });
}
