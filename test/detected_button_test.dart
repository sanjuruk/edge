// A small button beside Sessions always opens Detected activities, with a dot
// while something waits, naps included. Before, only a notification opened that
// page, and a waiting nap showed nowhere on Activity.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/models/activity_suggestion.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/state/units_controller.dart';
import 'package:openstrap_edge/theme/theme_controller.dart';
import 'package:openstrap_edge/ui2/screens/detected_activities.dart';
import 'package:openstrap_edge/ui2/screens/workout_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ActivitySuggestion _found(String id, ActivityKind kind) {
  final n = DateTime.now();
  final s = DateTime(n.year, n.month, n.day - 1, 9).millisecondsSinceEpoch ~/
      1000;
  return ActivitySuggestion(id: id, kind: kind, startTs: s,
      endTs: s + 42 * 60, revision: 0, details: const {});
}

class _Repo extends LocalRepository {
  _Repo(this.items);
  List<ActivitySuggestion> items;
  @override
  Future<List<ActivitySuggestion>> pendingActivities() async => [...items];
  @override
  Future<int> pendingActivityCount() async => items.length;
  @override
  Future<void> discardActivity(ActivitySuggestion s) async =>
      items = [for (final i in items) if (i.id != s.id) i];
  @override
  Future<Map<String, dynamic>> getProfile() async => {'weight_kg': 70.0};
  @override
  Future<Map<String, dynamic>> getInsights() async => {};
  @override
  Future<Map<String, dynamic>> getRecords() async => {'workouts_tracked': 0};
  @override
  Future<Map<String, dynamic>> getChart(String metric,
          {int? from, int? to, Set<String> signals = const {}}) async =>
      {'points': []};
  @override
  Future<Map<String, dynamic>> getWorkouts({String range = 'month'}) async =>
      {'workouts': []};
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await LocalDb.close();
    LocalDb.dbName = 'detected_button_test.db';
    await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName));
    await LocalDb.instance;
  });
  tearDownAll(LocalDb.close);

  Future<void> pump(WidgetTester t, List<ActivitySuggestion> items,
      {double width = 390}) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
    t.view.physicalSize = Size(width, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = AppState.forTesting()..repo = _Repo(items);
    addTearDown(app.dispose);
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: app),
        ChangeNotifierProvider<UnitsController>(
            create: (_) => UnitsController.seed(UnitSystem.metric)),
        ChangeNotifierProvider<ThemeController>.value(
            value:
                ThemeController.seed(AppThemeChoice.light, Brightness.light)),
      ],
      child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(body: WorkoutScreen())),
    ));
    await t.pumpAndSettle();
  }

  final button = find.byType(DetectedButton);
  final dot = find.descendant(of: button, matching: find.byType(ReviewDot));

  testWidgets('a waiting nap puts a dot on the button, and only there',
      (t) async {
    final sem = t.ensureSemantics();
    await pump(t, [_found('n', ActivityKind.nap)]);
    expect(dot, findsOneWidget);
    expect(find.byType(ReviewDot), findsOneWidget);
    expect(find.text('Possible nap'), findsNothing);
    expect(find.bySemanticsLabel('Detected activities, 1 to review'),
        findsOneWidget);
    sem.dispose();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('it opens the page, and the dot goes once all is answered',
      (t) async {
    await pump(t,
        [_found('w', ActivityKind.workout), _found('n', ActivityKind.nap)]);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.byType(DetectedActivitiesScreen), findsOneWidget);
    for (final no in ['Not a workout', 'Not a nap']) {
      await t.tap(find.text(no));
      await t.pumpAndSettle();
      await t.tap(find.text('Discard'));
      await t.pumpAndSettle();
    }
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    await t.pumpAndSettle();
    expect(button, findsOneWidget);
    expect(dot, findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('with nothing waiting it is still there, with no dot',
      (t) async {
    final sem = t.ensureSemantics();
    await pump(t, const []);
    expect(dot, findsNothing);
    expect(find.bySemanticsLabel('Detected activities'), findsOneWidget);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.text('Nothing to review'), findsOneWidget);
    sem.dispose();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('"Log a past workout" says only that', (t) async {
    await pump(t, [_found('w', ActivityKind.workout)]);
    expect(find.text('For a session the band missed'), findsOneWidget);
    expect(find.text('1 to review'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('small phone, text at twice the size: it fits, 44 pt to tap',
      (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(t, [_found('n', ActivityKind.nap)], width: 320);
    expect(t.takeException(), isNull);
    expect(t.getSize(button).shortestSide, greaterThanOrEqualTo(44));
    expect(t.getRect(button).right, lessThan(320));
    expect(t.getRect(find.text('History')).right, lessThan(320));
    await t.pumpWidget(const SizedBox());
  });
}
