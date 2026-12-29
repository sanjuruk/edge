import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

/// The one shape every long button shares: a pill around its label.
void main() {
  Future<void> pump(WidgetTester t, Widget w,
          {double scale = 1, bool contrast = false}) =>
      t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(
              textScaler: TextScaler.linear(scale), highContrast: contrast),
          child: Scaffold(
              body: ListView(padding: const EdgeInsets.all(16), children: [w])),
        ),
      ));

  BoxDecoration pill(WidgetTester t) => t
      .widgetList<Container>(find.descendant(
          of: find.byType(BigButton), matching: find.byType(Container)))
      .map((c) => c.decoration)
      .whereType<BoxDecoration>()
      .first;
  Color ink(WidgetTester t, String s) =>
      t.widget<Text>(find.text(s)).style!.color!;

  testWidgets('is centered, narrower than the page and easy to hit', (t) async {
    var taps = 0;
    await pump(t, BigButton('Log a nap', onTap: () => taps++));
    final r = t.getRect(find.byType(Pressable));
    expect(r.width, lessThan(300));
    expect(r.height, greaterThanOrEqualTo(48));
    expect(r.center.dx, 400);
    await t.tap(find.text('Log a nap'));
    expect(taps, 1);
  });

  testWidgets('large text keeps the whole label', (t) async {
    const label = 'Eine ziemlich lange Beschriftung, die umbricht';
    await pump(t, SizedBox(width: 200, child: BigButton(label, onTap: () {})),
        scale: 2);
    expect(t.takeException(), isNull);
    final text = t.getRect(find.text(label));
    final box = t.getRect(find.byType(Pressable));
    expect(box.contains(text.topLeft) && box.contains(text.bottomRight), isTrue);
  });

  testWidgets('green, red, quiet and off are told apart', (t) async {
    const p = P(false);
    await pump(t, BigButton('Go', onTap: () {}));
    expect(pill(t).gradient!.colors, p.glass(C.green).fill);
    await pump(t, BigButton('Go', danger: true, onTap: () {}));
    expect(pill(t).gradient!.colors, p.glass(C.red).fill);
    await pump(t, BigButton('Go', soft: true, onTap: () {}));
    expect(pill(t).gradient!.colors, p.glass(C.n400).fill);
    expect(ink(t, 'Go'), p.ink);
    await pump(t, const BigButton('Go'));
    // Waiting: no sheen, but still green, outlined and readable.
    expect(pill(t).gradient, isNull);
    expect(ink(t, 'Go'), p.glass(C.green).ink);
    expect((pill(t).border! as Border).top.color, p.glass(C.green).rim);
    // Work in progress is not the same as switched off.
    await pump(t, const BigButton('Go', busy: true));
    expect(pill(t).gradient, isNotNull);
  });

  testWidgets('Increase Contrast draws a full outline', (t) async {
    await pump(t, BigButton('Go', onTap: () {}), contrast: true);
    expect((pill(t).border! as Border).top.color, ink(t, 'Go'));
  });
}
