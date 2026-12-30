// Today's battery: its color runs from green to red without a jump, the percent
// is said, and its line is there before the band has answered.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/screens/band_battery.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';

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

  Future<Size> show(WidgetTester t, double? pct, {bool? charging = false}) async {
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    app.device
      ..batteryPct = pct
      ..charging = charging;
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      key: UniqueKey(),
      value: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const Scaffold(body: Align(child: BandBattery())),
      ),
    ));
    return t.getSize(find.byType(BandBattery));
  }

  testWidgets('the percent is said, and red only when it is low', (t) async {
    Color? ink(String text) => t.widget<Text>(find.text(text)).style!.color;
    const p = P(false);
    await show(t, 78);
    expect(find.bySemanticsLabel('Battery 78%'), findsOneWidget);
    expect(ink('78%'), p.ink3);
    await show(t, 9);
    expect(find.bySemanticsLabel('Battery 9%'), findsOneWidget);
    expect(ink('9%'), p.on(C.red));
    await show(t, 9, charging: true);
    expect(ink('9%'), p.ink3);
  });

  testWidgets('no reading keeps the line and says nothing', (t) async {
    final read = await show(t, 78);
    final none = await show(t, null, charging: null);
    expect(find.textContaining('%'), findsNothing);
    expect(none.height, read.height);
  });
}
