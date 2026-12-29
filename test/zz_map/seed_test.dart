import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../support/synthetic_day.dart';
import 'fixture.dart';
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('seed', () async {
    sqfliteFfiInit(); databaseFactory = databaseFactoryFfi;
    final out = Platform.environment['MAPDB']!;
    LocalDb.dbName = out;
    if (File(out).existsSync()) File(out).deleteSync();
    await LocalDb.upsertDevice(adapterId: 'whoop_gen4', remoteId: 'AA:BB:CC:00:00:01', label: 'WHOOP 4C0000001');
    final base = SyntheticDay.sec(dayAgo(nDays + 1)) ;
    final nowS = SyntheticDay.sec(now0) - 240;
    var from = 0;
    for (var ago = nDays; ago >= 0; ago--) {
      final sw = Stopwatch()..start();
      final d = MapDay(ago);
      if (from == 0) from = SyntheticDay.sec(d.start);
      var to = SyntheticDay.sec(d.end); if (to > nowS) to = nowS;
      await commit(d, from, to, base); await steps(d, from, to);
      from = to;
      if (d.run && SyntheticDay.sec(d.runEnd) < nowS) {
        await LocalDb.putSession({'id': 'run-$ago', 'start_ts': SyntheticDay.sec(d.runStart), 'end_ts': SyntheticDay.sec(d.runEnd), 'type': 'running', 'status': 'done', 'duration_min': d.runMin, 'source': 'manual', 'device_family': 'gen4', 'created_at': SyntheticDay.sec(d.runStart) * 1000});
      }
      final c = sw.elapsedMilliseconds;
      await DerivationEngine().runDays(profile, {label(d.day)}, force: true);
      final row = await LocalDb.dayResult(label(d.day));
      final p = row == null ? null : jsonDecode(row['payload_json'] as String) as Map;
      final s = (p?['scalars'] as Map?) ?? {};
      print('${label(d.day)} commit ${c}ms derive ${sw.elapsedMilliseconds - c}ms tst ${s['tst_min']} rhr ${s['rhr_nocturnal']} rmssd ${s['rmssd']} strain ${s['strain']} rec ${s['readiness']} steps ${s['steps']} notes ${p?['absent_notes']}');
    }
    await LocalDb.close();
  }, timeout: const Timeout(Duration(minutes: 40)));
}
