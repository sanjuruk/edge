// Today's doses and habits are ticked in the Log sheet itself, through the
// same writes as their pages: two taps from Today, and a second tap undoes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/journal_fields.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/data/med_store.dart';
import 'package:openstrap_edge/models/activity_suggestion.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/due_today.dart';
import 'package:openstrap_edge/ui2/screens/log_sheet.dart';
import 'package:openstrap_edge/ui2/screens/wellness_screen.dart' show CheckDot;
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

JournalFieldSpec _habit(String key, String label, {int weekdays = 127}) =>
    JournalFieldSpec(
        key: key, label: label, kind: JournalFieldKind.rating, unit: '',
        max: 1, step: 1, custom: true, weekdays: weekdays);

class _Repo extends LocalRepository {
  List<JournalFieldSpec> habits = [_habit('custom_read', 'Read')];
  final values = <String, JournalMetricValue>{'mood': const JournalMetricValue(3)};
  bool fail = false;

  @override
  Future<List<ActivitySuggestion>> pendingActivities() async => const [];
  @override
  Future<List<JournalFieldSpec>> getJournalFields() async => habits;
  @override
  Future<Map<String, JournalMetricValue>> getJournalMetrics(String d) async =>
      {...values};
  @override
  Future<void> editJournalMetrics(String date,
      void Function(Map<String, JournalMetricValue> values) edit) async {
    if (fail) throw StateError('locked');
    edit(values);
  }
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    await LocalDb.close();
    LocalDb.dbName = 'log_due_today_test.db';
    await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName));
    await LocalDb.instance;
  });
  tearDownAll(LocalDb.close);
  setUp(() async {
    final db = await LocalDb.instance;
    await db.delete('med_dose');
    await db.delete('med_def');
  });

  Future<void> med(String key, String label) async => MedDb.putDef(
      await LocalDb.instance,
      MedDef(
          key: key, label: label, doseValue: 200, doseUnit: 'mg',
          kind: 'supplement', schedule: const [MedSchedule(8 * 60, [])],
          createdAt: DateTime(2020).millisecondsSinceEpoch));

  Future<int> taken() async => (await (await LocalDb.instance)
          .query('med_dose', where: 'taken_ts IS NOT NULL'))
      .length;

  Future<_Repo> open(WidgetTester t, {_Repo? repo}) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
    t.view.physicalSize = const Size(390, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = repo ?? _Repo();
    final app = AppState.forTesting()..repo = r;
    addTearDown(app.dispose);
    await t.pumpWidget(ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
            body: Builder(
                builder: (c) => SingleChildScrollView(child: logRow(c)))),
      ),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('Log'));
    await t.pumpAndSettle();
    return r;
  }

  bool ticked(WidgetTester t, String name) => t
      .widget<CheckDot>(find.descendant(
          of: find.ancestor(
              of: find.text(name), matching: find.byType(Pressable)).first,
          matching: find.byType(CheckDot)))
      .on;

  testWidgets('one tap takes a dose and a second undoes it; the sheet stays',
      (t) async {
    await med('mag', 'Magnesium');
    await open(t);
    expect(ticked(t, 'Magnesium'), isFalse);
    await t.tap(find.text('Magnesium'));
    await t.pumpAndSettle();
    expect(ticked(t, 'Magnesium'), isTrue);
    expect(await taken(), 1);
    expect(find.byType(LogSheet), findsOneWidget);
    await t.tap(find.text('Magnesium'));
    await t.pumpAndSettle();
    expect(ticked(t, 'Magnesium'), isFalse);
    expect(await taken(), 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a habit tick keeps the rest of the day\'s journal', (t) async {
    final r = await open(t);
    await t.tap(find.text('Read'));
    await t.pumpAndSettle();
    expect(r.values.keys, unorderedEquals(['mood', 'custom_read']));
    await t.tap(find.text('Read'));
    await t.pumpAndSettle();
    expect(r.values.keys, ['mood']);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a refused write takes the tick back and says so', (t) async {
    await open(t, repo: _Repo()..fail = true);
    await t.tap(find.text('Read'));
    await t.pumpAndSettle();
    expect(ticked(t, 'Read'), isFalse);
    expect(find.text('Could not save. Try again.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('nothing to tick: no list', (t) async {
    await open(t, repo: _Repo()..habits = const []);
    expect(find.byType(DueToday), findsNothing);
    expect(find.text('Food'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('more than four: the open ones first, the rest behind See all',
      (t) async {
    final r = _Repo()
      ..habits = [for (var i = 0; i < 6; i++) _habit('custom_$i', 'Habit $i')]
      ..values['custom_0'] = const JournalMetricValue(1);
    await open(t, repo: r);
    expect(find.byType(CheckDot), findsNWidgets(4));
    expect(find.text('Habit 0'), findsNothing);
    await t.tap(find.text('See all'));
    await t.pumpAndSettle();
    expect(find.byType(CheckDot), findsNWidgets(6));
    expect(ticked(t, 'Habit 0'), isTrue);
    await t.pumpWidget(const SizedBox());
  });

  test('a skipped dose and a habit not due today are left out', () async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
    await med('mag', 'Magnesium');
    final now = DateTime(2026, 12, 30, 12); // a Wednesday
    await MedDb.mark(await LocalDb.instance,
        medKey: 'mag', date: todayLabel(now), slotMin: 8 * 60,
        taken: false, skipped: true);
    final notToday = [
      for (var d = 0; d < 7; d++) 1 << d,
    ].firstWhere((m) => !_habit('x', 'x', weekdays: m).scheduledOn(now));
    final app = AppState.forTesting()
      ..repo = (_Repo()
        ..habits = [
          _habit('custom_a', 'Due'),
          _habit('custom_b', 'Not due', weekdays: notToday),
        ]);
    addTearDown(app.dispose);
    expect([for (final d in await loadDueToday(app, now: now)) d.name],
        ['Due']);
  });
}
