// Opening the app after waking shows today's recovery greyed, without waiting
// for the band's data to run 30 min past the wake. It never settles the night:
// overnight_state, and so the pin, keep their own rule (#448).

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/local_repository_impl.dart';
import 'package:openstrap_edge/models/payloads.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/process_tz.dart';

void main() {
  final now = DateTime.now();
  final nowSec = now.millisecondsSinceEpoch ~/ 1000;
  // Ten minutes awake, after seven hours of sleep.
  final wake = nowSec - 600;
  final onset = wake - 7 * 3600;
  DateTime at(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_recovery_app_open_test.db';
    // The rows are judged against the real clock, so put local time at about
    // 09:00 whenever this runs: the wake has to be past the 03:00 guard.
    setProcessTz('TST${now.toUtc().hour - 9}');
  });

  Future<void> wipe() async {
    await LocalDb.close();
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), LocalDb.dbName),
    );
  }

  setUp(() async {
    LocalDb.debugResetAppOpen();
    await wipe();
  });

  tearDownAll(() async {
    LocalDb.debugResetAppOpen();
    await wipe();
    setProcessTz(null);
  });

  Future<void> seed({required int wakeSec, required int edgeSec}) async {
    final window = {'onset_ms': onset * 1000, 'offset_ms': wakeSec * 1000};
    await LocalDb.putDayResult(
      dayId: todayLabel(),
      algoVersion: kAlgoVersion,
      payloadJson: jsonEncode({
        'data_edge_sec': edgeSec,
        'scalars': {'readiness': 61, 'rhr': 52, 'rmssd': 48},
        'sleep': {
          'window': {'value': window},
          'accounting': {
            'value': {'tst_sec': 25200},
          },
        },
      }),
      windowJson: jsonEncode(window),
    );
    await LocalDb.refreshComputeFreshness();
  }

  Future<(String?, int?)> shown() async {
    final t = await LocalRepositoryImpl(getProfileMap: () => {}).getToday();
    expect((t['status'] as Map)['overnight_state'], isNot('ready'),
        reason: 'opening the app never settles the night');
    final h = todayHeadlineOf(t);
    return (h['recovery_state'] as String?, (h['recovery'] as num?)?.round());
  }

  const sleeping = ('night_in_progress', null);
  const grey = ('provisional', 61);

  test('app open and band caught up → the number, greyed', () async {
    await seed(wakeSec: wake, edgeSec: nowSec);
    expect(await shown(), sleeping, reason: 'nobody has opened the app');

    LocalDb.setAppOpen(true, now: at(nowSec - 60));
    await LocalDb.refreshComputeFreshness();
    expect(await shown(), grey);
    expect(await LocalDb.headlinePinFor(todayLabel()), isNull);
  });

  test('a half-finished sync stays "Sleeping" until the rest arrives',
      () async {
    LocalDb.setAppOpen(true, now: at(nowSec - 60));
    final midNight = nowSec - 2 * 3600;
    await seed(wakeSec: midNight, edgeSec: midNight);
    expect(await shown(), sleeping);

    await seed(wakeSec: wake, edgeSec: nowSec);
    expect(await shown(), grey);
  });

  test('leaving and reopening before the next sync keeps the number', () async {
    LocalDb.setAppOpen(true, now: at(nowSec - 480));
    await seed(wakeSec: wake, edgeSec: nowSec - 470);
    expect(await shown(), grey);

    LocalDb.setAppOpen(false, now: at(nowSec - 400));
    await LocalDb.refreshComputeFreshness();
    expect(await shown(), grey);

    LocalDb.setAppOpen(true, now: at(nowSec));
    await LocalDb.refreshComputeFreshness();
    expect(await shown(), grey);
  });

  test('sleeping on after a look at the app goes back to "Sleeping"', () async {
    final firstWake = nowSec - 3 * 3600;
    LocalDb.setAppOpen(true, now: at(firstWake + 60));
    LocalDb.setAppOpen(false, now: at(firstWake + 120));
    await seed(wakeSec: firstWake, edgeSec: firstWake + 100);
    expect(await shown(), grey);

    // A background sync finds more sleep, with no one in the app.
    await seed(wakeSec: wake, edgeSec: wake + 60);
    expect(await shown(), sleeping);
  });
}
