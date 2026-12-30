// The nights AppState.setSleepOverride must not store.
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> dropDb() async => databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName));

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_sleep_override_refusal_test.db';
    await dropDb();
  });

  tearDownAll(() async {
    await LocalDb.close();
    await dropDb();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
    await (await LocalDb.instance).delete('sleep_override');
  });

  final bed = DateTime(2026, 12, 4, 23), wake = DateTime(2026, 12, 5, 7);
  int sec(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

  test('a corrected night over a logged nap is refused', () async {
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    addTearDown(() async => (await LocalDb.instance).delete('sleep_nap'));
    // On the day the night started, not the day it is filed under.
    await LocalDb.putNapEdit(
        dayId: '2026-12-04',
        startTs: sec(DateTime(2026, 12, 4, 23, 10)),
        endTs: sec(DateTime(2026, 12, 4, 23, 40)),
        source: 'manual');
    await expectLater(
        app.setSleepOverride('2026-12-05', bed, wake, requireSubstrate: false),
        throwsA(isA<SleepCorrectionUnavailable>()
            .having((e) => e.napOverlap, 'napOverlap', isTrue)));
    expect(await LocalDb.getSleepOverride('2026-12-05'), isNull);
  });

  test('a day with no recordings is refused unless told otherwise', () async {
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    await expectLater(app.setSleepOverride('2026-12-05', bed, wake),
        throwsA(isA<SleepCorrectionUnavailable>()));
    await app.setSleepOverride('2026-12-05', bed, wake,
        requireSubstrate: false);
    expect(await LocalDb.sleepOverrideDays(), contains('2026-12-05'));
  });

  test('a pruned day is refused even without the substrate requirement',
      () async {
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    await LocalDb.setCursor(
        'decoded_pruned_before', '${sec(DateTime(2026, 12, 10))}');
    addTearDown(() async => (await LocalDb.instance).delete('sync_cursor',
        where: 'name = ?', whereArgs: ['decoded_pruned_before']));
    await expectLater(
        app.setSleepOverride('2026-12-05', bed, wake, requireSubstrate: false),
        throwsA(isA<SleepCorrectionUnavailable>()));
  });
}
