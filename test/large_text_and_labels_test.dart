// Very large text, and what a screen reader says: the finds of the iPhone
// check of the redesign.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

class _Repo extends LocalRepository {
  @override
  Future<Map<String, dynamic>> getToday() async => {
        'daily': {
          'steps': {'value': 40, 'confidence': .8, 'tier': 'ESTIMATE'},
          'calories': {'value': 300, 'confidence': .8, 'tier': 'ESTIMATE'},
        },
        'sleep': const {},
        'step_goal': 10000,
        'status': {'today_day': todayLabel()},
      };
  @override
  Future<Map<String, dynamic>> getInsights() async => const {};
  @override
  Future<Map<String, dynamic>> getProfile() async =>
      {'name': 'Alex', 'step_goal': 10000};
  @override
  Future<List<String>> availableDays() async => [todayLabel()];
}

Future<void> _home(WidgetTester t, double scale) async {
  final app = AppState.forTesting();
  addTearDown(app.dispose);
  app.repo = _Repo();
  t.view.physicalSize = const Size(390 * 3, 6000 * 3);
  t.view.devicePixelRatio = 3;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: ChangeNotifierProvider<AppState>.value(
      value: app,
      child: const Scaffold(body: HomeScreen(hour: 9)),
    ),
  ));
  for (var i = 0; i < 40; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
}

void main() {
  testWidgets('At a glance puts one tile on a line at large text', (t) async {
    await _home(t, 2);
    final lefts = {
      for (final e in find.byType(SignalCard).evaluate())
        t.getTopLeft(find.byWidget(e.widget)).dx,
    };
    expect(find.byType(SignalCard).evaluate().length, greaterThan(1));
    expect(lefts, hasLength(1));
  });

  testWidgets('a ring is read once', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: const Scaffold(
        body: RingTrio(
            d: HomeData(
                strain: Metric(value: 12.4, confidence: 1, tier: MetricTier.high))),
      ),
    ));
    await t.pumpAndSettle();
    final ring = find.ancestor(
        of: find.text('Strain'), matching: find.byType(Pressable));
    final label = t.getSemantics(ring.first).label;
    expect('Strain'.allMatches(label), hasLength(1), reason: label);
    expect('12.4'.allMatches(label), hasLength(1), reason: label);
    h.dispose();
  });

  testWidgets('a row with no value keeps no empty line at large text',
      (t) async {
    Future<double> height(String value) async {
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
              body: Column(children: [
            MetricRow('Steps', value, sub: 'Not recorded'),
          ])),
        ),
      ));
      return t.getSize(find.byType(MetricRow)).height;
    }

    expect(await height(''), lessThan(await height('40') - 20));
  });

  testWidgets('a deep dive keeps the unit beside its number', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: const Scaffold(
          body: DeepDiveCard('Heart rate variability', '51', 'ms', 'Open',
              C.green)),
    ));
    expect(
        t.getTopLeft(find.text('ms')).dx - t.getTopRight(find.text('51')).dx,
        S.x1);
  });

  testWidgets('the letter in the profile circle stays inside it', (t) async {
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    app.user = {'name': 'Alex'};
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(3)),
        child: ChangeNotifierProvider<AppState>.value(
          value: app,
          child: const Center(child: AvatarCircle(size: 40)),
        ),
      ),
    ));
    final circle = t.getRect(find.byType(AvatarCircle));
    final letter = t.getRect(find.text('A'));
    expect(letter.height, lessThan(circle.height));
    expect((letter.center - circle.center).distance, lessThan(1));
  });
}
