// Today in the states a real day passes through: one thing is said once.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Metric _m(num v) => Metric(value: v, confidence: 1);
const _why = 'Nothing from last night has reached the app yet.';

Future<void> _pump(WidgetTester t, HomeData d) async {
  t.view.physicalSize = const Size(390 * 3, 3000 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: Scaffold(body: HomeScreen(hour: 9, data: d)),
  ));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('a missing night is explained once for the whole page',
      (t) async {
    await _pump(
        t,
        HomeData(
          readiness: const Metric(note: _why),
          sleepMin: const Metric(note: _why),
          rhr: const Metric(note: _why),
          heldOverNight: '2026-10-03',
          strain: _m(6),
          steps: _m(3000),
          calories: _m(300),
        ));
    expect(find.text(_why), findsOneWidget);
    expect(find.text('Recovery · Sleep'), findsOneWidget);
    expect(find.text('No resting heart rate'), findsNothing);
    // Its tile stays, so the night arriving moves nothing below it.
    expect(find.text('Heart rate'), findsOneWidget);
  });

  testWidgets('a scored night with no resting rate still says why', (t) async {
    await _pump(
        t,
        HomeData(
          readiness: _m(60),
          sleepMin: _m(420),
          rhr: const Metric(note: 'Too few still minutes.'),
          strain: _m(6),
          steps: _m(3000),
        ));
    expect(find.text('No resting heart rate'), findsOneWidget);
  });

  for (final recovery in [15, 70]) {
    testWidgets('strain past its range is said once, recovery $recovery',
        (t) async {
      await _pump(
          t,
          HomeData(
            readiness: _m(recovery),
            strain: _m(15.2),
            sleepMin: _m(420),
            steps: _m(3000),
            strainTarget: const {'value': 12.0, 'low': 10.0, 'high': 14.0},
          ));
      final plan = find.byKey(const ValueKey('home-plan'));
      expect(plan, findsOneWidget);
      expect(find.text('Strain is above target'), findsOneWidget);
      expect(find.textContaining('Strain target met'), findsNothing);
    });
  }

  testWidgets('steps and energy missing with no reason: two short tiles',
      (t) async {
    await _pump(t, HomeData(readiness: _m(60), sleepMin: _m(420), rhr: _m(52)));
    expect(find.text('Not recorded'), findsNWidgets(2));
    expect(find.text('No energy estimate'), findsNothing);
  });
}
