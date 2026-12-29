import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ai/insights.dart';
import 'package:openstrap_edge/data/day_label.dart';

const _today = '2026-06-30';

String _ago(int n) => dayLabelOf(DateTime(2026, 6, 30 - n));

/// [last] is newest first; the days before it wobble around [usual].
DayValues _days(double usual, List<double?> last,
        {double wobble = 1, int nights = 40}) =>
    {
      for (var i = last.length; i < nights; i++)
        _ago(i): usual + wobble * ((i % 3) - 1),
      for (final (i, v) in last.indexed) _ago(i): ?v,
    };

List<Insight> _find(Map<String, DayValues> s,
        {int? tier = 2,
        bool evening = false,
        bool scores = true,
        Set<InsightKind> quiet = const {}}) =>
    findInsights(s,
        today: _today,
        recoveryTier: tier,
        evening: evening,
        scores: scores,
        quiet: quiet);

void main() {
  test('ordinary days say nothing', () {
    expect(
        _find({
          'rhr': _days(52, [53, 51, 52]),
          'rmssd': _days(60, [57, 62, 59], wobble: 4),
          'tst_min': _days(430, [410, 450, 420], wobble: 20),
          'steps': _days(8000, [100, 7000, 9000], wobble: 1500),
        }),
        isEmpty);
  });

  test('three nights off the usual are said, with how far and how long', () {
    final i = _find({'rhr': _days(52, [57, 56, 56])}).single;
    expect(i.kind, InsightKind.restingHrUp);
    expect(i.days, 3);
    expect(i.change, closeTo(4.3, .1));
  });

  test('two nights, a gap, or a last night that settled stay silent', () {
    expect(_find({'rhr': _days(52, [57, 56])}), isEmpty);
    expect(_find({'rhr': _days(52, [57, null, 56, 56])}), isEmpty);
    expect(_find({'rhr': _days(52, [52, 57, 57, 57])}), isEmpty);
    expect(_find({'rhr': _days(52, [null, 57, 57, 57])}), isEmpty);
  });

  test('a short history has no usual to be off', () {
    expect(_find({'rhr': _days(52, [60, 60, 60], nights: 18)}), isEmpty);
    expect(_find({'rhr': _days(52, [60, 60, 60], nights: 22)}), hasLength(1));
  });

  test('someone whose nights swing needs a bigger change', () {
    expect(_find({'rhr': _days(52, [56, 56, 56], wobble: 6)}), isEmpty);
  });

  test('the advice follows the headline and the hour', () {
    final s = {'rhr': _days(52, [57, 57, 57])};
    InsightAdvice? of({int? tier, bool evening = false, bool scores = true}) =>
        _find(s, tier: tier, evening: evening, scores: scores).single.advice;
    expect(of(tier: 0), InsightAdvice.easyToday);
    expect(of(tier: 0, evening: true), InsightAdvice.bed);
    expect(of(tier: 3), InsightAdvice.bed);
    expect(of(tier: null), InsightAdvice.bed);
    expect(of(tier: null, scores: false), InsightAdvice.watch);
  });

  test('one line each for sleep and body, and bed is said once', () {
    final found = _find({
      'rhr': _days(52, [57, 57, 57]),
      'rmssd': _days(60, [40, 40, 40]),
      'tst_min': _days(430, [350, 350, 350], wobble: 5),
      'sleep_onset_sec': _days(-3600, [0, 0, 0], wobble: 300),
    });
    expect(found, hasLength(2));
    expect(found.where((i) => i.advice == InsightAdvice.bed), hasLength(1));
  });

  test('falling asleep later is in minutes', () {
    final i = _find({
      'sleep_onset_sec': _days(-3600, [0, 0, 0], wobble: 300),
    }).single;
    expect(i.kind, InsightKind.sleepLate);
    expect(i.change, closeTo(60, 6));
  });

  test('strain and steps are judged on finished days', () {
    final s = {
      'strain': _days(9, [0, 15, 15, 15]),
      'steps': _days(9000, [200, 9000, 9000, 9000], wobble: 500),
    };
    final i = _find(s).single;
    expect(i.kind, InsightKind.strainUp);
    expect(i.advice, InsightAdvice.easierSoon);
    expect(_find(s, tier: 1).single.advice, InsightAdvice.easyToday);
    expect(_find(s, scores: false), isEmpty);
  });

  test('the same advice is given once, to the stronger line', () {
    final found = _find({
      'rhr': _days(52, [60, 60, 60]),
      'strain': _days(9, [0, 13, 13, 13]),
    }, tier: 1);
    expect(found.map((i) => i.kind),
        [InsightKind.restingHrUp, InsightKind.strainUp]);
    expect(found.map((i) => i.advice), [InsightAdvice.easyToday, null]);
  });

  test('no walk is asked for on a rest day or in the evening', () {
    final s = {'steps': _days(9000, [0, 4000, 4000, 4000], wobble: 500)};
    expect(_find(s).single.advice, InsightAdvice.walk);
    expect(_find(s, evening: true), isEmpty);
    expect(_find(s, tier: 0), isEmpty);
  });

  test('good news needs five nights and nothing else to say', () {
    expect(_find({'rhr': _days(52, [47, 47, 47, 47])}), isEmpty);
    final good = {'rhr': _days(52, [47, 47, 47, 47, 47])};
    expect(_find(good).single.kind, InsightKind.restingHrDown);
    final both = _find({
      ...good,
      'tst_min': _days(430, [350, 350, 350], wobble: 5),
    });
    expect(both.single.kind, InsightKind.sleepShort);
  });

  test('a quiet kind gives way to the next', () {
    expect(
        _find({
          'rhr': _days(52, [60, 60, 60]),
          'rmssd': _days(60, [50, 50, 50]),
        }, quiet: {
          InsightKind.restingHrUp
        }).single.kind,
        InsightKind.hrvDown);
  });
}
