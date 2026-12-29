import 'dart:io';
import 'dart:math' as math;
import 'package:openstrap_edge/compute/profile.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/data/models.dart';
import '../support/synthetic_day.dart';

const profile = Profile(ageYears: 32, weightKg: 72, heightCm: 176, sex: 'm');
const profileMap = <String, dynamic>{'name': 'Alex', 'age': 32, 'weight_kg': 72, 'height_cm': 176, 'sex': 'm', 'step_goal': 8000};
final int nDays = int.parse(Platform.environment['NDAYS'] ?? '34');
final DateTime now0 = DateTime.now();
String label(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime dayAgo(int n) => DateTime(now0.year, now0.month, now0.day - n);

/// 0 = today. A run on 3 mornings of 7.
bool runsOn(int ago) => ago % 7 == 1 || ago % 7 == 3 || ago % 7 == 6;

class MapDay extends SyntheticDay {
  final bool run;
  MapDay._(super.day, this.run, {super.seed, super.nightHrOffset, super.dayHrOffset, super.bedShiftMin, super.wakeShiftMin, super.runPeakBpm, super.runMin, super.rsaScale});
  factory MapDay.today() => MapDay(0, run: true);
  factory MapDay(int ago, {bool? run}) {
    final r = math.Random(1000 + ago);
    double j(double a) => (r.nextDouble() * 2 - 1) * a;
    // Made up: the last few nights drift a little so the insights have a trend.
    final drift = ago < 4 ? 1.0 : 0.0;
    return MapDay._(dayAgo(ago), run ?? runsOn(ago), seed: 7000 + ago,
        nightHrOffset: j(1.6) + drift * 2.2, dayHrOffset: j(3) + 6,
        bedShiftMin: j(22).round() + (drift * 38).round(), wakeShiftMin: j(18).round(),
        runPeakBpm: 148 + r.nextInt(16), runMin: 28 + r.nextInt(22), rsaScale: .95 + j(.14) - drift * .1);
  }
  @override
  DateTime get runStart => run ? DateTime(day.year, day.month, day.day, 7, 35) : DateTime(day.year, day.month, day.day + 1, 7);
  @override
  DateTime get runEnd => runStart.add(Duration(minutes: runMin));
}

/// Seconds [from, to) of [d] as WHOOP records with counters that never restart.
Future<void> commit(MapDay d, int from, int to, int base) async {
  const batch = 7200;
  final r = math.Random(d.seed);
  final skinNight = 905 + r.nextInt(24);
  for (var b = from; b < to; b += batch) {
    final raws = <RawRecord>[]; final samples = <Sample>[];
    for (var t = b; t < math.min(b + batch, to); t++) {
      if (!d.hr.containsKey(t)) continue;
      final c = t - base;
      raws.add(RawRecord(counter: c, packetType: 0x2F, hex: 'synthetic${c.toRadixString(16)}', capturedAt: t * 1000, recTs: t));
      final (ax, ay, az) = d.accel[t]!;
      final asleep = d.stage.containsKey(t);
      samples.add(Sample(tsEpoch: t, counter: c, hr: d.hr[t]!, rrIntervalsMs: d.rr[t]!, ax: ax, ay: ay, az: az,
          skinTempRaw: asleep ? skinNight + (t ~/ 600) % 5 : 820 + (t ~/ 300) % 30));
    }
    await LocalDb.commitSyncBatch(raws, samples, deviceFamily: 'gen4');
  }
}
Future<void> steps(MapDay d, int from, int to) async {
  final byHour = <int, int>{};
  d.steps.forEach((t, s) { if (t >= from && t < to) byHour[t ~/ 3600] = (byHour[t ~/ 3600] ?? 0) + s; });
  final f = .30 + (d.seed * 37 % 35) / 100;
  for (final e in byHour.entries) {
    final t = e.key * 3600;
    await LocalDb.addLiveCoverage(math.max(t, from), math.min(t + 3600, to), (e.value * f).round(), label(DateTime.fromMillisecondsSinceEpoch(t * 1000)));
  }
}
