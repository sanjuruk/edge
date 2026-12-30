// Today's insights: under the rings, worded from the stored days, and silent
// whenever something else on the screen already says it or the night is open.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Metric _m(num v) => Metric(value: v, confidence: 1);

final _now = DateTime(2026, 6, 30, 9);

Map<String, double> _days(double usual, List<double> last) => {
      for (var i = 0; i < 40; i++)
        dayLabelOf(DateTime(2026, 6, 30 - i)):
            i < last.length ? last[i] : usual + (i % 3) - 1,
    };

HomeData _data({String? recoveryState, String? illness, double rhr = 58}) =>
    HomeData(
      dayId: '2026-06-30',
      readiness: _m(34),
      recoveryState: recoveryState,
      sleepMin: _m(430),
      rhr: _m(rhr),
      bedtime: _m(1365),
      baselines: const {
        'resting_hr': {'baseline': 52.0, 'spread': 2.0, 'n_valid': 40},
      },
      insightDays: {
        'rhr': _days(52, [58, 58, 58]),
      },
    ).copyOrIllness(illness, '2026-06-30', 2);

Future<void> _pump(WidgetTester t, HomeData d, {int hour = 9}) async {
  t.view.physicalSize = const Size(390 * 3, 3000 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: Scaffold(body: HomeScreen(hour: hour, now: _now, data: d)),
  ));
  await t.pumpAndSettle();
}

final _section = find.byKey(const ValueKey('home-insights'));

void main() {
  testWidgets('says what moved and what to do, under the rings', (t) async {
    await _pump(t, _data());
    expect(find.text('Resting HR up 6 bpm for 3 nights'), findsOneWidget);
    expect(find.text('Keep today easy'), findsOneWidget);
    expect(t.getTopLeft(_section).dy,
        greaterThan(t.getBottomLeft(find.byKey(const ValueKey('home-rings'))).dy));
  });

  testWidgets('At a glance leads the plan, and the vitals stay on Health',
      (t) async {
    await _pump(t, _data());
    expect(find.text('Against your usual'), findsNothing);
    final glance = find.byKey(const ValueKey('home-glance'));
    expect(find.descendant(of: glance, matching: find.text('Heart rate')),
        findsOneWidget);
    expect(t.getTopLeft(glance).dy,
        lessThan(t.getTopLeft(find.byKey(const ValueKey('home-plan'))).dy));
  });

  testWidgets('in the evening it names the bedtime the plan shows', (t) async {
    await _pump(t, _data(), hour: 20);
    expect(find.textContaining('Be in bed by'), findsOneWidget);
  });

  testWidgets('waits for the night to settle', (t) async {
    await _pump(t, _data(recoveryState: 'provisional'));
    expect(_section, findsNothing);
  });

  testWidgets('leaves the body to the illness watch', (t) async {
    await _pump(t, _data(illness: 'red'));
    expect(_section, findsNothing);
  });

  testWidgets('a day that has its steps is not asked for a walk', (t) async {
    HomeData walked(num steps) => HomeData(
          dayId: '2026-06-30',
          readiness: _m(72),
          sleepMin: _m(430),
          steps: _m(steps),
          stepGoal: 8000,
          insightDays: {
            'steps': _days(9000, [steps.toDouble(), 3000, 3000, 3000]),
          },
        );
    await _pump(t, walked(2000));
    expect(find.text('Add a short walk today'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await _pump(t, walked(9500));
    expect(_section, findsNothing);
  });

  testWidgets('never argues with a reading inside its range', (t) async {
    await _pump(t, _data(rhr: 53));
    expect(_section, findsNothing);
  });
}
