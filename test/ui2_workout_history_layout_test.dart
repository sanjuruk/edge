import 'package:flutter/material.dart'; import 'package:flutter/rendering.dart'; import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart'; import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart'; import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart'; import 'package:openstrap_edge/state/units_controller.dart';
import 'package:openstrap_edge/ui2/activity/summary.dart'; import 'package:openstrap_edge/ui2/grammar.dart'; import 'package:openstrap_edge/ui2/screens/workout_screen.dart';
import 'package:openstrap_edge/ui2/screens/log_workout.dart'; import 'package:openstrap_edge/ui2/theme.dart'; import 'package:path/path.dart' as p; import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart'; import 'package:sqflite_common_ffi/sqflite_ffi.dart';
// Relative, not a fixed date: History shows the last 30 days by default.
final _now = DateTime.now();
class _HistoryRepo extends LocalRepository { @override Future<Map<String, dynamic>> getProfile() async => {'weight_kg': 70.0}; @override
  Future<Map<String, dynamic>> getInsights() async => {}; @override
  Future<Map<String, dynamic>> getRecords() async => {'workouts_tracked': 1}; @override Future<Map<String, dynamic>> getChart(String metric,
          {int? from, int? to, Set<String> signals = const {}}) async => {'points': []}; @override
  Future<Map<String, dynamic>> getWorkouts({String range = 'month'}) async => { 'workouts': [ { 'id': 'layout-session', 'type': 'running',
            'start_ts': DateTime(_now.year, _now.month, _now.day - 2, 7).millisecondsSinceEpoch ~/ 1000,
            // 15 minutes paused: the end is later than start + duration.
            'end_ts': DateTime(_now.year, _now.month, _now.day - 2, 7, 57).millisecondsSinceEpoch ~/ 1000, 'duration_min': 42, 'strain': 8.1, 'calories': 410, 'max_hr': 171, }, ], }; }

Widget _app(AppState app, Locale locale, double scale) => MultiProvider(
        providers: [
          ChangeNotifierProvider<AppState>.value(value: app),
          ChangeNotifierProvider<UnitsController>(
              create: (_) => UnitsController.seed(UnitSystem.metric)),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!),
          home: const Scaffold(body: WorkoutScreen()),
        ));

void main() { setUpAll(() async { sqfliteFfiInit();
    // Layout is under test. Keep SQLite replies on the widget test's event loop so rendering needs no real-time waits for another isolate.
    databaseFactory = databaseFactoryFfiNoIsolate; await LocalDb.close(); LocalDb.dbName = 'ui2_workout_history_layout_test.db';
    final dir = await databaseFactory.getDatabasesPath(); await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    await LocalDb.instance; }); tearDownAll(() async => LocalDb.close());
  for (final scale in [1.0, 1.3]) { testWidgets('German History at 390 px and ${scale}x keeps the row usable and the time fix one tap away', (t) async {
      // WHY: CLAIM(history-retime-fits). The German "Fix the times" label once overflowed the History card at 1.3x.
      SharedPreferences.setMockInitialValues({}); await Prefs.ensureLoaded(); t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1; addTearDown(t.view.reset); final app = AppState.forTesting()..repo = _HistoryRepo();
      addTearDown(app.dispose); final l = lookupAppLocalizations(const Locale('de')); await t.pumpWidget(_app(app, const Locale('de'), scale)); await t.pumpAndSettle();
      await t.ensureVisible(find.text(l.workoutTabHistory)); await t.pumpAndSettle(); await t.tap(find.text(l.workoutTabHistory));
      await t.pumpAndSettle();
      // The row holds one line of facts and its delete control. The time fix is on the session's own page.
      expect(find.text(l.workoutFixTimes), findsNothing); final delete = find.byWidgetPredicate((w) => w is Pressable && w.semanticLabel == l.workoutDeleteSessionLabel);
      await t.ensureVisible(delete); await t.pumpAndSettle(); expect(delete.hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.textContaining('42')); await t.pumpAndSettle(); expect(find.byType(ActivitySummary), findsOneWidget);
      final label = find.text(l.workoutFixTimes); await t.scrollUntilVisible(label, 300, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);
      await t.pumpAndSettle(); expect(label.hitTestable(), findsOneWidget);
      expect(t.renderObject<RenderParagraph>(label).didExceedMaxLines, isFalse, reason: 'the action stays readable in full');
      await t.tap(label); await t.pumpAndSettle(); expect(find.byType(ActivitySummary), findsNothing, reason: 'the page with the old times closes');
      expect(t.takeException(), isNull); await t.pumpWidget(const SizedBox()); }); } 
  testWidgets('a session opened from the Activity tab can have its times fixed',
      (t) async {
    // Catches: the fix offered only on the way in through History.
    SharedPreferences.setMockInitialValues({});
    await Prefs.ensureLoaded();
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = AppState.forTesting()..repo = _HistoryRepo();
    addTearDown(app.dispose);
    await t.pumpWidget(_app(app, const Locale('en'), 1));
    await t.pumpAndSettle();
    final row = find.text('42m');
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
    await t.pumpAndSettle();
    expect(find.byType(ActivitySummary), findsOneWidget);
    final fix = find.text('Fix the times');
    await t.scrollUntilVisible(fix, 300,
        scrollable: find
            .byWidgetPredicate((w) =>
                w is Scrollable && w.axisDirection == AxisDirection.down)
            .first);
    await t.pumpAndSettle();
    await t.tap(fix);
    await t.pumpAndSettle();
    expect(find.byType(ActivitySummary), findsNothing,
        reason: 'the page with the old times closes');
    // On the stored end, pauses included.
    expect(t.widget<LogWorkout>(find.byType(LogWorkout)).end,
        DateTime(_now.year, _now.month, _now.day - 2, 7, 57));
    await t.pumpWidget(const SizedBox());
  });
}
