// The three glance numbers share one line on a phone, in every language, and
// go back to two columns when the text is large or the screen is narrow.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Metric _m(num v) => Metric(value: v, confidence: .8, tier: MetricTier.high);

Future<List<double>> _tops(WidgetTester t, String lang,
    {double width = 390, double scale = 1}) async {
  t.view.physicalSize = Size(width * 3, 4000 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    key: UniqueKey(),
    locale: Locale(lang),
    theme: buildTheme(Brightness.light),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: MediaQuery(
      data: MediaQueryData(
          size: Size(width, 4000), textScaler: TextScaler.linear(scale)),
      child: HomeScreen(
        data: HomeData(
          readiness: _m(68),
          strain: _m(9.4),
          sleepMin: _m(412),
          rhr: _m(52),
          steps: _m(12842),
          stepGoal: 15000,
          calories: _m(1486),
          caloriesTotal: _m(3310),
        ),
      ),
    ),
  ));
  await t.pump(const Duration(seconds: 1));
  expect(t.takeException(), isNull, reason: '$lang $width x$scale');
  final tops = [
    for (final e in find.byType(SignalCard).evaluate())
      t.getTopLeft(find.byWidget(e.widget)).dy,
  ];
  await t.pumpWidget(const SizedBox());
  return tops;
}

void main() {
  testWidgets('one line in every language', (t) async {
    for (final l in AppLocalizations.supportedLocales) {
      for (final scale in [1.0, 1.3]) {
        final tops = await _tops(t, l.languageCode, scale: scale);
        expect(tops, hasLength(3));
        expect(tops.toSet(), hasLength(1), reason: '${l.languageCode} x$scale');
      }
    }
  });

  testWidgets('two columns at large text and on a narrow phone', (t) async {
    for (final (width, scale) in [(390.0, 1.4), (390.0, 3.1), (320.0, 1.0)]) {
      final tops = await _tops(t, 'ru', width: width, scale: scale);
      expect(tops.toSet().length, greaterThan(1), reason: '$width x$scale');
    }
  });
}
