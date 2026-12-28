import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/start_card.dart';
import 'package:openstrap_edge/ui2/theme.dart';

/// The start card at a real phone width, inside the list the Activity tab puts
/// it in.
void main() {
  Future<void> pump(WidgetTester t,
      {double scale = 1.0,
      VoidCallback? onTap,
      List<Widget> quick = const []}) async {
    t.view.physicalSize = const Size(390 * 2, 844 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (c) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                StartCard(
                  label: 'Start a session',
                  count: 71,
                  noun: 'activities',
                  asset: 'mascot_workout.png',
                  accent: C.purple,
                  onTap: onTap,
                  quick: quick,
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    await t.pump();
  }

  testWidgets('it sits in the page column and says what it opens', (t) async {
    await pump(t);
    expect(t.takeException(), isNull);
    final card = t.getRect(find.byType(StartCard));
    expect((card.left, card.right), (16, 374));
    expect(find.text('Start a session'), findsOneWidget);
    expect(find.text('71 activities'), findsOneWidget);
    expect(find.text('Pick one and go'), findsOneWidget);
  });

  testWidgets('one tap starts, and a shortcut does not also open the picker',
      (t) async {
    var picker = 0, run = 0;
    await pump(t, onTap: () => picker++, quick: [
      TextButton(onPressed: () => run++, child: const Text('Running')),
    ]);
    await t.tap(find.text('Start a session'));
    await t.tap(find.text('Running'));
    expect((picker, run), (1, 1));
  });

  testWidgets('nothing overflows at any text size', (t) async {
    for (final s in [1.0, 1.3, 2.0, 3.1]) {
      await pump(t, scale: s);
      expect(t.takeException(), isNull, reason: '$s');
    }
  });
}
