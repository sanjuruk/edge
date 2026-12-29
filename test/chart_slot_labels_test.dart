// A bar chart's day letters sit under the middle of their bars. A line chart's
// end labels stay on the edges, where its end points are.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Future<void> _pump(WidgetTester t, {required bool slots}) =>
    t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 350,
            child: ChartFrame(
              title: 'Days',
              unit: 'points',
              xLabels: const ['a', 'b', 'c', 'd', 'e', 'f', 'g'],
              xSlots: slots,
              series: const [1, 2, 3, 4, 5, 6, 7],
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    ));

/// The label's slot: the whole seventh it is laid out in.
Rect _slot(WidgetTester t, String s) => t.getRect(
    find.ancestor(of: find.text(s), matching: find.byType(Expanded)).first);

void main() {
  testWidgets('every bar label is centred in its slot', (t) async {
    await _pump(t, slots: true);
    for (final s in ['a', 'd', 'g']) {
      expect(t.widget<Text>(find.text(s)).textAlign, TextAlign.center);
    }
    expect(_slot(t, 'a').width, _slot(t, 'g').width);
  });

  testWidgets('a line keeps its end labels on the edges', (t) async {
    await _pump(t, slots: false);
    expect(t.widget<Text>(find.text('a')).textAlign, TextAlign.start);
    expect(t.widget<Text>(find.text('g')).textAlign, TextAlign.end);
  });
}
