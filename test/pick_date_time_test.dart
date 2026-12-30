// A time and a day are asked the way each phone asks them.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Future<BuildContext> _pump(WidgetTester t, TargetPlatform on, Widget w) async {
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light).copyWith(platform: on),
    home: Scaffold(body: w),
  ));
  return t.element(find.byWidget(w));
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('a time is asked and returned · ${platform.name}', (t) async {
      final c = await _pump(t, platform, const SizedBox());
      const start = TimeOfDay(hour: 22, minute: 30);
      final apple = platform == TargetPlatform.iOS;

      TimeOfDay? got;
      final asked = pickTime(c, initialTime: start).then((v) => got = v);
      await t.pumpAndSettle();
      expect(find.byType(CupertinoDatePicker),
          apple ? findsOneWidget : findsNothing);
      expect(find.byType(TimePickerDialog),
          apple ? findsNothing : findsOneWidget);
      if (apple) {
        t
            .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
            .onDateTimeChanged(DateTime(2000, 1, 15, 23, 5));
      }
      await t.tap(find.text(apple ? 'Done' : 'OK'));
      await t.pumpAndSettle();
      await asked;
      expect(got, apple ? const TimeOfDay(hour: 23, minute: 5) : start);

      var backedOut = false;
      pickTime(c, initialTime: start).then((v) => backedOut = v == null);
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(backedOut, isTrue);
    });

    testWidgets('a day is asked and returned · ${platform.name}', (t) async {
      final c = await _pump(t, platform, const SizedBox());
      final apple = platform == TargetPlatform.iOS;
      DateTime? got;
      final asked = pickDate(c,
          initialDate: DateTime(2026, 5, 12, 9, 30),
          firstDate: DateTime(2026, 5, 1),
          lastDate: DateTime(2026, 5, 20),
          selectableDayPredicate: (d) => d.day != 7).then((v) => got = v);
      await t.pumpAndSettle();
      expect(find.byType(DatePickerDialog),
          apple ? findsNothing : findsOneWidget);
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      await t.tap(find.text('5'));
      await t.pump();
      await t.tap(find.text('7')); // not on offer
      await t.pump();
      await t.tap(find.text(apple ? 'Done' : 'OK'));
      await t.pumpAndSettle();
      await asked;
      expect(got, DateTime(2026, 5, 5));
    });
  }
}
