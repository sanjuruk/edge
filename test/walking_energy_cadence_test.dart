// A walk under the heart-rate gate has to price into active energy from the
// step sources a user really has. The energy term needs 100 steps/min in a
// minute; the phone's steps were banked per hour and the strap's on-chip
// counter never reached the term, so 6,000 steps in two walks read 0 kcal.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/compute/profile.dart';
import 'package:openstrap_edge/compute/substrate.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/step_calibration.dart';
import 'package:openstrap_edge/health/phone_pedometer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _spm = 110;

DateTime _day() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - 1);
}

int _sec(DateTime t) => t.millisecondsSinceEpoch ~/ 1000;

/// Two walks, 08:10-08:40 and 09:10-09:40.
bool _walking(int sec, DateTime day) {
  final m = (sec - _sec(DateTime(day.year, day.month, day.day, 8))) / 60;
  return (m >= 10 && m < 40) || (m >= 70 && m < 100);
}

Substrate _sub(DateTime day, {bool counter = false}) {
  final t0 = _sec(DateTime(day.year, day.month, day.day, 7));
  const n = 4 * 3600;
  final steps = <int>[];
  var c = 0.0;
  for (var i = 0; i < n; i++) {
    if (_walking(t0 + i, day)) c += _spm / 60;
    steps.add(counter ? c.floor() : -1);
  }
  return Substrate(
    tsSec: [for (var i = 0; i < n; i++) t0 + i],
    // 95 bpm is below the gate for this profile, so only cadence can bill it.
    hr: [for (var i = 0; i < n; i++) _walking(t0 + i, day) ? 95 : 62],
    rrTsMs: const [],
    rrMs: const [],
    ax: List.filled(n, 0),
    ay: List.filled(n, 0),
    az: List.filled(n, 1),
    spo2Red: List.filled(n, 0),
    spo2Ir: List.filled(n, 0),
    skinTemp: List.filled(n, 0),
    skinContact: List.filled(n, 0),
    stepCount: steps,
    deviceFamily: counter ? 'gen5' : 'gen4',
  );
}

double _active(Substrate s, List<List<int>> spans) {
  final scalars = <String, dynamic>{};
  DerivationEngine.applyDayActivity(
    bundle: {},
    scalars: scalars,
    daySub: s,
    profile: const Profile(ageYears: 30, sex: 'm', weightKg: 75, heightCm: 178),
    sleepOnsetSec: 0,
    sleepOffsetSec: 0,
    dayStartSec: s.tsSec.first,
    dayCalendarEndSec: s.tsSec.last + 1,
    dataNowSec: s.tsSec.last + 1,
    restingHr: 49,
    stepSpans: spans,
  );
  return scalars['calories'] as double;
}

// 60 min at 110 spm = 4 METs, so 3 basal-minutes of surplus each.
const _basalPerMin = (10 * 75 + 6.25 * 178 - 5 * 30 + 5) / 1440;
const _expected = 60 * 3 * _basalPerMin;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'openstrap_walking_energy_cadence_test.db';
  });
  tearDownAll(() => LocalDb.close());
  setUp(() async => (await LocalDb.instance).delete('live_coverage'));

  Future<int?> read(DateTime from, DateTime to, DateTime day) async {
    var s = 0;
    for (var t = _sec(from); t < _sec(to); t += 60) {
      if (_walking(t, day)) s += _spm;
    }
    return s;
  }

  test('phone steps from two walks price into active energy', () async {
    final day = _day();
    var calls = 0;
    final total = await PhonePedometer(stepReader: (a, b) {
      calls++;
      return read(a, b, day);
    }).syncDay(day);
    expect(total, 60 * _spm);

    final r = await LocalDb.resolvedStepsForDay(dayLabelOf(day));
    expect(r.total, total, reason: 'finer windows must not move the count');
    expect(
        _active(_sub(day), [
          for (final s in r.spans) [s.startTs, s.endTs, s.steps]
        ]),
        closeTo(_expected, 1));
    // 23-25 hours, plus 11 for each of the two hours with a walk.
    expect(calls, inInclusiveRange(23 + 22, 25 + 22));
  });

  test('an hour that cannot hold a walk costs no extra reads', () async {
    final day = _day();
    var calls = 0;
    await PhonePedometer(stepReader: (a, b) async {
      calls++;
      return PhonePedometer.kWalkSplitMinSteps - 1;
    }).syncDay(day);
    expect(calls, inInclusiveRange(23, 25));
  });

  test('a failed or uncovered finer read keeps the whole hour', () async {
    final day = _day();
    for (final bad in [null, PhonePedometer.intervalNotCovered]) {
      final total = await PhonePedometer(
        stepReader: (a, b) async =>
            b.difference(a) < const Duration(hours: 1) ? bad : 600,
      ).syncDay(day);
      final rows = await LocalDb.phoneCoverageForDay(dayLabelOf(day));
      expect(total, rows.length * 600);
      expect(rows.length, inInclusiveRange(23, 25));
    }
  });

  test('the strap counter prices its own walks when it is the step source', () {
    final s = _sub(_day(), counter: true);
    final spans = DerivationEngine.counterCadenceSpans(s, 0, null)!;
    expect(_active(s, spans), closeTo(_expected, 5));
    // Calibrated cadence, like the calibrated count: 110 x 0.8 is under 100.
    const slow = StepCalibrationProfile(
        deviceFamily: 'gen5', wearing: 1, factor: .8, nDays: 5, version: 1);
    expect(slow.isCalibrated, isTrue);
    expect(_active(s, DerivationEngine.counterCadenceSpans(s, 0, slow)!), 0);
  });

  test('the counter stays out when another source counted more', () {
    final day = _day();
    final s = _sub(day, counter: true);
    expect(DerivationEngine.counterCadenceSpans(s, 60 * _spm + 1, null), isNull);
    expect(DerivationEngine.counterCadenceSpans(_sub(day), 0, null), isNull);
  });
}
