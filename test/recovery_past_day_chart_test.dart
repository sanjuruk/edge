// Recovery opened for a past day: the chart ends on that day, so the panel
// under it says the score in the ring. It used to lead with today's.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

DateTime _at(int back) {
  final d = DateTime.now();
  return DateTime(d.year, d.month, d.day - back, 7);
}

class _Repo extends LocalRepository {
  _Repo(this.day);
  final num? day;
  @override
  Future<Map<String, dynamic>> getDayOverview(String date) async =>
      {'readiness': {'value': day, 'confidence': 1}};
  @override
  Future<Map<String, dynamic>> getChart(String metric,
          {int? from, int? to, Set<String> signals = const {}}) async =>
      {
        'points': [
          for (final (back, v) in [(9, 70), (8, 66), (5, day), (1, 80), (0, 18)])
            if (v != null)
              {'t': _at(back).millisecondsSinceEpoch ~/ 1000, 'v': v},
        ],
      };
}

Future<ReadinessData> _open(WidgetTester t, num? score) async {
  t.view.physicalSize = const Size(390 * 3, 2400 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final d = (await t.runAsync(() =>
      ReadinessData.loadForDay(_Repo(score), dayLabelOf(_at(5)))))!;
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: ReadinessDetail(data: d, day: d.day),
  ));
  await t.pumpAndSettle();
  return d;
}

void main() {
  testWidgets('the chart ends on the day in the title', (t) async {
    final d = await _open(t, 52);
    expect(d.series.last, 52);
    expect(d.series.whereType<double>(), [70, 66, 52]);
    expect(find.textContaining('52 · '), findsOneWidget);
    expect(find.textContaining('18'), findsNothing);
    expect(find.textContaining(prettyDay(d.day)), findsWidgets);
  });

  testWidgets('a day with no score does not show the last scored one',
      (t) async {
    final d = await _open(t, null);
    expect(d.series.last, isNull);
    expect(find.textContaining('66 · '), findsNothing);
    expect(find.text('Wear your device overnight'), findsNothing);
  });
}
