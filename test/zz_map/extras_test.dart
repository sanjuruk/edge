import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/journal_fields.dart';
import 'package:openstrap_edge/data/med_store.dart';
import 'package:openstrap_edge/data/nutrition_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../support/synthetic_day.dart';
import 'fixture.dart';
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  test('extras', () async {
    sqfliteFfiInit(); databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = Platform.environment['MAPDB']!;
    final db = await LocalDb.instance;
    int at(int ago, int h, [int m = 0]) => SyntheticDay.sec(DateTime(now0.year, now0.month, now0.day - ago, h, m));
    // today again, with a morning run
    final d = MapDay.today();
    final from = at(0, 6, 55), to = SyntheticDay.sec(now0) - 240;
    for (final t in ['decoded_onehz', 'decoded_rr']) { await db.delete(t, where: 'ts_ms >= ?', whereArgs: [from * 1000]); }
    await db.delete('live_coverage', where: 'start_ts >= ?', whereArgs: [at(0, 6)]);
    await commit(d, from, to, SyntheticDay.sec(dayAgo(nDays + 1)));
    await steps(d, at(0, 6), to);
    Future<void> session(String id, int s, int min, String type) => LocalDb.putSession({'id': id, 'start_ts': s, 'end_ts': s + min * 60, 'type': type, 'status': 'done', 'duration_min': min, 'source': 'manual', 'device_family': 'gen4', 'created_at': s * 1000});
    await session('run-0', at(0, 7, 35), d.runMin, 'running');
    for (final (i, ago) in [2, 5, 9, 12, 16, 19, 23].indexed) {
      final s = at(ago, 18, 5);
      await session('lift-$ago', s, 48, 'weight_training');
      final sets = <Map<String, Object?>>[];
      for (final (k, kg, reps) in [('squat', 82.5, 6), ('bench_press', 62.5, 8), ('barbell_row', 55.0, 10)]) {
        for (var n = 0; n < 3; n++) sets.add({'exercise_key': k, 'set_index': n, 'reps': reps - (n == 2 ? 1 : 0), 'load_kg': kg - i * 1.25, 'at_ts': s + (sets.length + 1) * 240});
      }
      await LocalDb.saveStrengthSets('lift-$ago', sets);
    }
    const none = JournalMetricValue(0);
    for (var ago = 0; ago < 30; ago++) {
      await LocalDb.putJournalMetrics(label(dayAgo(ago)), {
        'mood': JournalMetricValue(3 + (ago * 7 % 3)), 'energy': JournalMetricValue(2 + (ago * 5 % 4)),
        'water_ml': JournalMetricValue(ago == 0 ? 750 : 1500 + (ago * 250 % 1000)), 'caffeine_mg': JournalMetricValue(80.0 + (ago % 3) * 80, atMinuteOfDay: 9 * 60 + (ago % 4) * 60),
        if (ago % 4 == 1) 'alcohol_units': const JournalMetricValue(2), if (ago % 3 == 0) 'weight_kg': JournalMetricValue(72.4 - (30 - ago) * .02),
        if (ago % 5 != 2) 'custom_stretching': const JournalMetricValue(1),
      });
    }
    await LocalDb.putJournal(label(dayAgo(0)), '["late meal"]', 'Legs a bit heavy.');
    await LocalDb.putJournalFieldDef(const JournalFieldSpec(key: 'custom_stretching', label: 'Stretching', kind: JournalFieldKind.rating, unit: '', max: 1, step: 1, custom: true));
    Future<void> food(int ago, String meal, String l, int h, double k, double p, double c, double f) => NutritionDb.put(db, FoodEntry(id: 'f$ago$meal$h', date: label(dayAgo(ago)), meal: meal, label: l, atTs: at(ago, h), quantity: 1, unit: 'serving', kcal: k, proteinG: p, carbsG: c, fatG: f, confirmed: true));
    for (var ago = 0; ago < 8; ago++) {
      await food(ago, 'breakfast', 'Oats with yoghurt', 8, 420, 24, 58, 11);
      if (ago > 0) { await food(ago, 'lunch', 'Lentil bowl', 13, 610, 31, 82, 16); await food(ago, 'dinner', 'Rice, tofu, greens', 19, 700, 38, 84, 21); await food(ago, 'snack', 'Banana', 16, 105, 1, 27, 0); }
    }
    final created = at(20, 8) * 1000;
    await MedDb.putDef(db, MedDef(key: 'vitamin_d', label: 'Vitamin D', doseValue: 1000, doseUnit: 'IU', kind: 'supplement', schedule: [const MedSchedule(8 * 60, [])], createdAt: created));
    await MedDb.putDef(db, MedDef(key: 'magnesium', label: 'Magnesium', doseValue: 200, doseUnit: 'mg', kind: 'supplement', schedule: [const MedSchedule(21 * 60, [])], createdAt: created));
    await LocalDb.upsertAlarm({'id': 'a1', 'hour': 6, 'minute': 45, 'weekdays_mask': 31, 'label': 'Work', 'enabled': 1, 'smart_window_minutes': 20, 'updated_at': created});
    for (final (i, m) in [('ferritin', 74.0, 'ng/mL'), ('vitamin_d', 31.0, 'ng/mL')].indexed) { await LocalDb.putLabResult(marker: m.$1, takenOn: label(dayAgo(40 + i)), value: m.$2, unit: m.$3); }
    await LocalDb.putWorkoutSuggestion({'id': 's1', 'start_ts': at(1, 17, 10), 'end_ts': at(1, 17, 52), 'sport': 'cycling', 'avg_bpm': 128, 'peak_bpm': 151});
    await DerivationEngine().runDays(profile, {label(dayAgo(1)), label(dayAgo(0))}, force: true);
    final s = (jsonDecode((await LocalDb.dayResult(label(dayAgo(0))))!['payload_json'] as String) as Map)['scalars'];
    print('TODAY $s');
    await LocalDb.close();
  }, timeout: const Timeout(Duration(minutes: 5)));
}
