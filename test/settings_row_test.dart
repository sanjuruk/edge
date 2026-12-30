// A settings row is ink on the card, uses the phone's own switch, and is read
// out once.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Future<P> _show(WidgetTester t, Widget w,
    {TargetPlatform platform = TargetPlatform.android}) async {
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light).copyWith(platform: platform),
    home: Scaffold(body: ListView(children: [w])),
  ));
  await t.pumpAndSettle();
  return P.of(t.element(find.byType(Scaffold)));
}

void main() {
  testWidgets('the icon is in ink; only a removal is red', (t) async {
    final p = await _show(
        t,
        Column(children: [
          SetRow(Icons.map, C.purple, 'Map on workouts', onTap: () {}),
          SetRow(Icons.delete, C.purple, 'Delete all',
              danger: true, onTap: () {}),
        ]));
    expect(t.widget<Icon>(find.byIcon(Icons.map)).color, p.ink2);
    expect(t.widget<Icon>(find.byIcon(Icons.delete)).color, p.on(C.red));
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('a toggle flips from the whole row on ${platform.name}',
        (t) async {
      final h = t.ensureSemantics();
      var on = false;
      Widget row() => SetRow(Icons.map, C.purple, 'Map on workouts',
          sub: 'Drawn from GPS', toggle: on, onTap: () => on = !on);
      await _show(t, row(), platform: platform);
      await t.tap(find.byType(Switch), warnIfMissed: false);
      expect(on, isTrue, reason: 'a tap on the switch is a tap on the row');
      await _show(t, row(), platform: platform);
      final said = find.semantics.byLabel(RegExp('Map on workouts'));
      expect(said, findsOne);
      expect('Map on workouts'.allMatches(said.evaluate().single.label),
          hasLength(1));
      h.dispose();
    });
  }
}
