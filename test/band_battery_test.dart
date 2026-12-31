// Today's battery: its color runs from green to red without a jump, the percent
// is inside it and said, and its place is there before the band has answered.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/band_battery.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/bundled_fonts.dart';

void main() {
  setUpAll(loadFonts);

  for (final dark in [false, true]) {
    test('the rings\' green to red, with no jump, dark: $dark', () {
      final p = P(dark);
      Color at(num pct) => batteryColor(p, pct.toDouble());
      expect(at(100), p.mark(C.green));
      expect(at(15), p.mark(C.red));
      expect(at(0), p.mark(C.red));
      double apart(Color a, Color b) =>
          (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
      for (var pct = 0; pct < 100; pct++) {
        expect(apart(at(pct), at(pct + 1)), lessThan(.1), reason: '$pct%');
      }
    });
  }

  Future<Size> show(WidgetTester t, (double, bool)? battery) async {
    await t.pumpWidget(MaterialApp(
      key: UniqueKey(),
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: Align(child: BandBattery(battery))),
    ));
    return t.getSize(find.byType(BandBattery));
  }

  testWidgets('the band is named, so it is not taken for the phone', (t) async {
    await show(t, (78, false));
    expect(find.bySemanticsLabel('Band battery 78%'), findsOneWidget);
    await show(t, (9, true));
    expect(find.bySemanticsLabel('Band battery 9%. Charging'), findsOneWidget);
  });

  testWidgets('the number stays inside the battery, at every text size', (t) async {
    for (final scale in [1.0, 1.3, 2.0, 3.1]) {
      for (final battery in [(100.0, false), (100.0, true), (5.0, false)]) {
        await t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(
                textScaler: TextScaler.linear(scale), disableAnimations: true),
            child: Scaffold(body: Align(child: BandBattery(battery))),
          ),
        ));
        final paint = find.descendant(
            of: find.byType(BandBattery), matching: find.byType(CustomPaint));
        final dynamic drawn = t.widget<CustomPaint>(paint).painter;
        final (number, room) = drawn.fit(t.getSize(paint)) as (double, double);
        expect(number, lessThan(room), reason: '$battery at $scale');
      }
    }
  });

  testWidgets('a new level runs there, or is there at once without motion', (t) async {
    Future<void> at(double pct, bool still) => t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: still),
            child: Scaffold(body: BandBattery((pct, false))),
          ),
        ));
    for (final still in [false, true]) {
      await at(80, still);
      await t.pumpAndSettle();
      await at(20, still);
      await t.pump(const Duration(milliseconds: 16));
      await t.pump(const Duration(milliseconds: 16));
      final dynamic drawn = t
          .widget<CustomPaint>(find.descendant(
              of: find.byType(BandBattery), matching: find.byType(CustomPaint)))
          .painter;
      expect(drawn.level == .2, still, reason: '${drawn.level}');
      await t.pumpAndSettle();
    }
  });

  testWidgets('no reading keeps the place and says nothing', (t) async {
    final read = await show(t, (78, false));
    final none = await show(t, null);
    expect(find.bySemanticsLabel(RegExp('battery')), findsNothing);
    expect(none, read);
  });
}
