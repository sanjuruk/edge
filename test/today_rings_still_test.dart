// The rings have one place on Today: while the days are read, once the arrows
// are there, with or without a name, and on a past day.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/loading_tabs_repo.dart';

class _Repo extends LoadingTabsRepo {
  _Repo(this.name);
  final String name;
  final days = Completer<List<String>>();
  @override
  Future<Map<String, dynamic>> getProfile() async => {'name': name};
  @override
  Future<List<String>> availableDays() => days.future;
}

void main() {
  final rings = find.byKey(const ValueKey('home-rings'));
  Future<Offset> place(WidgetTester t) async {
    await loadingFrames(t);
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
    // The ring itself, not only its card.
    return t.getTopLeft(
        find.descendant(of: rings, matching: find.text('Recovery')).last);
  }

  for (final width in [320.0, 390.0, 430.0]) {
    for (final name in ['', 'Alex', 'Maximiliana-Konstantina Papadopoulou']) {
      testWidgets('$width wide, "$name": the rings do not move', (t) async {
        final repo = _Repo(name);
        await mountLoadingTab(t, repo, const HomeScreen(hour: 13));
        t.view.physicalSize = Size(width * 3, 4200);
        final before = await place(t);
        repo.days.complete([loadingToday, loadingYesterday, loadingOlder]);
        expect(await place(t), before, reason: 'the arrows arrive');
        expect(find.bySemanticsLabel('Previous day'), findsOneWidget);
        for (final day in [loadingYesterday, loadingOlder]) {
          selectLoadingDay(t, day);
          expect(await place(t), before, reason: day);
        }
        expect(find.text('Back to today'), findsOneWidget);
        selectLoadingDay(t, loadingToday);
        expect(await place(t), before, reason: 'back on today');
        await t.pumpWidget(const SizedBox());
      });
    }
  }
  for (final scale in [1.2, 1.6, 2.0, 3.1]) {
    testWidgets('text at $scale: the arrows arrive, a past day opens',
        (t) async {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final repo = _Repo('Alex');
      await mountLoadingTab(t, repo, const HomeScreen(hour: 13));
      final before = await place(t);
      repo.days.complete([loadingToday, loadingYesterday, loadingOlder]);
      expect(await place(t), before, reason: 'the arrows arrive');
      // The card stays. Its sentence wraps at this size, so a day with a longer
      // one has its rings lower in the card.
      final card = t.getTopLeft(rings);
      selectLoadingDay(t, loadingYesterday);
      await place(t);
      expect(t.getTopLeft(rings), card, reason: 'a past day');
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('text at $scale: the header keeps its height', (t) async {
      Future<double> height(String title, {String? short, bool sub = true, double width = 358}) async {
        await t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: TabHeader(title,
                      still: true,
                      shorts: [?short],
                      sub: sub ? title : null,
                      onTap: () {},
                      actions: const SizedBox(width: 128, height: 44)),
                ),
              ),
            ),
          ),
        ));
        expect(t.takeException(), isNull);
        return t.getSize(find.byType(TabHeader)).height;
      }

      for (final width in [288.0, 358.0]) {
        // Today has no line for the day under its title; a tab with one has.
        for (final sub in [true, false]) {
        final one = await height('Mon, Dec 28', sub: sub, width: width);
        for (final name in ['Alex', 'Maximiliana-Konstantina Papadopoulou']) {
          expect(
              await height('Good afternoon, $name',
                  short: 'Good afternoon', sub: sub, width: width),
              one,
              reason: '$name at $width');
        }
        }
      }
    });
  }
}
