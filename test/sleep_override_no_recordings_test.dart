// A sleep window typed before the band has synced the night is stored and
// waits; a night whose recordings were pruned is refused.

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:openstrap_edge/compute/derivation_engine.dart' show kAlgoVersion;
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_sleep_override_no_recordings_test.db';
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });

  tearDownAll(() async {
    await LocalDb.close();
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
    await (await LocalDb.instance).delete('sleep_override');
  });

  final bed = DateTime(2026, 12, 4, 23, 0);
  final wake = DateTime(2026, 12, 5, 7, 0);

  test('a bedtime tap left by the removed button is cleared, a saved night stays',
      () async {
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    // exactly the row the button used to write
    await app.setSleepOverride('2026-12-05', bed, wake,
        requireSubstrate: false);
    SharedPreferences.setMockInitialValues(
        {'sleep_live_start_ts': 1764900000, 'units_system': 'metric'});
    await Prefs.reload();
    await Prefs.ensureLoaded();
    final sp = await SharedPreferences.getInstance();
    expect(sp.getKeys(), {'units_system'});
    final row = await LocalDb.getSleepOverride('2026-12-05');
    expect(row?['source'], 'manual');
    expect(row?['onset_ts'], bed.millisecondsSinceEpoch ~/ 1000);
    expect(row?['offset_ts'], wake.millisecondsSinceEpoch ~/ 1000);
  });

  test('the default write still refuses a day with no recordings', () async {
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
    final cut = DateTime(2026, 12, 10).millisecondsSinceEpoch ~/ 1000;
    await LocalDb.setCursor('decoded_pruned_before', '$cut');
    addTearDown(() async => (await LocalDb.instance).delete('sync_cursor',
        where: 'name = ?', whereArgs: ['decoded_pruned_before']));
    await expectLater(
        app.setSleepOverride('2026-12-05', bed, wake, requireSubstrate: false),
        throwsA(isA<SleepCorrectionUnavailable>()));
  });

  test('a no-recordings day whose stored night the prune cut into is refused',
      () async {
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    final db = await LocalDb.instance;
    await db.insert('day_result', {
      'day_id': '2026-12-05',
      'algo_version': kAlgoVersion,
      'rhr': 55.0,
      'payload_json': '{}',
      'computed_at': 1,
    });
    // cut at midnight starting the wake day: the day is not pruned whole, but
    // the typed bedtime (the evening before) is behind the cut
    final cut = DateTime(2026, 12, 5).millisecondsSinceEpoch ~/ 1000;
    await LocalDb.setCursor('decoded_pruned_before', '$cut');
    addTearDown(() async {
      await db.delete('day_result');
      await db.delete('sync_cursor',
          where: 'name = ?', whereArgs: ['decoded_pruned_before']);
    });
    await expectLater(
        app.setSleepOverride('2026-12-05', bed, wake, requireSubstrate: false),
        throwsA(isA<SleepCorrectionUnavailable>()
            .having((e) => e.eveningPruned, 'eveningPruned', true)));
    expect(await LocalDb.sleepOverrideDays(), isEmpty);
  });
}
