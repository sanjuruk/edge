// A past day on Health draws that day's own rows. The skin temperature used to
// be the latest night's on every day, and resting heart rate and sleep were
// left out although both are stored.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

String _ago(int n) {
  final d = DateTime.now();
  return dayLabelOf(DateTime(d.year, d.month, d.day - n));
}

class _Repo extends LocalRepository {
  @override
  Future<Map<String, dynamic>> getToday() async => {
        'status': {'today_day': _ago(0)},
        'skin_temp': {'value': 0.2, 'dev_c': 0.9},
      };
  @override
  Future<List<String>> availableDays() async => [_ago(0), _ago(1), _ago(2)];
  @override
  Future<Map<String, dynamic>> getDayHeart(String date) async => date == _ago(1)
      ? {
          'resting_hr': 57,
          'skin_temp': {'value': -0.4, 'dev_c': -0.3},
        }
      : const {'skin_temp': {'value': null}};
  @override
  Future<Map<String, dynamic>> getDaySleepV2(String date) async =>
      date == _ago(1) ? const {'duration_min': 432} : const {};
  @override
  Future<Map<String, dynamic>> getDayLungs(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getDayTimeline(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getDayWear(String date) async =>
      const {'worn_min': 600};
  @override
  Future<Map<String, dynamic>> getDayHrv(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getInsights() async => const {};
  @override
  Future<Map<String, dynamic>> getProfile() async => const {};
  @override
  Future<Map<String, dynamic>> getChart(String metric,
          {int? from, int? to, Set<String> signals = const {}}) async =>
      const {};
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a past day shows its own night, and nothing borrowed', (t) async {
    t.view.physicalSize = const Size(390 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    app.repo = _Repo();
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: ChangeNotifierProvider<AppState>.value(
          value: app, child: const Scaffold(body: HealthScreen())),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('0.9'), findsOneWidget);
    expect(find.text('Back to today'), findsNothing);

    await t.tap(find.bySemanticsLabel('Previous day'));
    await t.pumpAndSettle();
    expect(find.text('57'), findsOneWidget);
    expect(find.text('7h 12m'), findsOneWidget);
    expect(find.textContaining('0.3'), findsOneWidget);
    expect(find.textContaining('0.9'), findsNothing);

    // No night here: no reading, and today's is not lent to it.
    await t.tap(find.bySemanticsLabel('Previous day'));
    await t.pumpAndSettle();
    expect(find.text('Wear time'), findsOneWidget);
    expect(find.text('Skin temperature'), findsNothing);
    expect(find.text('Resting heart rate'), findsNothing);

    await t.tap(find.text('Back to today'));
    await t.pumpAndSettle();
    expect(find.textContaining('0.9'), findsOneWidget);
    expect(find.text('Back to today'), findsNothing);
  });
}
