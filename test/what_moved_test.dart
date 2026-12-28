// "What moved" says only what left its stored usual range, and never judges a
// night that is still settling.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/screens/what_moved.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Map<String, dynamic> _block(num centre, num spread, [int n = 40]) =>
    {'baseline': centre, 'spread': spread, 'n_valid': n};

HomeData _d({num rhr = 53, num hrv = 58, bool settling = false, int nights = 40}) =>
    HomeData(
      rhr: Metric(value: rhr),
      hrv: Metric(value: hrv),
      rhrProvisional: settling,
      hrvProvisional: settling,
      baselines: {
        'resting_hr': _block(53, 2, nights),
        'hrv': _block(58, 5, nights),
      },
    );

Future<void> _show(WidgetTester t, HomeData d) => t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: WhatMovedCard(overnightAgainstUsual(d))),
    ));

void main() {
  test('each side comes from the stored range', () {
    final out = overnightAgainstUsual(_d(rhr: 57, hrv: 40));
    expect([for (final m in out) (m.key, m.side)],
        [('resting_hr', Side.above), ('hrv', Side.below)]);
  });

  test('too few nights, or a settling night: nothing is said', () {
    expect(overnightAgainstUsual(_d(rhr: 70, nights: 13)), isEmpty);
    expect(overnightAgainstUsual(_d(rhr: 70, settling: true)), isEmpty);
  });

  testWidgets('one line when nothing moved', (t) async {
    await _show(t, _d());
    expect(find.text('Overnight vitals in your usual range'), findsOneWidget);
    expect(find.text('What moved'), findsNothing);
  });

  testWidgets('only the vital that moved, with its range', (t) async {
    await _show(t, _d(hrv: 68));
    expect(find.text('HRV · 68 ms'), findsOneWidget);
    expect(find.textContaining('Above usual'), findsOneWidget);
    expect(find.textContaining('Resting heart rate'), findsNothing);
  });

  testWidgets('a moved vital draws its own last two weeks, gaps kept',
      (t) async {
    final asked = <String>[];
    final now = DateTime.now();
    int noon(int ago) =>
        DateTime(now.year, now.month, now.day - ago, 12).millisecondsSinceEpoch ~/
        1000;
    Future<void> show(List<int> daysAgo) => t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: WhatMovedCard(overnightAgainstUsual(_d(hrv: 68)),
                key: ValueKey(daysAgo.length), history: (k) async {
              asked.add(k);
              return [for (final a in daysAgo) (t: noon(a), v: 60.0 + a)];
            }),
          ),
        ));
    LineChart? line() => t
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<LineChart>()
        .firstOrNull;

    await show([0, 1, 4, 30]);
    await t.pump();
    expect(asked, ['hrv'], reason: 'only the vital that moved is read');
    expect(line()!.d, hasLength(14));
    expect(line()!.d.last, 60);
    expect(line()!.d[11], isNull, reason: 'a day with no reading is a gap');
    // The band behind it is the range the words quote.
    expect(t.widget<BandLayer>(find.byType(BandLayer)).band.lo,
        closeTo(58 - 1.253 * 5, 1e-9));

    await show([0, 1]);
    await t.pump();
    expect(line(), isNull, reason: 'two days are not a trend');
  });

  testWidgets('no usual range, no card', (t) async {
    await _show(t, const HomeData(rhr: Metric(value: 60)));
    expect(find.byType(Surface), findsNothing);
  });

  Future<void> summary(WidgetTester t, HomeData d) => t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: UsualSummary(overnightAgainstUsual(d))),
      ));

  testWidgets('Health counts the vitals in range and names the rest',
      (t) async {
    await summary(t, _d(hrv: 40));
    expect(find.text('1 of 2 vitals within your usual'), findsOneWidget);
    expect(find.text('HRV: Below usual'), findsOneWidget);
    await summary(t, _d());
    expect(find.text('2 of 2 vitals within your usual'), findsOneWidget);
    expect(find.textContaining('usual'), findsOneWidget);
  });

  testWidgets('Health says nothing without enough nights', (t) async {
    await summary(t, _d(nights: 13));
    expect(find.byType(Text), findsNothing);
  });
}
