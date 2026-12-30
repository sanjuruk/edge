// Today's battery: its color runs from green to red without a jump, the percent
// is said, and its line is there before the band has answered.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/band_battery.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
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

  testWidgets('the percent is said, and red only when it is low', (t) async {
    Color? ink(String text) => t.widget<Text>(find.text(text)).style!.color;
    const p = P(false);
    await show(t, (78, false));
    expect(find.bySemanticsLabel('Battery 78%'), findsOneWidget);
    expect(ink('78%'), p.ink3);
    await show(t, (9, false));
    expect(find.bySemanticsLabel('Battery 9%'), findsOneWidget);
    expect(ink('9%'), p.on(C.red));
    await show(t, (9, true));
    expect(ink('9%'), p.ink3);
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

  testWidgets('no reading keeps the line and says nothing', (t) async {
    final read = await show(t, (78, false));
    final none = await show(t, null);
    expect(find.textContaining('%'), findsNothing);
    expect(none.height, read.height);
  });
}
