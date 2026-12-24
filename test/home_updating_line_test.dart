// Every stored sync batch queues a derive. Home said "Crunching last night's
// numbers ... sleep, recovery and strain are next" for each one, above the very
// scores it announced. The card is for a night not on screen yet; after that
// the synced-through line says "Updating".

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';

class _Deriving extends AppState {
  _Deriving(this._on) : super.forTesting();
  final bool _on;
  @override
  bool get deriving => _on;
}

Metric _m(num v) => Metric(value: v, confidence: .8, tier: MetricTier.high);

final _card = find.text('Crunching last night\'s numbers');
final _updating = find.textContaining('· Updating');

Future<void> _pump(WidgetTester t, HomeData d, {bool deriving = true}) async {
  final app = _Deriving(deriving);
  addTearDown(app.dispose);
  await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
    value: app,
    child: MaterialApp(
      theme: buildTheme(Brightness.dark),
      home: Scaffold(body: HomeScreen(data: d, hour: 10)),
    ),
  ));
  await t.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('scores on screen: a derive is a word, not a card', (t) async {
    await _pump(
        t,
        HomeData(
            dayId: todayLabel(),
            readiness: _m(48),
            strain: _m(3.1),
            sleepMin: _m(524)));
    expect(_card, findsNothing);
    expect(_updating, findsOneWidget);
  });

  testWidgets('the night is not scored yet: the card stays', (t) async {
    await _pump(t, HomeData(dayId: todayLabel(), strain: _m(3.1)));
    expect(_card, findsOneWidget);
    expect(_updating, findsNothing);
  });

  testWidgets('a settled day with no night does not promise one', (t) async {
    await _pump(
        t,
        HomeData(
            dayId: todayLabel(), strain: _m(3.1), recoveryState: 'final'));
    expect(_card, findsNothing);
    expect(_updating, findsOneWidget);
  });

  testWidgets('nothing running: neither', (t) async {
    await _pump(t, HomeData(dayId: todayLabel(), sleepMin: _m(524)),
        deriving: false);
    expect(_card, findsNothing);
    expect(_updating, findsNothing);
  });
}
