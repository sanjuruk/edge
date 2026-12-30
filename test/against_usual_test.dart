// "Against your usual": every vital with a settled reading and a stored range,
// each on its own range, and never a verdict about a night still settling.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/against_usual.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Map<String, dynamic> _block(num centre, num spread, [int n = 40]) =>
    {'baseline': centre, 'spread': spread, 'n_valid': n};

HomeData _d({num rhr = 53, num hrv = 58, bool settling = false, int nights = 40,
        num? recovery, num? slept}) =>
    HomeData(
      readiness: Metric(value: recovery),
      sleepMin: Metric(value: slept),
      rhr: Metric(value: rhr),
      hrv: Metric(value: hrv),
      rhrProvisional: settling,
      hrvProvisional: settling,
      baselines: {
        'resting_hr': _block(53, 2, nights),
        'hrv': _block(58, 5, nights),
      },
    );

Future<P> _show(WidgetTester t, Widget w) async {
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: Scaffold(body: w),
  ));
  return P.of(t.element(find.byType(Scaffold)));
}

void main() {
  test('each side comes from the stored range, HRV first', () {
    final out = overnightAgainstUsual(_d(rhr: 57, hrv: 40));
    expect([for (final m in out) (m.key, m.mark.side)],
        [('hrv', Side.below), ('resting_hr', Side.above)]);
  });

  test('too few nights, or a settling night: nothing is said', () {
    expect(overnightAgainstUsual(_d(rhr: 70, nights: 13)), isEmpty);
    expect(overnightAgainstUsual(_d(rhr: 70, settling: true)), isEmpty);
  });

  test('the hue is a verdict only where a direction is better', () {
    const p = P(false);
    const r = UsualRange(50, 60);
    Color ink(double v, Rising g) => UsualMark(v, r, rising: g).ink(p);
    expect(ink(70, Rising.good), p.on(C.green));
    expect(ink(40, Rising.good), p.on(C.orange));
    expect(ink(70, Rising.bad), p.on(C.orange));
    expect(ink(40, Rising.bad), p.on(C.green));
    expect(ink(70, Rising.neither), p.ink);
    expect(ink(55, Rising.good), p.ink);
  });

  test('the range is the middle third of the track, and the dot stays on it',
      () {
    const r = UsualRange(50, 60);
    expect(UsualTrackPainter.at(50, r), closeTo(1 / 3, 1e-9));
    expect(UsualTrackPainter.at(60, r), closeTo(2 / 3, 1e-9));
    expect(UsualTrackPainter.at(500, r), 1);
    expect(UsualTrackPainter.at(-500, r), 0);
  });

  test('skin temperature is marked only when settled and with enough nights',
      () {
    final base = {'skin_temp': _block(0, 1)};
    expect(skinTempMark({'value': 1.6}, base)!.side, Side.above);
    expect(skinTempMark({'value': 1.6, 'provisional': true}, base), isNull);
    expect(skinTempMark({'value': 1.6}, {'skin_temp': _block(0, 1, 13)}),
        isNull);
    expect(skinTempMark(null, base), isNull);
  });

  testWidgets('every vital is listed, and only one outside carries words',
      (t) async {
    await _show(t, AgainstUsualCard(overnightAgainstUsual(_d(hrv: 68))));
    expect(find.text('HRV'), findsOneWidget);
    expect(find.text('Resting heart rate'), findsOneWidget);
    expect(find.byType(UsualTrack), findsNWidgets(2));
    expect(find.text('Above usual'), findsOneWidget);
    expect(find.textContaining('usual'), findsOneWidget);
  });

  testWidgets('a row says its side out loud, inside or out', (t) async {
    final h = t.ensureSemantics();
    await _show(
        t,
        AgainstUsualCard(overnightAgainstUsual(_d(hrv: 68)),
            onOpen: (_) {}));
    expect(find.bySemanticsLabel(RegExp(r'^HRV, 68 ms, Above usual')),
        findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Resting heart rate, 53 bpm, .+')),
        findsOneWidget);
    h.dispose();
  });

  testWidgets('a row opens its own vital', (t) async {
    final opened = <String>[];
    await _show(
        t, AgainstUsualCard(overnightAgainstUsual(_d()), onOpen: opened.add));
    await t.tap(find.text('Resting heart rate'));
    expect(opened, ['resting_hr']);
  });

  testWidgets('no usual range, no card', (t) async {
    await _show(
        t,
        AgainstUsualCard(overnightAgainstUsual(
            const HomeData(rhr: Metric(value: 60)))));
    expect(find.byType(Surface), findsNothing);
  });

  test('the reason under the verdict points the same way as the verdict', () {
    List<String> why(num recovery, {num hrv = 55, num rhr = 53}) {
      final d = _d(hrv: hrv, rhr: rhr, recovery: recovery, slept: 439);
      return verdictReasons(null, d, overnightAgainstUsual(d, null));
    }

    // "Take it easy" is not because HRV is up.
    expect(why(34, hrv: 68), ['After 7h 19m of sleep.']);
    expect(why(34, hrv: 40).last, 'HRV is below your usual');
    expect(why(80, hrv: 68).last, 'HRV is above your usual');
    expect(why(80, hrv: 40), ['After 7h 19m of sleep.']);
  });

  testWidgets('Health names the vital outside its range', (t) async {
    await _show(t, UsualSummary(overnightAgainstUsual(_d(hrv: 40))));
    expect(find.text('HRV is below your usual'), findsOneWidget);
    await _show(t, UsualSummary(overnightAgainstUsual(_d())));
    expect(find.text('Your vitals are where they normally sit'), findsOneWidget);
  });

  testWidgets('the illness watch takes "all normal" off the page', (t) async {
    final d = _d(recovery: 80, slept: 439);
    final vitals = overnightAgainstUsual(d);
    await _show(t, UsualSummary(vitals, watching: true));
    expect(find.byType(Text), findsNothing);
    expect(verdictReasons(null, d, vitals, watching: true),
        ['After 7h 19m of sleep.']);

    // One that did leave its range is still named, without "everything else".
    await _show(
        t, UsualSummary(overnightAgainstUsual(_d(hrv: 40)), watching: true));
    expect(find.text('HRV is below your usual'), findsOneWidget);
    expect(find.byType(Text), findsOneWidget);
  });

  testWidgets('Health says nothing without enough nights', (t) async {
    await _show(t, UsualSummary(overnightAgainstUsual(_d(nights: 13))));
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('an older night is named even without a headline', (t) async {
    await _show(
        t,
        UsualSummary(overnightAgainstUsual(_d(nights: 13)),
            night: 'Mon, Dec 28'));
    expect(find.text('Mon, Dec 28'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0, 3.1]) {
    testWidgets('the value is whole and the track is there at ${scale}x',
        (t) async {
      t.view.physicalSize = const Size(390 * 3, 1600 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await _show(
          t,
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: ListView(children: [
              AgainstUsualCard(overnightAgainstUsual(_d(rhr: 60))),
            ]),
          ));
      expect(t.takeException(), isNull);
      expect(find.text('60'), findsOneWidget);
      expect(find.byType(UsualTrack), findsNWidgets(2));
    });
  }
}
