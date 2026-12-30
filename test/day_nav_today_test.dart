import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/ui2/screens/metric_detail.dart';

void main() {
  final today = todayLabel();
  String back(int n) {
    final d = DateTime.parse(today);
    return todayLabel(DateTime(d.year, d.month, d.day - n, 12));
  }

  Future<String?> pump(WidgetTester t, String day, List<String> days) async {
    String? went;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: DayNav(day: day, days: days, onDay: (d) => went = d))));
    final b = find.text('Today');
    if (day != today && b.evaluate().isNotEmpty) await t.tap(b.last);
    return went;
  }

  testWidgets('a past day has one tap back to today, in the bar', (t) async {
    expect(await pump(t, back(5), [today, back(1), back(5)]), today);
    expect(t.getSize(find.byType(DayNav)).height, lessThan(60));
  });

  testWidgets('today has none', (t) async {
    expect(await pump(t, today, [today, back(1)]), isNull);
    expect(find.text('Today'), findsOneWidget);
  });

  testWidgets('no "Today" when the newest day is not today', (t) async {
    await pump(t, back(5), [back(2), back(5)]);
    expect(find.text('Today'), findsNothing);
  });
}
