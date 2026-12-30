import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  late double t0;
  Widget app({bool reduced = false, int reading = 1}) =>
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: DrawIn((_, t) {
            t0 = t;
            return Text('$reading');
          }),
        ),
      );

  testWidgets('a mark draws in once, and a new reading does not replay it',
      (t) async {
    await t.pumpWidget(app());
    expect(t0, lessThan(1));
    await t.pumpAndSettle();
    expect(t0, 1);
    await t.pumpWidget(app(reading: 2));
    expect(t0, 1, reason: 'the reading changed, the drawing stays');
    await t.pump(const Duration(milliseconds: 50));
    expect(t0, 1);
  });

  testWidgets('reduced motion shows the finished mark on the first frame',
      (t) async {
    await t.pumpWidget(app(reduced: true));
    expect(t0, 1);
  });
}
