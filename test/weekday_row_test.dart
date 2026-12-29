import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:openstrap_edge/ui2/weekday_row.dart';

void main() {
  for (final (lang, first, last) in [
    ('en', 'M', 'S'),
    // Every Chinese name starts with the same character.
    ('zh', '一', '日'),
  ]) {
    testWidgets('seven days on one row, each its own letter: $lang',
        (t) async {
      final tapped = <int>[];
      await t.pumpWidget(MaterialApp(
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 350,
              child: WeekdayRow(
                  picked: const {1}, color: C.domMind, onTap: tapped.add),
            ),
          ),
        ),
      ));
      await t.pumpAndSettle();
      final days = find.descendant(
          of: find.byType(WeekdayRow), matching: find.byType(Text));
      expect(days, findsNWidgets(7));
      expect(t.widget<Text>(days.first).data, first);
      expect(t.widget<Text>(days.last).data, last);
      expect({for (var i = 0; i < 7; i++) t.getCenter(days.at(i)).dy},
          hasLength(1));
      await t.tap(days.at(2));
      expect(tapped, [3]);
    });
  }
}
