import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/against_usual.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart';
import 'package:openstrap_edge/ui2/screens/metric_detail.dart';
import 'package:openstrap_edge/ui2/screens/readiness_detail.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

int _noon(int ago) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - ago, 12).millisecondsSinceEpoch ~/
      1000;
}

const _baselines = {
  'hrv': {'baseline': 30.0, 'spread': 4.0, 'n_valid': 28},
  'resting_hr': {'baseline': 49.0, 'spread': 2.0, 'n_valid': 28},
};

const _rows = <Map<String, dynamic>>[
  {
    'label': 'hrv',
    'weight': .4,
    'used': true,
    'past_mdc': true,
    'weighted_contribution': 20.0,
  },
  {
    'label': 'rhr',
    'weight': .4,
    'used': true,
    'past_mdc': false,
    'weighted_contribution': 1.0,
  },
];

void main() {
  Future<void> pump(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(390 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: w),
    ));
    await t.pumpAndSettle();
  }

  group('a metric page', () {
    MetricData data(int days) => MetricData(
          daysAvailable: days,
          series: [
            for (var i = days - 1; i >= 0; i--) (t: _noon(i), v: 50.0 + i % 3)
          ],
        );

    testWidgets('opens on today with the trend already drawn', (t) async {
      await pump(t, MetricDetail('resting_hr', data: data(40)));
      expect(find.byType(ChartFrame), findsOneWidget);
      expect(find.text('29 days ago'), findsOneWidget);
    });

    testWidgets('draws no line through a single day', (t) async {
      await pump(t, MetricDetail('resting_hr', data: data(1)));
      expect(find.byType(ChartFrame), findsNothing);
    });
  });

  group('Recovery', () {
    testWidgets('sets each reading against its own range', (t) async {
      await pump(
          t,
          const ReadinessDetail(
              data: ReadinessData(
            readiness: Metric(value: 84),
            breakdown: _rows,
            inputsUsed: 2,
            night: HomeData(
              hrv: Metric(value: 40),
              rhr: Metric(value: 50),
              baselines: _baselines,
            ),
          )));
      expect(find.byType(AgainstUsualCard), findsOneWidget);
      expect(find.textContaining('weight'), findsNothing);
      expect(find.textContaining('+20'), findsNothing);
    });

    testWidgets('keeps the weights behind their own link', (t) async {
      await pump(
          t,
          const ReadinessDetail(
              data: ReadinessData(
                  readiness: Metric(value: 84),
                  breakdown: _rows,
                  inputsUsed: 2)));
      expect(find.textContaining('50% weight'), findsNothing);
      await t.tap(find.text('Weights'));
      await t.pumpAndSettle();
      expect(find.textContaining('50% weight'), findsOneWidget);
      expect(find.textContaining('do not add up'), findsOneWidget);
    });

    testWidgets('steps between days', (t) async {
      await pump(
          t,
          const ReadinessDetail(
              day: '2026-05-16',
              data: ReadinessData(
                day: '2026-05-16',
                days: ['2026-05-17', '2026-05-16', '2026-05-15'],
                readiness: Metric(value: 60),
              )));
      expect(find.byType(DayNav), findsOneWidget);
    });
  });

  testWidgets('the day row holds its place before the days are read',
      (t) async {
    expect(dayNavRow('2026-05-16', const ['2026-05-16'], (_) {}), isEmpty);
    await pump(t, Column(children: dayNavRow('2026-05-16', null, (_) {})));
    final before = t.getSize(find.byType(DayNav));
    await pump(
        t,
        Column(
            children: dayNavRow(
                '2026-05-16', const ['2026-05-16', '2026-05-15'], (_) {})));
    expect(t.getSize(find.byType(DayNav)), before);
  });

  test('the stored step note is shown as one plain sentence', () {
    expect(
        whyFromNote('no step count: nothing that can resolve gait measured '
            'this day.'),
        'Nothing counted steps this day.');
  });

  test('a nap note is one plain sentence, without the thresholds', () {
    for (final note in [
      'not enough awake daytime HR to set a baseline (0s, need 600s) — '
          'cannot corroborate stillness as sleep',
      'too little data for nap detection (need ≥15 min)',
      'accel decoded on 10 of 900 s outside the main sleep (need 50%)',
    ]) {
      expect(whyFromNote(note),
          'Too little was recorded this day to tell naps from rest.');
    }
  });

  testWidgets('advice on a card does not look like a link', (t) async {
    Color of(WidgetTester t, String s) =>
        t.widget<Text>(find.text(s)).style!.color!;
    await pump(
        t,
        Column(children: [
          const StatusCard('a', 'b', fix: 'Wear it tonight'),
          StatusCard('c', 'd', fix: 'Try again', onFix: () {}),
        ]));
    final p = P.of(t.element(find.text('Try again')));
    expect(of(t, 'Try again'), p.tint);
    expect(of(t, 'Wear it tonight'), p.ink2);
  });
}
