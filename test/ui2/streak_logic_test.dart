// The workout awards: every finished workout counts, and nothing goes back.
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/streak/award_tier.dart';
import 'package:openstrap_edge/ui2/streak/streak_loader.dart';
import 'package:openstrap_edge/ui2/streak/streak_logic.dart';
import 'package:openstrap_edge/ui2/streak/streak_unlock_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _Start = ({int startTs, int? minutes});

// A Tuesday.
final _now = DateTime(2026, 12, 22, 20);

_Start _at(int daysBack, {int hour = 7, int minute = 0, int? minutes = 30}) => (
      startTs: DateTime(2026, 12, 22 - daysBack, hour, minute)
              .millisecondsSinceEpoch ~/
          1000,
      minutes: minutes,
    );

StreakData _of(List<_Start> starts, {int earned = -1}) =>
    streakFromStarts(starts, now: _now, earned: earned);

void main() {
  group('the count', () {
    test('rest days cost nothing', () {
      // One workout every tenth day: as a streak this never got past 1.
      final d = _of([for (var i = 0; i < 30; i++) _at(i * 10)]);
      expect((d.total, d.tier), (30, 1));
    });

    test('two workouts on one day are two', () {
      final d = _of([_at(0), _at(0, hour: 18)]);
      expect((d.total, d.thisWeek, d.activeDays), (2, 2, 1));
    });

    test('the week starts on Monday', () {
      final d = _of([_at(0), _at(1), _at(2)]); // Tuesday, Monday, Sunday
      expect((d.total, d.thisWeek), (3, 2));
    });

    test('one workout recorded by the band and by a watch counts once', () {
      final d = _of([
        _at(0, minutes: 60),
        _at(0, minute: 3, minutes: 55), // the watch, started a little later
        _at(0, hour: 8, minutes: 10), // right after it: another one
      ]);
      expect(d.total, 2);
    });

    test('a workout with no duration still counts', () {
      final d = _of([_at(0, minutes: null)]);
      expect((d.total, d.minutes['2026-12-22']), (1, 1));
    });

    test('a workout in the future does not', () => expect(_of([_at(-3)]).total, 0));

    test('older workouts count, but stay off the 26-week map', () {
      final d = _of([_at(0), _at(400)]);
      expect((d.total, d.workouts, d.minutes.length), (2, 1, 1));
    });
  });

  test('lock warmth matches the design table', () {
    double w(int d, int n) =>
        double.parse(lockWarmth(d, n).toStringAsFixed(2));
    expect(w(0, 7), 0);
    expect(w(5, 7), 0.46);
    expect(w(6, 7), 0.75);
    expect(w(11, 30), 0.07);
    expect(w(22, 30), 0.27);
    expect(w(28, 30), 0.64);
    expect(w(29, 30), 0.85);
    expect(w(59, 60), 0.85);
    expect(w(100, 180), 0.15);
    expect(w(300, 365), 0.34);
  });

  test('reduce-motion warmth steps', () {
    expect(lockWarmthStep(0), 0);
    expect(lockWarmthStep(0.07), 0.08);
    expect(lockWarmthStep(0.27), 0.2);
    expect(lockWarmthStep(0.31), 0.38);
    expect(lockWarmthStep(0.57), 0.6);
    expect(lockWarmthStep(0.81), 0.82);
  });

  test('awards at 7, 30, 60, 180 and 365', () {
    expect([for (final n in [0, 6, 7, 29, 30, 60, 180, 364, 365, 900]) tierIndexOf(n)],
        [-1, -1, 0, 0, 1, 2, 3, 3, 4, 4]);
    final d = _of([for (var i = 0; i < 48; i++) _at(i)]);
    final n = d.next!;
    expect((n.tier, n.need, n.left, n.fraction), (2, 60, 12, 48 / 60));
    expect(_of([for (var i = 0; i < 365; i++) _at(i)]).next, isNull);
  });

  group('an award once earned', () {
    Future<void> stored(Map<String, Object> v) async {
      debugResetStreakGate();
      SharedPreferences.setMockInitialValues(v);
      await Prefs.ensureLoaded();
      await Prefs.reload();
    }

    test('stays when workouts are deleted', () async {
      await stored({'awards.shown': 1});
      final d = (await loadStreak(_Repo([for (var i = 0; i < 28; i++) _at(i)]),
          now: _now))!;
      expect((d.total, d.tier, d.next!.left), (28, 1, 32));
      expect(tierToCelebrate(d), isNull);
    });

    test('as a streak stays too, and is not celebrated again', () async {
      await stored({'streak.tier_shown': 2});
      final repo = _Repo([for (var i = 0; i < 40; i++) _at(i)]);
      expect((await loadStreak(repo, now: _now))!.tier, 2);
      expect(tierToCelebrate((await loadStreak(repo, now: _now))!), isNull);
      expect(Prefs.getInt('awards.shown', -2), 2);
    });

    test('old workouts are not celebrated on the first run', () async {
      // Never a long streak, but plenty of workouts.
      await stored({'streak.tier_shown': -1});
      final repo = _Repo([for (var i = 0; i < 70; i++) _at(i * 3)]);
      expect(tierToCelebrate((await loadStreak(repo, now: _now))!), isNull);
      expect(Prefs.getInt('awards.shown', -2), 2);
      // The next one is.
      repo.rows.addAll([for (var i = 0; i < 110; i++) _at(i, hour: 18)]);
      repo.rows.removeWhere((w) => w.startTs < _at(120).startTs);
      final d = (await loadStreak(repo, now: _now))!;
      expect((d.total, d.fresh), (151, false));
      repo.rows.addAll([for (var i = 0; i < 29; i++) _at(i % 5, hour: 9 + i ~/ 5 * 2)]);
      expect(tierToCelebrate((await loadStreak(repo, now: _now))!),
          AwardTier.comet);
    });

    test('workouts imported later are not celebrated either', () async {
      await stored({'awards.shown': -1});
      final d = (await loadStreak(
          _Repo([for (var i = 0; i < 131; i++) _at(i)]), now: _now))!;
      expect(d.tier, 2);
      expect(tierToCelebrate(d), isNull);
      // Noted, so the page has the award and the next one is still celebrated.
      expect(Prefs.getInt('awards.shown', -2), 2);
    });

    test('an award counts as new for seven days', () {
      bool fresh(int lastDay) =>
          _of([for (var i = 0; i < 7; i++) _at(lastDay + i)]).fresh;
      expect([fresh(0), fresh(6), fresh(7)], [true, true, false]);
      // The day the 7th was done counts, not the workouts since.
      expect(_of([for (var i = 0; i < 20; i++) _at(i)]).fresh, isFalse);
    });
  });

  test('a jump over several awards shows the highest only', () {
    final d = _of([for (var i = 0; i < 62; i++) _at(i)]);
    expect(tierToCelebrate(d, shown: -1), AwardTier.thunder);
    expect(tierToCelebrate(d, shown: 2), isNull);
  });

  test('no repository, or one that throws, leaves the line out', () async {
    expect(await loadStreak(null), isNull);
    expect(await loadStreak(_ThrowingRepo()), isNull);
  });

  test('heat levels', () {
    expect([for (final m in [0, 1, 19, 20, 39, 40, 59, 60]) heatLevelOf(m)],
        [0, 1, 1, 2, 2, 3, 3, 4]);
  });
}

class _Repo extends LocalRepository {
  final List<_Start> rows;
  _Repo(this.rows);
  @override
  Future<List<_Start>> workoutStartsForStreak() async => rows;
}

class _ThrowingRepo extends LocalRepository {}
