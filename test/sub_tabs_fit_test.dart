// A chip row that fits stays at its start: scrolling it into its own trailing
// room cut the first chip off.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  Future<double> firstChipLeft(WidgetTester t, double width) async {
    t.view.physicalSize = Size(width, 400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
            body: SubTabs(
                const ['Today', '7 days', '30 days', '12 months', 'All'], 4, (_) {}, key: UniqueKey()))));
    await t.pumpAndSettle();
    return t.getTopLeft(find.text('Today')).dx;
  }

  testWidgets('chips that fit do not scroll; chips that do not still do',
      (t) async {
    final rest = await firstChipLeft(t, 900);
    // Wide enough for the chips, not for the empty room after them.
    final chips = t.getBottomRight(find.text('All')).dx + rest;
    expect(await firstChipLeft(t, chips + 10), rest);
    expect(await firstChipLeft(t, chips - 80), lessThan(rest));
  });
}
