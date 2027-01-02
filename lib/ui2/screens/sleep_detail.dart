import 'package:flutter/foundation.dart' show DiagnosticPropertiesBuilder, DoubleProperty;
import '../skeleton/load_memory.dart';
import 'sleep_load.dart';
import '../skeleton/async_section.dart';
import '../skeleton/reading_actions.dart';
import '../../l10n/display_text.dart';
// SLEEP — one question, answered in three seconds, then revealed by scrolling.
//
// "How did my night go?" → what happened → how it compares to YOUR nights →
// what stood out → the signals underneath → the one thing to do tonight. Same
// screen, layered by scroll depth; there is no advanced mode to switch into.
//
// There is no sleep score. No composite exists in the pipeline, and inventing
// one here would mean choosing weights in a UI file. What replaces it is the
// comparison every "86" is a lossy summary of: last night against the middle
// half of the user's OWN recent nights, per measure, with the night count
// attached. A quartile band needs no thresholds, no population norms and no
// constants — it is the user's own distribution, so it cannot be wrong about
// somebody it was never fitted to.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:openstrap_analytics/onehz.dart' as ana;
import 'package:provider/provider.dart';

import '../../compute/vendor_sleep.dart' show vendorStagesReported;
import '../../data/day_label.dart';
import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../../state/app_state.dart';
import '../../state/locale_controller.dart';
import '../../state/prefs.dart';
import '../../state/vitals_only.dart';
import '../../models/activity_suggestion.dart' show ActivityKind;
import '../../models/metric.dart';
import '../profile/alarm.dart' show alarmDoor;
import '../profile/devices.dart' show DeviceFilter;
import '../ui2.dart';
import 'coach.dart' show AskCoachRow;
import 'detected_activities.dart' show PendingReview, reviewText;
import 'home_screen.dart';
import 'investigate.dart';
import 'metric_detail.dart';
import 'naps.dart';
import 'rough_night.dart';

/// Nights of history before a personal normal is claimed at all. Below this the
/// quartiles of three or four nights are noise wearing a band's clothing.
const _minNights = 7;

/// How far back the comparison window reaches. Long enough to be stable, short
/// enough to still be "you lately" rather than "you last season".
const _window = 28;

/// Other sleep shorter than this is not worth a line under the total (the nap
/// detector's own floor is 15 min).
const _kOtherSleepMinMin = 15;

/// Minutes asleep in the day's periods that are not the main sleep. A period
/// with no known duration adds nothing (the stored total is absent then, and
/// the caller shows no line without it).
int _otherSleepMin(Object? periods) {
  if (periods is! List) return 0;
  var sum = 0;
  for (final p in periods.whereType<Map>()) {
    if (p['is_main'] == true) continue;
    sum += (p['duration_min'] as num?)?.round() ?? 0;
  }
  return sum;
}

/// The window a "Change the times" correction means. Each picked clock time
/// lands on whichever calendar day puts it nearest the time it corrects, so a
/// bedtime moved across midnight (23:50 → 00:20, or 00:30 → 23:40) stays on
/// the same night instead of jumping a whole day. A wake still at or before
/// the onset becomes the first `up` after it. `day + k` rather than adding a Duration:
/// calendar arithmetic across a possible DST boundary, not elapsed time.
/// A picker left on the measured clock time keeps the measured instant:
/// rebuilding it drops the seconds, and in a DST fall-back hour the local
/// wall time names two instants.
(DateTime, DateTime) correctedSleepWindow(
    DateTime onset, DateTime wake, TimeOfDay bed, TimeOfDay up,
) {
  DateTime nearest(DateTime ref, TimeOfDay t) {
    if (ref.hour == t.hour && ref.minute == t.minute) return ref;
    DateTime? best;
    for (var k = -1; k <= 1; k++) {
      final c = DateTime(ref.year, ref.month, ref.day + k, t.hour, t.minute);
      if (best == null ||
          c.difference(ref).abs() < best.difference(ref).abs()) {
        best = c;
      }
    }
    return best!;
  }

  final newOnset = nearest(onset, bed);
  // The picked wake is the first occurrence of `up` after the onset (the
  // measured instant when the clock is untouched and still follows it), never
  // the occurrence nearest the old wake: on an overlong window that put
  // the wake a day late and stored a 32 h window.
  var newWake = wake;
  if (!(wake.hour == up.hour &&
      wake.minute == up.minute &&
      wake.isAfter(newOnset))) {
    newWake = newOnset;
    for (var k = 0; !newWake.isAfter(newOnset); k++) {
      newWake = DateTime(newOnset.year, newOnset.month, newOnset.day + k,
          up.hour, up.minute,
      );
    }
  }
  return (newOnset, newWake);
}

/// The window two picked clock times mean for a night with nothing measured:
/// it ends on [day], and the bedtime is the last [bed] before that wake.
/// [correctedSleepWindow] can't answer this: with only a placeholder to be
/// near, it put an afternoon bedtime on the day before.
(DateTime, DateTime) windowEndingOn(DateTime day, TimeOfDay bed, TimeOfDay up) {
  final wake = DateTime(day.year, day.month, day.day, up.hour, up.minute);
  final onset = DateTime(day.year, day.month, day.day, bed.hour, bed.minute);
  return (
    onset.isBefore(wake)
        ? onset
        : DateTime(day.year, day.month, day.day - 1, bed.hour, bed.minute),
    wake,
  );
}

/// A per-second label from the segmenter, or NULL for a second nobody watched.
///
/// `unobserved` is not a stage. The catch-all used to be `SleepStage.light`, so
/// every second the band never recorded was drawn — and read — as light sleep:
/// a three-hour hole came out as three hours of sleep. Null draws as a gap, and
/// an unrecognised label from an older bundle now goes the same way, which is
/// the honest direction to fail in.
SleepStage? _stageOf(Object? raw) => switch (raw?.toString()) {
      'wake' || 'awake' => SleepStage.awake,
      'rem' => SleepStage.rem,
      'deep' => SleepStage.deep,
      'light' || 'nrem' => SleepStage.light,
      _ => null,
    };

/// 15-minute bands. The stager sees a wrist, so "you fell asleep in 7 minutes"
/// is a precision nobody measured.
String _solBand(BuildContext c, double m) {
  final l = AppLocalizations.of(c);
  if (m < 15) return l?.sleepDetailSolUnder15 ?? 'under 15 minutes';
  if (m >= 60) return l?.sleepDetailSolOverHour ?? 'over an hour';
  final lo = (m ~/ 15) * 15;
  return l?.sleepDetailSolRange(lo, lo + 15) ?? '$lo–${lo + 15} minutes';
}

/// Two call sites drew this byte-identical card; one function so they cannot
/// drift apart.
Widget _noOvernightLines(BuildContext c) {
  final l = AppLocalizations.of(c);
  return StatusCard(
    l?.sleepDetailNoNightDataTitle ?? 'No overnight data',
    l?.sleepDetailNoNightDataBody ?? 'Not enough heart rate or breathing was recorded overnight to draw.',
    icon: LucideIcons.activity,
  );
}

/// Local noon of a 'YYYY-MM-DD' day, in epoch seconds — the stamp `getChart`
/// puts on that day's stored scalar. Used to cut the history at last night, so
/// a night is never compared against a window that contains itself.
int? _noonOf(String? day) => day == null
    ? null
    : (DateTime.tryParse('$day 12:00:00')?.millisecondsSinceEpoch ?? 0) ~/ 1000;

/// The middle half of the user's own nights, plus its median and its count.
///
/// Nearest-rank quartiles, no interpolation: with 20-odd samples the difference
/// is smaller than a minute and interpolation invents a value nobody slept.
/// Null below [_minNights] — the screen says so rather than drawing a band.
({double lo, double mid, double hi, int n})? _band(List<double> xs) {
  if (xs.length < _minNights) return null;
  final s = [...xs]..sort();
  double q(double f) => s[((s.length - 1) * f).round()];
  return (lo: q(.25), mid: q(.5), hi: q(.75), n: s.length);
}

String _pct(double v) => '${v.round()}%';

/// A reading with its unit, in the display locale: metric detail prints the
/// same number through [displayFixed] and a translated unit, so a raw
/// "14.2 br/min" here showed a Russian user two different spellings of one
/// night.
@visibleForTesting
String sleepReadingText(AppLocalizations? l, num value, int places,
        String unit,
) =>
    '${displayFixed(value, places)} ${localizedText(l, unit)}';

/// SLP-13 — the three staged figures of a night, as the intervals they are.
///
/// Null when the night published no stage split. A night with no REM figure
/// (a band that folds REM into light) still has its light/deep split; its REM
/// interval is then not a measurement and is not shown. The half-widths come from
/// `stageIntervals`, which scales them by THIS night's own segmentation
/// confidence — a well-covered night gets a narrow range and one scraping the
/// observed floor gets a wide one. A missing confidence is the widest case, not
/// the narrowest: we do not know how well we saw the night, so we say the least.
({ana.StageInterval light, ana.StageInterval deep, ana.StageInterval rem})?
    _ranges(Map<String, dynamic> n) {
  final l = (n['light_min'] as num?)?.round();
  final d = (n['deep_min'] as num?)?.round();
  final r = (n['rem_min'] as num?)?.round();
  final t = (n['duration_min'] as num?)?.round();
  if (l == null || d == null || t == null) return null;
  return ana.stageIntervals(
    lightSec: l * 60,
    deepSec: d * 60,
    remSec: (r ?? 0) * 60,
    tstSec: t * 60,
    confidence: (n['stages_confidence'] as num?)?.toDouble() ?? 0.0,
  );
}

/// A stage interval as one label. Seconds in, because that is what the analytics
/// interval carries; `hm` wants minutes.
String _rangeText(ana.StageInterval i) =>
    '${nbsp(hm(i.loSec / 60))}–${nbsp(hm(i.hiSec / 60))}';

String _capitalise(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

class SleepData {
  final String? day;

  /// The night this screen opens on when nobody asked for one: the night
  /// `getToday` served (a held-over night before the first sync of the day
  /// or across a gap), else today. Tonight's plan belongs under this night
  /// and anything newer, and under nothing older. Comparing [day] against
  /// the wall-clock date instead hid the plan on the landing view every
  /// morning a night was held over.
  final String? latestDay;

  /// Every day this install has derived, newest first — what [DayNav] steers
  /// over. Empty in a fixture, which is why a golden shows no stepper.
  final List<String> days;

  final Map<String, dynamic> night;
  final Map<String, dynamic> timeline;
  final Metric need, debt, bedtime;

  /// The user's own recent nights, LAST NIGHT EXCLUDED, oldest→newest. Minutes
  /// for duration and deep, whole percent for efficiency, epoch seconds for
  /// onset. Empty until enough nights exist, which the screen renders as a
  /// [StatusCard] rather than as a comparison against nothing.
  final List<double> tstHistory, deepHistory, remHistory, effHistory;
  final List<int> onsetHistory;

  /// The shape of last night, as the pipeline published it to `metric_series`.
  /// Not recomputed here: `_sleepRuns` in `onehz_pipeline.dart` owns where a run
  /// ends, and a second definition on this screen is how the hypnogram and the
  /// sentence under it start disagreeing.
  ///
  ///   * [unobservedMin] — minutes of the in-bed window nobody watched.
  ///   * [awakenings] — sustained wake runs, a FLOOR, never a total.
  ///   * [longestSleepMin] — the longest unbroken stretch; never bridges a hole.
  ///   * [solMin] — sleep-onset latency, and ONLY on a user-set window.
  final double? unobservedMin, awakenings, longestSleepMin, solMin;

  const SleepData({
    this.day,
    this.latestDay,
    this.days = const [],
    this.night = const {},
    this.timeline = const {},
    this.need = Metric.empty,
    this.debt = Metric.empty,
    this.bedtime = Metric.empty,
    this.tstHistory = const [],
    this.deepHistory = const [],
    this.remHistory = const [],
    this.effHistory = const [],
    this.onsetHistory = const [],
    this.unobservedMin,
    this.awakenings,
    this.longestSleepMin,
    this.solMin,
    this.deviceNights = const [],
  });

  bool get hasNight => night['duration_min'] is num;

  /// Whether tonight's need, debt and bedtime belong under this night. They
  /// come from today's cross-day rollup whichever night is selected, so on
  /// an older night they are not that night's numbers. Without [latestDay]
  /// (a fixture) the calendar decides.
  bool get isLatestNight {
    final d = day;
    if (d == null) return true;
    final top = latestDay;
    if (top != null) return d.compareTo(top) >= 0;
    return (daysBehind(_noonOf(d)) ?? 0) <= 0;
  }

  /// Stage samples for the painter — the segment list resampled onto a fixed
  /// number of columns so a four-hour segment and a four-minute one stay in
  /// proportion.
  List<SleepStage?> get stages => stagesOf(night);

  /// Each paired device's own staging of this night (`getDeviceNights`).
  final List<Map<String, Object?>> deviceNights;

  static List<SleepStage?> stagesOf(Map<String, Object?> night) {
    final pts = night['hypnogram'];
    if (pts is! List || pts.length < 2) return const [];
    final ts = <int>[], st = <SleepStage?>[];
    for (final e in pts) {
      if (e is Map && e['t'] is num) {
        ts.add((e['t'] as num).round());
        st.add(_stageOf(e['stage']));
      }
    }
    if (ts.length < 2) return const [];
    final t0 = ts.first, t1 = ts.last;
    if (t1 <= t0) return const [];
    const cols = 240;
    return [
      for (var i = 0; i < cols; i++)
        st[_indexAt(ts, t0 + ((t1 - t0) * i / cols).round())],
    ];
  }

  /// The stage at second [t], read from the night's own timestamped
  /// boundaries rather than from the 240-column resample [stagesOf] draws, so a
  /// one-second step across a boundary changes the stage. `known` is false when
  /// the night carries no staging at all; a stretch the band did not observe is
  /// known, with a null stage.
  static (bool, SleepStage?) stageAt(Map<String, Object?> night, int t) {
    final pts = night['hypnogram'];
    if (pts is! List) return (false, null);
    final ts = <int>[], st = <SleepStage?>[];
    for (final e in pts) {
      if (e is Map && e['t'] is num) {
        ts.add((e['t'] as num).round());
        st.add(_stageOf(e['stage']));
      }
    }
    if (ts.length < 2) return (false, null);
    return (true, st[_indexAt(ts, t)]);
  }

  static int _indexAt(List<int> ts, int t) {
    var lo = 0;
    for (var i = 0; i < ts.length; i++) {
      if (ts[i] <= t) lo = i;
    }
    return lo;
  }

  /// The trailing [_window] values of a stored scalar series, with any point
  /// dated on or after [cut] dropped.
  static List<double> _trailing(Object? chart, int? cut, {double scale = 1}) {
    final pts = [
      for (final p in pointsOf(chart))
        if (cut == null || p.t < cut) p.v * scale,
    ];
    return pts.length <= _window ? pts : pts.sublist(pts.length - _window);
  }

  /// One stored scalar for ONE day. `metric_series` stamps a day at local noon,
  /// which is exactly what [_noonOf] builds, so this is an equality match rather
  /// than a nearest-point search.
  static double? _on(Object? chart, int? noon) {
    if (noon == null) return null;
    for (final p in pointsOf(chart)) {
      if (p.t == noon) return p.v;
    }
    return null;
  }

  static Future<SleepData> load(LocalRepository repo, {String? want,
    void Function(SleepSection, SleepData)? onSection,
    void Function(SleepSection)? onSectionFailed,
  }) async {
    final today = await repo.getToday();
    // THE NIGHT `getToday` ACTUALLY SERVED. Home's Sleep card is that night, so
    // tapping it has to open that night. Resolving on `today_day` alone opened
    // a day that has a day_result but no night — wear the band all day with it
    // off overnight and the card said "7h 04m" while this screen answered "No
    // night to show" about the same tap.
    final days = await repo.availableDays();
    // #638 adds a SECOND night to the payload: while today's drain is still
    // arriving, `sleep_provisional` is today's own night and `showing_prior_
    // overnight` still holds the last scored one. Home draws its ring from
    // the provisional night, so the tap has to open TODAY; the held-over night
    // is not the night the user just looked at.
    final todayDay = (today['status'] as Map?)?['today_day']?.toString();
    final prefer = provisionalSleepOf(today).value != null
        ? todayDay
        : heldOverNightOf(today) ?? todayDay;
    final latest = pickDay(days, null, prefer);
    final day = pickDay(days, want, prefer);
    if (day == null) return SleepData(days: days, latestDay: latest);

    onSection?.call(SleepSection.dates,
        SleepData(day: day, latestDay: latest, days: days));
    final night = await repo.getDaySleepV2(day);
    onSection?.call(SleepSection.night,
        SleepData(day: day, latestDay: latest, days: days, night: night));
    var deviceNights = const <Map<String, Object?>>[];
    var timeline = const <String, dynamic>{};
    var signalsFailed = false;
    try {
      try {
        deviceNights = await repo.getDeviceNights(day);
      } on UnimplementedError {
        // A repository without per-device nights: ours only.
      }
      timeline = await repo.getDayTimeline(day);
    } catch (_) {
      if (onSectionFailed == null) rethrow;
      signalsFailed = true;
      onSectionFailed(SleepSection.signals);
    }
    if (!signalsFailed) {
      onSection?.call(SleepSection.signals, SleepData(
        day: day, latestDay: latest, days: days, night: night,
        timeline: timeline, deviceNights: deviceNights,
      ));
    }

    var need = Metric.empty;
    var debt = Metric.empty;
    var bedtime = Metric.empty;
    var tst = const <double>[];
    var deep = const <double>[];
    var rem = const <double>[];
    var eff = const <double>[];
    var onsets = const <int>[];
    double? unobserved, wakeups, longest, sol;
    try {
      final cd = await repo.getInsights();
      final coach = cd['sleep_coach'];
      final needEnv = coach is Map ? coach['need'] : null;
      final needSec = envValue(needEnv)?['need_sec'] as num?;
      final debtEnv = cd['sleep_debt'];
      final debtH = envValue(debtEnv)?['debt_hours'] as num?;
      final bedEnv = coach is Map ? coach['bedtime'] : null;
      need = envMetric(needEnv, needSec == null ? null : needSec / 60, unit: 'min');
      debt = envMetric(debtEnv, debtH == null ? null : debtH * 60, unit: 'min');
      bedtime = envMetric(bedEnv, envValue(bedEnv)?['bedtime_min_of_day'] as num?);

      // Personal history for the comparisons. These are `metric_series` reads —
      // one small row per day per key — not day bundles, so the whole comparison
      // costs three scalar queries and one window query rather than 28 payload
      // decodes.
      final cut = _noonOf(day);
      tst = _trailing(await repo.getChart('sleep'), cut);
      deep = _trailing(await repo.getChart('deep'), cut);
      rem = _trailing(await repo.getChart('rem'), cut);
      // Stored as whole percent; the night's own `efficiency` is 0…1.
      eff = _trailing(await repo.getChart('efficiency'), cut);
      // The shape of THIS night. Four scalar series, read for one day each — the
      // day bundle's `accounting` carries the same figures but `_daySleep` does
      // not re-export them, and metric_series is one row per day per key.
      unobserved = _on(await repo.getChart('unobserved_min'), cut);
      wakeups = _on(await repo.getChart('awakenings'), cut);
      longest = _on(await repo.getChart('longest_sleep_min'), cut);
      sol = _on(await repo.getChart('sol_min'), cut);
      // The nights BEFORE this one, like the series above. The newest nights
      // overall would compare a past night against nights that came after it.
      final wins = await repo.sleepWindows(days: _window, before: day);
      onsets = <int>[
        for (final w in wins.reversed)
          if (w['onset_ts'] is num) (w['onset_ts'] as num).round(),
      ];
    } catch (_) {
      if (onSectionFailed == null) rethrow;
      onSectionFailed(SleepSection.history);
    }

    return SleepData(
      day: day,
      latestDay: latest,
      days: days,
      night: night,
      timeline: timeline,
      need: need,
      debt: debt,
      bedtime: bedtime,
      tstHistory: tst,
      deepHistory: deep,
      remHistory: rem,
      effHistory: eff,
      onsetHistory: onsets,
      unobservedMin: unobserved,
      awakenings: wakeups,
      longestSleepMin: longest,
      solMin: sol,
      deviceNights: deviceNights,
    );
  }
}

/// What the Sleep stepper stores for [day]: null when it is the newest night
/// on offer, so the screen keeps following the newest night. The tab lives in
/// the shell's IndexedStack and is never disposed — stepping back a night and
/// forward again stored that night's literal date, and the next morning's
/// sync reloaded onto it, so the tab sat on yesterday's night until the
/// arrows were touched again.
String? sleepStepperDay(String day, String? latestDay) =>
    day == latestDay ? null : day;

/// What the Sleep screen stores for its night once a correction to [edited]
/// has re-derived. The edit pins [edited] so the reload can't wander to
/// another night, but on the tab that pin is never cleared by anything else:
/// once a newer night arrived the tab stayed on the corrected one and lost
/// the sleep plan, until the arrows were touched. So the pin is released when
/// the edited night is still the newest one. A night the user stepped to
/// meanwhile ([current] != [edited]) is left alone.
String? sleepDayAfterOverride(
        String? current, String edited, String? latestDay,
) =>
    current == edited ? sleepStepperDay(edited, latestDay) : current;

class SleepDetail extends StatefulWidget {
  final SleepData? data;

  /// The night to open. Null means last night — which is what every caller
  /// passed before this existed and what the stepper starts from.
  final String? day;

  /// Under the night, whichever night it is.
  final List<Widget> footer;

  /// Doors that join this screen's own (Nerd stats) in one group.
  final List<Widget> links;

  /// Rendered above [footer], and only while the night on screen is the
  /// latest one. The sleep plan is advice for tonight; under a night stepped
  /// back to two weeks ago it read as that night's advice.
  final List<Widget> todayFooter;

  const SleepDetail(
      {super.key,
      this.data,
      this.day,
      this.footer = const [],
      this.links = const [],
      this.todayFooter = const [],
  });

  @override
  State<SleepDetail> createState() => _SleepDetailState();
}

class _SleepDetailState extends State<SleepDetail> with RevisionReload {
  /// The morning sync often lands while this screen is open, so it re-reads
  /// when a sync or a derive does.
  @override
  bool get revisionReloads => widget.data == null;

  @override
  void reload() => _model.refresh(LoadCause.background);

  late final _model = SleepLoad(
    repo: () => repoOf(context),
    app: () => context.read<AppState?>(),
    settings: () => [
      VitalsOnlyMode.instance.on,
      Localizations.maybeLocaleOf(context)?.toLanguageTag() ?? '',
    ],
    observation: (repo, day) async =>
        Prefs.getString(kRoughNightDismissed, '') == day
            ? null
            : loadRoughNight(repo, day, c: context),
    day: widget.day,
    handed: widget.data,
  )..addListener(_nightChanged);

  String? _shownDay;
  void _nightChanged() {
    final day = _model.dates.day;
    if (_shownDay != day) {
      _shownDay = day;
      _scrubT.value = null;
      _staging = null;
    }
    if (_overrideWaiting &&
        !_model.loading &&
        !_model.failed &&
        _model.night?.day == _overrideWaitingDay &&
        _model.night?.night['has_sleep'] == true) {
      _overrideWaiting = false;
      _overrideFailed = null;
    }
  }

  String? get _day => _model.day;
  bool get _failed => _model.failed;
  SleepData? get _d => _model.night;

  /// The screen around the night: its name, the day, and what goes under it.
  Widget _frame(BuildContext c, String title, List<Widget> body,
      {String sub = '', bool linked = false,
  }) {
    final nav = _model.dates;
    final day = _day ?? nav.latestDay ?? nav.day;
    final content = <Widget>[
      // Null until the days are read: the row then stands where it will be.
      ...dayNavRow(day ?? todayLabel(), _model.loading && nav.days.isEmpty ? null : nav.days, _goDay),
      ReadingActions(
        failed: _failed ||
            _model.section(SleepSection.observation) is SectionFailed,
        // The day bar above carries the way back.
        showBack: false,
        accent: C.domSleep,
        backLabel: AppLocalizations.of(c)?.homeBackToToday ?? 'Back to today',
        onBack: () {},
        onRetry: () => _model.refresh(LoadCause.retry),
      ),
      ...body,
      if (!linked && widget.links.isNotEmpty) ...[
        const SizedBox(height: S.x5),
        RowGroup(widget.links),
      ],
    ];
    Widget status(Widget child) => LoadingStatus(pending: _model.loading, failed: _failed,
      query: _model.request, userInitiated: _model.cause.requested, label: title, child: child,
    );
    return status(detailScaffold(c, title, [
      ...content,
      if (!_failed && (Shown.data<SleepData>(c, SleepSection.night)?.isLatestNight ?? _day == null))
        Slow(section: SleepSection.night, child: Fast(child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: widget.todayFooter,
        ))),
      for (final item in widget.footer) Fast(child: item),
    ], sub: sub, onRefresh: () => _model.refresh(LoadCause.pullToRefresh)));
  }

  Widget _values(Widget child) => Slow(section: SleepSection.night, child: child);

  bool _saving = false; // an override write + its forced re-derive is in flight
  /// The instant both night charts have selected, in epoch seconds. One value
  /// for both: a device's night and ours can have different bounds, so a
  /// fraction of one is a different time on the other. A chart whose night does
  /// not contain the instant shows no cursor.
  ///
  /// A notifier, so a scrub rebuilds only the two charts and their panels.
  final _scrubT = ValueNotifier<int?>(null);

  /// Whose staging the hypnogram shows: null for ours, else a device id from
  /// [SleepData.deviceNights].
  String? _staging;

  /// Why the last correction did not take. Null when it did.
  String? _overrideFailed;

  /// The night [_overrideFailed] is about. The tab can move to a newer night
  /// without a tap once the edit's pin is released, and the notice must not
  /// follow it there.
  String? _overrideFailedDay;

  /// The night a correction notice on screen belongs to: the shown night, else
  /// the selected one, else today, which is where a window typed on a day with
  /// no row is stored.
  String _noticeNight(SleepData d) => d.day ?? _model.day ?? todayLabel();

  /// [_overrideFailed], when it is about the night [d] shows.
  String? _noticeFor(SleepData d) =>
      _overrideFailedDay == _noticeNight(d) ? _overrideFailed : null;

  /// [_overrideFailed] holds "saved, waiting for the band", not a failure.
  bool _overrideWaiting = false;
  String? _overrideWaitingDay;

  @override
  void initState() {
    super.initState();
    VitalsOnlyMode.instance.addListener(_onNoScores);
    if (widget.data == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _model.refresh(LoadCause.initial);
      });
    }
  }

  void _onNoScores() {
    if (widget.data == null) reload();
    setState(() {});
  }

  @override
  void dispose() {
    VitalsOnlyMode.instance.removeListener(_onNoScores);
    _model.dispose();
    _scrubT.dispose();
    super.dispose();
  }

  // `_rough` bakes `AppLocalizations` strings into `knows`/`moved` at load
  // time (see `loadRoughNight`), so a language switch while this screen is
  // alive would otherwise leave the rough-night card showing the old locale
  // until the user steps to another day. Sentinel so the system-default
  // locale (`code == null`) is not mistaken for "never seen yet" on the first
  // pass — same fix as `RevisionReload`/`DayTimelineScreen`.
  static const Object _localeUnset = Object();
  Object? _seenLocale = _localeUnset;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (revisionReloads) return;
    final Object localeKey;
    try {
      final code = context.watch<LocaleController>().code;
      localeKey = code ?? Localizations.localeOf(context);
    } catch (_) {
      return;
    }
    if (identical(_seenLocale, _localeUnset)) {
      _seenLocale = localeKey;
    } else if (_seenLocale != localeKey && widget.data == null) {
      _seenLocale = localeKey;
      _model.refresh(LoadCause.dependencies);
    }
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(DoubleProperty('estimatedReadMs', LoadMemory.local.estimate('sleep:duration'),
      ),
    );
  }

  void _goDay(String day) {
    _overrideFailed = null;
    _overrideWaiting = false;
    _model.showDay(day);
  }

  @override
  Widget build(BuildContext c) =>
      QuietOpening(child: ShownScope(source: _model, builder: _build));

  Widget _build(BuildContext c) {
    final d = Shown.data<SleepData>(c, SleepSection.night) ?? const SleepData();
    final signals = Shown.data<SleepData>(c, SleepSection.signals);
    final history = Shown.data<SleepData>(c, SleepSection.history);
    final signalsReady = _model.section(SleepSection.signals) is SectionValue;
    final l = AppLocalizations.of(c);
    final p = P.of(c);
    final title = l?.sleepDetailNavTitle ?? 'Sleep';
    if (Shown.waiting(c, SleepSection.night) && !Shown.has(c, SleepSection.night)) {
      final sub = !_model.loading && _model.dates.days.length < 2
          ? dayNavLabel(_day ?? _model.dates.day, l)
          : '';
      return _frame(c, title, sub: sub, [
        ..._nightCard(c, p, const SleepData(), const {},
            _night(c, p, const SleepData(), const {})),
        if (_napsLink(c, l, _day ?? _model.dates.day) case final naps?) ...[
          const SizedBox(height: S.x2),
          GuideBox(child: naps),
        ],
      ]);
    }

    if (_failed && !Shown.has(c, SleepSection.night)) {
      return _frame(c, title, [
        Text(l?.wellnessLoadFailedTitle ?? 'This could not be read',
            style: F.body.copyWith(color: p.ink2)),
        const SizedBox(height: S.x2),
        Surface(child: _answer(c, p, const SleepData(), const {})),
      ]);
    }


    if (!d.hasNight) {
      // "No night" also covers a night the user REJECTED outright (edge#248):
      // staging was skipped on purpose, so this day has no window at all — but
      // that must stay reversible the same way any other override is.
      final rejectedDay = d.day;
      // A day with no row at all (nothing synced yet) still takes a typed
      // window; the row waits for the band.
      final doorDay = d.day ?? todayLabel();
      final rejected =
          (d.night['sleep_source'] as String?) == 'rejected' && rejectedDay != null;
      return _frame(c, title, [
        // A day CAN be in `availableDays` and still hold no night — the band
        // was worn through the day and off overnight. Stepping onto one of
        // those says so and leaves the stepper above it, so it is a day you
        // walk off rather than a dead end.
        StatusCard(
          rejected
              ? (l?.sleepDetailRejectedTitle ?? 'Marked as not sleep')
              : (l?.sleepDetailNoNightTitle ?? 'No night to show'),
          rejected
              ? (l?.sleepDetailRejectedBody ??
                  'You told us this stretch was not sleep, so nothing is '
                      'scored for it.')
              : (_userWindowEmpty(d.night, l) ??
                  _autoNightUnrecorded(d.night, l) ??
                  l?.sleepDetailNoNightBody ??
                  'No stretch of band recordings long enough to score.'),
          fix: rejected ? '' : (l?.sleepDetailNoNightFix ??
              'Wear your device overnight and sync in the morning'),
          icon: rejected ? LucideIcons.undo2 : LucideIcons.moon,
        ),
        // Undo goes back to automatic, which needs the whole night window.
        // "I was asleep" does not: a bedtime after midnight still lands, and
        // the write is refused (and said so) when it doesn't.
        // Never recorded (not pruned) is not a dead end: the typed window
        // is stored and applied when the band syncs, so that falls through
        // to the button below.
        if (rejectedDay != null &&
            ((!_model.correctable && (rejected || _model.recordingsPruned)) ||
                (rejected && !_model.wholeNightKept))) ...[
          // Uncorrectable with nothing ever recorded (a fresh install, a
          // night without the band) offers no button and says nothing more:
          // the card above already says why there is no night. "No longer on
          // the phone" is only true once the prune has actually run past it;
          // a rejected night was recorded by definition.
          if (_model.correctable) ...[
            const SizedBox(height: S.x2),
            _eveningPrunedNote(c, l),
          ] else if (rejected || _model.recordingsPruned) ...[
            const SizedBox(height: S.x2),
            _uncorrectableNote(c, l),
          ],
        ] else if (rejected) ...[
          const SizedBox(height: S.x2),
          TextButton(
            onPressed: _saving ||
                    _model.loading ||
                    Shown.waiting(c, SleepSection.night) ||
                    !_model.correctable
                ? null
                : () => _clearWindow(rejectedDay),
            child: Text(
                l?.sleepDetailUndoRejection ?? 'Undo — go back to automatic',
            ),
          ),
          if (!_saving && _noticeFor(d) != null)
            StatusCard(
              l?.sleepDetailCorrectionFailedTitle ??
                  'That correction has not been applied',
              _noticeFor(d)!,
              icon: LucideIcons.triangleAlert,
            ),
        ] else ...[
          // A night the detector missed is the other half of "it got it
          // wrong": the same manual window a mis-staged night gets, stored as
          // an override so every later re-analysis stages from it.
          const SizedBox(height: S.x2),
          TextButton(
            // A new window can wait for a first sync. Pruned nights are
            // excluded above and the write checks the chosen times again.
            onPressed: _saving || _model.loading || _failed
                ? null
                : () => _addWindow(doorDay),
            child: Text(l?.sleepDetailIWasAsleep ?? 'I was asleep'),
          ),
          if (!_model.wholeNightKept && _model.correctable) _eveningPrunedNote(c, l),
          if (_saving)
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(l?.sleepDetailReanalysing ?? 'Re-analysing the night…',
                  style: F.cap.copyWith(color: P.of(c).ink3),
              ),
            ),
          if (!_saving && _noticeFor(d) != null)
            Semantics(
              container: true,
              liveRegion: true,
              child: StatusCard(
                _overrideWaiting
                    ? (l?.sleepDetailWindowWaitingTitle ?? 'Saved')
                    : l?.sleepDetailCorrectionFailedTitle ??
                        'That correction has not been applied',
                _noticeFor(d)!,
                icon: _overrideWaiting ? LucideIcons.clock : LucideIcons.triangleAlert,
              ),
            ),
        ],
        // A day with no main-sleep window can still have naps — worn all
        // day, off overnight, or a rejected night — so this door to the naps
        // screen does not live inside the window card.
        if (_napsLink(c, l, d.day) case final naps?) ...[
          const SizedBox(height: S.x2),
          GuideBox(child: naps),
        ],
        if (d.isLatestNight) _tonight(c, p, history),
      ]);
    }

    final n = d.night;
    final tonightFirst = d.isLatestNight && isEvening(DateTime.now());
    final unusual = _unusual(c, p, history ?? d, n);
    final usual = history == null ? null : _versusUsual(c, p, history, n);
    final naps = _napsLink(c, l, d.day);
    final window = _windowCard(c, p, d, n, naps);
    final night = _night(c, p, d, _deviceNight(d) ?? n, device: _deviceNight(d));

    // The stepper names the night, so the nav bar does not say it twice. With
    // one night on disk there is no stepper, and then the subtitle is the only
    // thing that dates the screen, so it names the day the way the stepper
    // would rather than printing the raw yyyy-MM-dd key.
    return _frame(c, title, linked: true,
        sub: d.days.length < 2 ? dayNavLabel(_day ?? d.day, l) : '', [
      // ── 1 · THE NIGHT ──
      // One card: how long, then the shape of it. Nothing sits above it.
      ..._nightCard(c, p, d, n, night),

      // In the evening, tonight comes before last night's detail.
      if (tonightFirst) _tonight(c, p, history),

      // ── 3 · AGAINST THE USER'S OWN NIGHTS ──
      if (history == null || usual != null)
        Section(l?.sleepDetailVersusUsualSection ?? 'Against your usual',
          Slow(section: SleepSection.history, memoryId: 'sleep-history',
            label: l?.sleepDetailVersusUsualSection ?? 'Against your usual',
            // Pending: the card's own shape (nothing read), masked by the Slow,
            // not a blank box. A failed read keeps its dash.
            child: usual ?? (Shown.failed(c, SleepSection.history)
                ? const Text('—')
                : (_versusUsual(c, p, const SleepData(), n) ??
                    const SizedBox(height: 96))),
          ),
        ),

      // ── TONIGHT ──
      // Tonight's need, debt and bedtime come from today's cross-day rollup
      // whichever night is selected, so on a past night they are not that
      // night's numbers.
      if (d.isLatestNight && !tonightFirst) _tonight(c, p, history),

      // ── WHOSE WINDOW IS THIS ──
      // Correcting the night comes after reading it.
      ...?(window?.map(_values)),
      if (window == null && naps != null) ...[
        const SizedBox(height: S.x2),
        GuideBox(child: Align(
            alignment: AlignmentDirectional.centerStart, child: naps)),
      ],

      // ── 4 · WHAT STOOD OUT ──
      // Named after the night the nav bar is already showing. "Unusual last
      // night — Nothing stood out." is a present-tense all-clear, and it was
      // printed over a night that could be days old.
      if (unusual != null)
        Section(
            (daysBehind(_noonOf(_day ?? d.latestDay ?? d.day)) ?? 0) <= 0
                ? (l?.sleepDetailUnusualLastNight ?? 'Unusual last night')
                : (l?.sleepDetailUnusualOnDay(prettyDay(_day ?? d.latestDay ?? d.day, l),
                      ) ??
                    'Unusual on ${prettyDay(_day ?? d.latestDay ?? d.day, l)}'),
            _values(unusual),
          ),

      // ── 5 · THE SIGNALS UNDERNEATH ──
        Section(l?.sleepDetailOvernightSection ?? 'Overnight signals',
          Slow(section: SleepSection.signals, memoryId: 'sleep-signals',
            label: l?.sleepDetailOvernightSection ?? 'Overnight signals',
            child: signals == null
                ? (Shown.failed(c, SleepSection.signals)
                    ? const Text('—')
                    : _overnight(c, p, const SleepData()))
                : ExcludeSemantics(
                    excluding: !signalsReady,
                    child: IgnorePointer(
                      ignoring: !signalsReady,
                      child: _overnight(c, p, signals),
                    ),
                  ),
          ),
        ),

      // A held-over night is the latest one, and still not last night.
      _values(AskCoachRow(d.day == null || d.day == todayLabel()
          ? (l?.askCoachSleep ?? 'How was last night against my usual?')
          : (l?.askCoachSleepDay(prettyDay(d.day, l)) ??
              'How was my sleep on ${prettyDay(d.day, l)} against my usual?'))),
      const SizedBox(height: S.x3),
      // The night this screen is steered to, not the newest one. Dropping it
      // meant stepping back to Tuesday and then tapping Nerd stats landed
      // on last night — the same numbers every time, whichever day you
      // came from.
      RowGroup([
        _values(nerdStatsRow(
            c, () => go(c, Investigate('sleep', day: _day ?? d.day)))),
        ...widget.links,
      ]),
    ],
    );
  }

  /// The answer and the chart in one card. A night with no chart keeps the
  /// answer's card and says why under it.
  List<Widget> _nightCard(BuildContext c, P p, SleepData d,
      Map<String, dynamic> n, ({Widget body, bool chart}) night) {
    // Ours, or any paired device's own staging of the same night, shown as
    // alternatives and never merged.
    final whose = d.deviceNights.isEmpty
        ? null
        : _values(DeviceFilter(
            allLabel: 'OpenStrap',
            showWithOne: true,
            options: [
              for (final dn in d.deviceNights)
                (
                  deviceId: dn['device_id'] as String,
                  label: (dn['label'] as String?) ?? 'Device',
                  selectable: true,
                  reason: null,
                ),
            ],
            selected: _staging,
            onSelect: (id) => setState(() {
              _staging = id;
              _scrubT.value = null;
            }),
          ));
    return [
      Surface(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _answer(c, p, d, n, chart: night.chart),
          if (night.chart) ...[
            const SizedBox(height: S.x5),
            if (whose != null) ...[whose, const SizedBox(height: S.x3)],
            night.body,
          ],
        ]),
      ),
      if (!night.chart) ...[
        const SizedBox(height: S.x3),
        if (whose != null) ...[whose, const SizedBox(height: S.x2)],
        night.body,
      ],
    ];
  }

  /// Total sleep, when it ran, and the two ratios that qualify it. Everything
  /// here is measured; nothing is a judgement.
  Widget _answer(BuildContext c, P p, SleepData d, Map<String, dynamic> n,
      {bool chart = false}) {
    final l = AppLocalizations.of(c);
    final tst = n['duration_min'] as num?;
    final eff = n['efficiency'] as num?;
    final inBed = n['in_bed_min'] as num?;
    // The need is worked out for now, so only the newest night is held to it.
    final need = d.isLatestNight && !VitalsOnlyMode.instance.on
        ? Shown.data<SleepData>(c, SleepSection.history)?.need.value
        : null;
    final share = tst == null || need == null || need <= 0
        ? null
        : (tst / need * 100).round();
    final allDay = n['total_asleep_min'] as num?;
    // Other sleep is read off the same bounded periods the total is summed from,
    // not `total - duration_min`: a main period clamped on read would otherwise
    // hide real naps.
    final other = _otherSleepMin(n['periods']);
    final from = clockOfTs(n['onset_ts'] as num?);
    final to = clockOfTs(n['wake_ts'] as num?);
    // Wall clock minus the minutes nobody watched. `efficiency_pct` has always
    // divided by this, so on a night with a hole the honest denominator just
    // read as a worse night unless the screen says which window it is.
    final unobserved = d.unobservedMin;
    final watched = (inBed == null || unobserved == null || unobserved <= 0)
        ? null
        : math.max(0, inBed - unobserved);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // One line at any text size: hours and minutes are one figure.
        _values(FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Figure(
            _failed && !Shown.has(c, SleepSection.night) ? '?' : hm(tst),
            style: F.n48.copyWith(color: p.ink),
          ),
        )),
        const SizedBox(height: S.x1),
        Text(
            share == null
                ? l?.sleepDetailTotalSleep ?? 'Total sleep'
                : l?.sleepDetailPctOfNeed(share, hm(need)) ??
                    '$share% of the ${hm(need)} you need',
            style: F.body.copyWith(color: p.ink2)),
        // A second sleep or naps the same day. Absent total stays absent: an
        // unjudged nap day publishes no total, so nothing is claimed here.
        if (allDay != null && other >= _kOtherSleepMinMin) ...[
          const SizedBox(height: S.x2),
          _values(Figure(
              l?.sleepDetailOtherSleep(hm(other), hm(allDay)) ??
                  'Plus ${hm(other)} of other sleep, ${hm(allDay)} in all',
              style: F.body.copyWith(color: p.ink2),
              ),
            ),
        ],
        // The chart's own axis carries the times.
        if (!chart && from.isNotEmpty && to.isNotEmpty) ...[
          const SizedBox(height: S.x3),
          _values(Figure(
              [
                '$from → $to',
                if (inBed != null && watched == null)
                  l?.sleepDetailTimeInBed(hm(inBed)) ?? '${hm(inBed)} in bed',
              ].join(' · '),
              style: F.cap.copyWith(color: p.ink3))),
        ],
        // Only a night with a hole needs its parts spelled out: what share was
        // asleep is one of the rows against your usual.
        if (watched != null) ...[
          const SizedBox(height: S.x4),
          InlineMetrics([
            (l?.sleepDetailInBed ?? 'In bed', hm(inBed), C.indigo),
            (l?.sleepDetailRecorded ?? 'Recorded', hm(watched), C.sky),
            if (eff != null)
              (l?.sleepDetailAsleep ?? 'Asleep', _pct(eff * 100), C.green),
          ], section: SleepSection.night,
            ),
        ],
        if (watched != null) ...[
          const SizedBox(height: S.x3),
          _values(Figure(
            l?.sleepDetailRecordedExplain(hm(watched), hm(inBed!)) ??
                'Recorded ${hm(watched)} of your ${hm(inBed!)} in bed. '
                    'Percentages use the recorded time.',
            section: SleepSection.night,
            style: F.over.copyWith(color: p.ink3, height: 1.5),
          ),
            ),
        ],
    ]);
  }

  /// Where this night's window came from, and the user's say over it.
  ///
  /// `sleep_source` has been on the day bundle all along — 'auto' (staged from
  /// the signals), 'auto_fallback' (the HR-led guess staging falls back to when
  /// it cannot find the edges), 'manual' / 'confirmed' (the user's own). The
  /// repository comment already said it "drives the Sleep screen's confirm
  /// prompt + edit affordance"; nothing did, and `sleep_override` had no writer
  /// anywhere in the app, so the derive engine's user-window restage path could
  /// never run and a mis-staged night was uncorrectable.
  ///
  /// Naps have their own screen and their own table (`sleep_nap`, with a real
  /// writer — `LocalDb.putNapEdit`/`deleteNapEdit`), reached from the Health
  /// screen's nap row. They are not folded into this card: a night's window
  /// is one thing you either confirm or move, naps are a list you add to and
  /// remove from, and `_editWindow` below only ever asks two time pickers for
  /// one pair of times — the wrong shape for "how many, which ones".
  /// The door to the naps screen, for [day] — not inside `_windowCard`, so it
  /// still renders on a day with no scored main-sleep window (worn all day,
  /// off overnight, or a night the user rejected outright).
  Widget? _napsLink(BuildContext c, AppLocalizations? l, String? day) =>
      day == null ? null : TextButton(
        onPressed:
            _saving || Shown.waiting(c, SleepSection.night) ? null : () => go(c, NapsScreen(day: day)),
        child: PendingReview(ActivityKind.nap, (c, n) => Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: S.x2,
          children: [
            Text(l?.sleepDetailEditNaps ?? 'Naps'),
            if (n > 0) ...[
              Text(reviewText(c, n),
                  style: F.cap.copyWith(color: P.of(c).ink3)),
              const ReviewDot(),
            ],
          ],
        )),
      );

  List<Widget>? _windowCard(
      BuildContext c, P p, SleepData d, Map<String, dynamic> n, Widget? naps,
  ) {
    final l = AppLocalizations.of(c);
    final day = d.day;
    final t0 = (n['onset_ts'] as num?)?.round();
    final t1 = (n['wake_ts'] as num?)?.round();
    if (day == null || t0 == null || t1 == null) return null;
    final source = (n['sleep_source'] as String?) ?? 'auto';
    final mine = source == 'manual' || source == 'confirmed';
    final fallback = source == 'auto_fallback';
    final vendor = source == 'vendor_staged';

    final busy = _saving;
    final locked = busy || _model.loading || !_model.correctable || _failed;
    return [
      const SizedBox(height: S.x3),
      // No card: a correction is an exception, so it is a caption and links
      // under the chart it corrects.
      GuideBox(card: true, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: S.x1),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // The ordinary case says nothing: a line that is always there is
          // not information.
          if (mine || fallback || vendor)
            Row(children: [
              Icon(mine ? LucideIcons.userCheck : LucideIcons.wandSparkles,
                  size: 14, color: p.ink3),
              const SizedBox(width: S.x2),
              Expanded(
                child: Text(
                  mine
                      ? (l?.sleepDetailWindowMine ?? 'You set this window')
                      : fallback
                          ? (l?.sleepDetailWindowEstimatedHr ??
                              'Sleep times estimated from heart rate')
                          : (l?.sleepDetailStagedByRing ??
                              'Staged by your device'),
                  style: F.cap.copyWith(color: p.ink3),
                ),
              ),
            ]),
          if (fallback) ...[
            const SizedBox(height: S.x2),
            Text(
              l?.sleepDetailWindowBestGuess ??
                  'These are a best guess. Check them.',
              style: F.cap.copyWith(color: p.ink3),
            ),
          ],
          // SLP-02 — settling time, and ONLY here. On the auto path the window
          // is built from stillness gated on a sleep-ish heart rate, so it
          // cannot begin before you are already lying quiet: the 40 minutes of
          // tossing falls outside it and the latency would come out near zero.
          // On a window the user asserted, the number means what people think
          // it means. The pipeline abstains for both reasons; this only draws
          // what it published.
          if (mine && d.solMin != null) ...[
            const SizedBox(height: S.x2),
            Text(
              l?.sleepDetailWindowSol(_solBand(c, d.solMin!)) ??
                  'From the start of your window to asleep: '
                      '${_solBand(c, d.solMin!)}.',
              style: F.cap.copyWith(color: p.ink3),
            ),
          ],
          // No buttons when uncorrectable; the note says why: pruned
          // recordings, or (imported, never worn) nothing to re-analyse.
          if (!_model.correctable && !_model.loading) ...[
            _model.recordingsPruned
                ? _uncorrectableNote(c, l)
                : _noRecordingsNote(c, l),
            ?naps,
          ] else
          ExcludeSemantics(
            excluding: !_model.correctable,
            child: Wrap(spacing: S.x2, children: [
            if (fallback && _model.confirmable)
              TextButton(
                onPressed: locked ? null : () => _confirmWindow(day),
                child: Text(l?.sleepDetailConfirmTimes ?? 'These times are right',
                      ),
              ),
            TextButton(
              onPressed: locked ? null : () => _editWindow(day, t0, t1),
              child: Text(mine
                  ? (l?.sleepDetailChangeTimes ?? 'Change the times')
                  : (l?.sleepDetailSetTimesMyself ?? 'Set the times myself'),
                    ),
            ),
            if (mine && _model.wholeNightKept)
              TextButton(
                onPressed: locked ? null : () => _clearWindow(day),
                child:
                    Text(l?.sleepDetailBackToAutomatic ?? 'Back to automatic',
                      ),
              ),
            // The missing third answer next to "Looks right"/"Edit": naps
            // already have a reject action (sleep_nap source='rejected');
            // a whole-night main-sleep session didn't (edge#248).
            TextButton(
              onPressed: locked
                  ? null
                  : () async {
                      // On the oldest kept night there is no undo.
                      if (!_model.wholeNightKept &&
                          !await confirmRemove(c,
                              title: l?.sleepDetailNotSleep ?? 'Not sleep',
                              body: l?.sleepDetailNotSleepNoUndo ??
                                  'This can\u2019t be undone: the evening before this night is no longer on the phone.',
                              remove: l?.sleepDetailNotSleep ?? 'Not sleep',
                                )) {
                        return;
                      }
                      _rejectWindow(day);
                    },
              child: Text(l?.sleepDetailNotSleep ?? 'Not sleep'),
            ),
            ?naps,
            ]),
          ),
          if (_model.correctable && !_model.wholeNightKept) _eveningPrunedNote(c, l),
          if (busy) ...[
            const SizedBox(height: S.x2),
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(l?.sleepDetailReanalysing ?? 'Re-analysing the night…',
                  style: F.cap.copyWith(color: p.ink3),
                ),
            ),
          ],
          if (!busy && _noticeFor(d) != null) ...[
            const SizedBox(height: S.x3),
            Semantics(
              container: true,
              liveRegion: true,
              child: StatusCard(
                l?.sleepDetailCorrectionFailedTitle ??
                    'That correction has not been applied',
                _noticeFor(d)!,
                icon: LucideIcons.triangleAlert,
              ),
            ),
          ],
        ],
        ),
      )),
    ];
  }

  /// Stands in for the correction buttons on a night that can no longer be
  /// re-analysed, so it isn't offered a fix that can't land.
  Widget _uncorrectableNote(BuildContext c, AppLocalizations? l) => Text(
        l?.sleepDetailCorrectionUnavailable ??
            'This night\u2019s detailed recordings are no longer on the phone, '
                'so its sleep can\u2019t be corrected now.',
        style: F.cap.copyWith(color: P.of(c).ink3),
      );

  /// An uncorrectable night whose recordings were never here to prune.
  Widget _noRecordingsNote(BuildContext c, AppLocalizations? l) => Text(
        l?.sleepDetailCorrectionNoRecordings ??
            'This night has no detailed recordings on the phone, so its sleep '
                'can\u2019t be corrected.',
        style: F.cap.copyWith(color: P.of(c).ink3),
      );

  /// On the oldest kept night: says why only some corrections are offered.
  Widget _eveningPrunedNote(BuildContext c, AppLocalizations? l) => Text(
        l?.sleepDetailCorrectionEveningPruned ??
            'The evening before this night is no longer on the phone, so only '
                'a bedtime after midnight, or Not sleep, can be applied.',
        style: F.cap.copyWith(color: P.of(c).ink3),
      );

  Future<void> _confirmWindow(String day) => _runOverride(
        day,
        () => context.read<AppState>().confirmSleep(day),
        applied: (n) => n['sleep_source'] == 'confirmed',
      );

  Future<void> _clearWindow(String day) => _runOverride(
      day, () => context.read<AppState>().clearSleepOverride(day));

  Future<void> _rejectWindow(String day) => _runOverride(
        day,
        () => context.read<AppState>().rejectSleep(day),
        applied: (n) =>
            n['sleep_source'] == 'rejected' && n['has_sleep'] != true,
      );

  /// Two pickers, seeded from the window we already have — the user is
  /// correcting times, not entering a date. See [correctedSleepWindow].
  ///
  /// True when the window was stored. It is written without requiring
  /// recordings by default: the night may not have synced yet. [endsOn] is the
  /// day the window must end on when the seed is a placeholder, not a night.
  Future<bool> _editWindow(String day, int t0, int t1,
      {DateTime? endsOn}) async {
    final onset = DateTime.fromMillisecondsSinceEpoch(t0 * 1000);
    final wake = DateTime.fromMillisecondsSinceEpoch(t1 * 1000);
    final l = AppLocalizations.of(context);
    final bed = await pickTime(
      context,
      initialTime: TimeOfDay.fromDateTime(onset),
      helpText: l?.sleepDetailBedTimeHelp ?? 'When you got into bed',
    );
    if (bed == null || !mounted) return false;
    final up = await pickTime(
      context,
      initialTime: TimeOfDay.fromDateTime(wake),
      helpText: l?.sleepDetailWakeTimeHelp ?? 'When you got up',
    );
    if (up == null || !mounted) return false;
    final (newOnset, newWake) = endsOn != null
        ? windowEndingOn(endsOn, bed, up)
        : correctedSleepWindow(onset, wake, bed, up);
    // Applied = the stored night IS the typed window. The source alone can't
    // say: re-timing a night that is already manual leaves it unchanged, and
    // a window erased by the derive comes back as a different source.
    bool near(Object? ts, DateTime t) =>
        ts is num &&
        (ts.round() - t.millisecondsSinceEpoch ~/ 1000).abs() <= 120;
    // Keyed to the day the corrected window ends on; the derive reads
    // overrides by that key. A moved key leaves the old row behind: clear it.
    final key = dayLabelOf(newWake);
    return _runOverride(
      key,
      () async {
        final app = context.read<AppState>();
        await app.setSleepOverride(key, newOnset, newWake,
            requireSubstrate: false,
        );
        if (key != day) await app.clearSleepOverride(day);
        return null;
      },
      applied: (n) =>
          n['sleep_source'] == 'manual' &&
          near(n['onset_ts'], newOnset) &&
          near(n['wake_ts'], newWake),
    );
  }

  /// "I was asleep" on a night with no window: the edit pickers, seeded with
  /// 23:00 the evening before and 07:00 on [day] (the night belongs to the
  /// day it ends on).
  Future<void> _addWindow(String day) async {
    final d = DateTime.tryParse(day);
    if (d == null) return;
    await _editWindow(
      day,
      DateTime(d.year, d.month, d.day - 1, 23).millisecondsSinceEpoch ~/ 1000,
      DateTime(d.year, d.month, d.day, 7).millisecondsSinceEpoch ~/ 1000,
      endsOn: d,
    );
  }

  /// Every override path is the same shape: write it, wait for the forced
  /// re-derive, then reload the screen from what the engine produced. The
  /// screen must not keep drawing the old night's numbers under a new window.
  ///
  /// [applied] reads the reloaded night and says whether the edit took. Without
  /// it, a changed source is the test (clearing an override).
  ///
  /// True when the row was stored (the write did not throw), whether or not
  /// the reloaded night shows it yet.
  Future<bool> _runOverride(
    String day,
    Future<Object?> Function() write, {
    bool Function(Map<String, dynamic> night)? applied,
  }) async {
    if (_saving) return false;
    setState(() {
      _saving = true;
      _overrideFailed = null;
      _overrideWaiting = false;
    });
    // A read can start while the time pickers are open (a sync, any
    // revision). The confirmed times are kept and written once it lands, so
    // the write is never judged against a night that is still being read.
    await _model.settled();
    if (!mounted) return false;
    if (_model.section(SleepSection.night) is! SectionValue) {
      // The night did not load; its failure card offers the retry.
      setState(() => _saving = false);
      return false;
    }
    final l = AppLocalizations.of(context);
    String? failed;
    // setSleepOverride says false when the row is stored but the re-derive
    // threw; that is a failure to apply, not "waiting for the band".
    var rederived = true;
    // Read before the write: the write's own reload marks the night unread,
    // and an unread night reads as 'auto', the very value a clear produces.
    final before = _source;
    // New times can end on another day and be saved under it while this
    // night stays on screen, so leaving the night is measured from this
    // selection, not from the key.
    final shown = _model.day ?? _model.dates.day;
    try {
      rederived = await write() != false;
    } on SleepCorrectionUnavailable catch (e) {
      // Nothing was written, and re-analysing everything can't reach this
      // night either, so the generic "tap Re-analyze everything" advice is
      // wrong.
      failed = e.napOverlap
          ? (l?.napsOverlap ??
              'That overlaps a nap already on this day. '
                  'Remove that one first, rather than counting the same hour twice.')
          : e.eveningPruned
          ? (l?.sleepDetailCorrectionEveningPruned ??
              'The evening before this night is no longer on the phone, so '
                  'only a bedtime after midnight, or Not sleep, can be '
                  'applied.')
          : (l?.sleepDetailCorrectionUnavailable ??
              'This night\u2019s detailed recordings are no longer on the '
                  'phone, so its sleep can\u2019t be corrected now.');
    } catch (e) {
      debugPrint('sleep detail: override failed: $e');
      failed = l?.sleepDetailCorrectionNotSaved ??
          'That correction may not have been saved. Check this night, then try again.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (mounted) await _model.afterOverride(day);
    if (!mounted) return failed == null;
    // EVERY failure below this screen is silent: the forced re-derive catches
    // and logs its own throw, and it returns at its first line when another
    // re-analysis is already running. Both leave the write in the database and
    // the night on screen unchanged — indistinguishable from a correction that
    // worked, which is how a rejected one got dropped without a word. So the
    // reloaded night is checked against what the edit asked for.
    // The user stepped to another night meanwhile: nothing on screen is
    // about this edit.
    final selectedDay = _model.day ?? _model.dates.day;
    if (selectedDay != null && selectedDay != day && selectedDay != shown) {
      return failed == null;
    }
    // A refused write is reported where it started. Whether a stored edit
    // took can only be read from the edited night after a full reload. When
    // the key moved or the read failed there is no such night, so no verdict
    // is given; the failed night offers its own retry.
    final nightMatches = _d != null && _d!.day == day;
    if (failed == null &&
        ((selectedDay != null && selectedDay != day) ||
            (_model.failed && !nightMatches))) {
      return true;
    }
    final took = applied != null
        ? applied(_d?.night ?? const <String, dynamic>{})
        : _d != null && _source != before;
    if (failed != null || !took) {
      final empty = _userWindowEmpty(_d?.night ?? const <String, dynamic>{}, l);
      // Stored, but the band has nothing for this day yet.
      final waiting =
          failed == null &&
          !_model.failed &&
          rederived &&
          empty == null &&
          (_d?.day == null || (!_model.correctable && !_model.recordingsPruned));
      setState(() {
        _overrideWaiting = waiting;
        _overrideWaitingDay = waiting ? day : null;
        _overrideFailedDay = _noticeNight(_d ?? const SleepData());
        _overrideFailed = failed ??
            empty ??
            (waiting
                ? l?.sleepDetailWindowWaitingSync ??
                    'If your band has this night stored, it scores after the next sync.'
                : null) ??
            l?.sleepDetailReanalyseFailed ??
            'Your change is saved, but this night wasn’t updated. Open Analytics and tap Re-analyze everything.';
      });
    }
    return failed == null;
  }

  /// Why a night the user set the times for still has nothing to show, or
  /// null when it isn't one. The re-analysis ran and kept the window; the band
  /// just recorded too little of it (charger, off the wrist) or no sleep in it,
  /// so the generic "another run was busy, re-analyse everything" would send
  /// the user to a re-run that gives the same answer.
  static String? _userWindowEmpty(
      Map<String, dynamic> n, AppLocalizations? l) {
    final src = n['sleep_source'];
    if ((src != 'manual' && src != 'confirmed') || n['has_sleep'] == true) {
      return null;
    }
    return n['absence_reason'] != null
        ? (l?.sleepDetailWindowUnrecorded ??
            'Your times are saved, but the band wasn\u2019t recording for most '
                'of those hours (off your wrist or charging), so there\u2019s '
                'no night to score.')
        : (l?.sleepDetailWindowNoSleep ??
            'Your times are saved, but the band\u2019s recordings for those '
                'hours show no sleep to score.');
  }

  /// Why an automatic night has nothing to show, when the derive knows: the
  /// heart rate found a night but the band recorded too little movement
  /// across it to stage one. Null otherwise, so an ordinary empty night keeps
  /// the generic message.
  static String? _autoNightUnrecorded(
      Map<String, dynamic> n, AppLocalizations? l,
  ) {
    final src = n['sleep_source'];
    if (src == 'manual' ||
        src == 'confirmed' ||
        src == 'rejected' ||
        n['has_sleep'] == true ||
        n['absence_reason'] == null) {
      return null;
    }
    return l?.sleepDetailNightUnrecorded ??
        'Your heart rate shows a night\u2019s sleep, but the band recorded '
            'too little movement data for most of it, so there\u2019s no '
            'night to score.';
  }

  /// Where the drawn window came from: 'auto', 'auto_fallback', 'manual' or
  /// 'confirmed'.
  String? get _source => (_d?.night['sleep_source'] as String?) ?? 'auto';

  /// The hypnogram, as the centrepiece rather than as an illustration. The
  /// cycle count rides underneath it because it is a property of this shape,
  /// not a section of its own.
  /// The selected device's night, or null when ours is shown.
  Map<String, dynamic>? _deviceNight(SleepData d) {
    final id = _staging;
    if (id == null) return null;
    for (final dn in d.deviceNights) {
      if (dn['device_id'] == id) return Map<String, dynamic>.from(dn);
    }
    return null;
  }

  ({Widget body, bool chart}) _night(BuildContext c, P p, SleepData d, Map<String, dynamic> n,
      {Map<String, dynamic>? device,
  }) {
    final l = AppLocalizations.of(c);
    final stages = device == null ? d.stages : SleepData.stagesOf(device);
    if (Shown.waiting(c, SleepSection.night) && stages.isEmpty) {
      return (
        chart: true,
        body: ChartFrame(
          section: SleepSection.night,
          title: l?.sleepDetailThroughTheNight ?? 'Through the night',
          unit: l?.sleepDetailUnitStage ?? 'stage',
          header: false,
          height: 132,
          child: const SizedBox.expand(),
        ),
      );
    }
    final totals = _stageTotals(device ?? n, device: device != null);
    if (stages.isEmpty) {
      final none = _values(StatusCard(
        l?.sleepDetailNoHypnogramTitle ?? 'No hypnogram for this night',
        l?.sleepDetailNoHypnogramBody ??
            'Staging needs movement and beat timing. One was missing.',
        icon: LucideIcons.chartNoAxesColumn,
      ));
      // The night's stage figures can be stored without the minute-by-minute
      // track, and they still get said.
      return (
        chart: false,
        body: totals.isEmpty
            ? none
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                none,
                const SizedBox(height: S.x3),
                Surface(child: _stages(c, p, totals)),
              ]),
      );
    }
    final t0 = (n['onset_ts'] as num?)?.round();
    final t1 = (n['wake_ts'] as num?)?.round();
    final cycles = (n['cycle_count'] as num?)?.toInt() ?? 0;
    // One lane per stage, tall enough for its own name at any text size.
    final scaler = MediaQuery.textScalerOf(c);
    final lane = math.max(33.0, scaler.scale(F.over.fontSize!) * F.over.height! + 8,
    );
    final facts = _shape(c, d, cycles);
    final notes = [
      // What each stage came to. A device's own card lists its minutes itself.
      if (device == null && totals.isNotEmpty)
        [
          for (final s in SleepStage.values.reversed)
            if (totals[s] case final v?) '${s.label(l)}: $v',
        ].join('\n'),
      // Only our own staging is a range. A device counts its stages, and its
      // card says which ones it cannot report.
      if (device == null &&
          _ranges(n) != null &&
          n['sleep_source'] != 'vendor_staged' &&
          totals.isNotEmpty)
        l?.sleepDetailStageRangeExplain ??
            'Each stage is a range, narrower the better we saw the night. Deep is the widest; awake is one figure. Nerd stats has exact counts.',
      if (d.awakenings?.round() case final w?)
        w == 0
            ? (l?.sleepDetailNoLongWakeups ??
                'No wake-ups of 5 minutes or more.')
            : (l?.sleepDetailLongWakeups(w) ??
                'At least $w wake-up${w == 1 ? '' : 's'} of 5 minutes or more.'),
    ];
    return (
      chart: true,
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LayoutBuilder(builder: (c, box) {
          final nameW = _laneNameWidth(c, box.maxWidth, stages, totals);
          final plotW = box.maxWidth - nameW - S.x2;
          final mid = t0 != null && t1 != null && t1 > t0
              ? clockOfTs(t0 + (t1 - t0) ~/ 2)
              : null;
          return ChartFrame(
            section: SleepSection.night,
            title: l?.sleepDetailThroughTheNight ?? 'Through the night',
            unit: l?.sleepDetailUnitStage ?? 'stage',
            header: false,
            height: lane * 4,
            // Under the bars only, not under the names beside them.
            xInsets: EdgeInsets.only(left: nameW + S.x2),
            xLabels: [
              clockOfTs(t0),
              // The middle time gives way where three do not fit: large text,
              // or "10:30 PM" on a narrow phone.
              if (mid != null &&
                  !bigText(c) &&
                  _widest(c, [clockOfTs(t0), mid, clockOfTs(t1)], F.over) <=
                      plotW / 3)
                mid,
              clockOfTs(t1),
            ],
            child: _labelledHypnogram(
                c, p, d, stages, n, lane, totals, nameW),
          );
        }),
        Row(children: [
          Expanded(
              child: _values(ValueListenableBuilder<int?>(
            valueListenable: _scrubT,
            builder: (c, _, _) => _stageAt(c, p, n),
          ))),
          if (notes.isNotEmpty)
            InfoButton(l?.sleepDetailStagesSection ?? 'Stages',
                notes.join('\n\n')),
        ]),
        if (device != null) ..._deviceStaging(c, p, device),
        // Not our staging: say whose it is, wherever it is drawn.
        if (device == null && n['sleep_source'] == 'vendor_staged') ...[
          const SizedBox(height: S.x2),
          _values(Pill(l?.sleepDetailStagedByRing ?? 'Staged by your device', C.n500,
              ),
            ),
        ],
        // Wake-ups and the longest stretch come with the signals, so the line
        // waits for them in its own height instead of growing by a row.
        if (facts != null)
          Slow(
              section: SleepSection.signals,
              memoryId: 'sleep-shape',
              child: Figure(facts, style: F.cap.copyWith(color: p.ink3))),
      ]),
    );
  }

  /// What a device's own staging says, in its words: whose it is, its stage
  /// minutes, and which stages it cannot report at all.
  List<Widget> _deviceStaging(BuildContext c, P p, Map<String, dynamic> dn) {
    final l = AppLocalizations.of(c);
    final label = (dn['label'] as String?) ?? 'Device';
    final minutes = <String, int>{
      for (final e in ((dn['stage_min'] as Map?) ?? const {}).entries)
        if (e.key is String && e.value is num)
          e.key as String: (e.value as num).round(),
    };
    final reported = vendorStagesReported(dn['family'] as String?);
    String name(String s) => switch (s) {
          'wake' => l?.sleepDetailStageAwake ?? 'Awake',
          'light' => l?.sleepDetailLight ?? 'Light',
          'deep' => l?.sleepDetailDeep ?? 'Deep',
          'rem' => l?.sleepDetailStageRem ?? 'REM',
          _ => s,
        };
    final parts = [
      for (final s in const ['deep', 'rem', 'light', 'wake'])
        if (reported.contains(s) && minutes[s] != null)
          '${name(s)} ${hm(minutes[s]!.toDouble())}',
    ];
    final missing = [
      for (final s in const ['rem', 'wake'])
        if (!reported.contains(s)) name(s),
    ];
    return [
      const SizedBox(height: S.x2),
      _values(Pill(l?.sleepDetailStagedBy(label) ?? 'Staged by $label', C.n500),
      ),
      if (parts.isNotEmpty) ...[
        const SizedBox(height: S.x2),
        _values(Figure(parts.join(' · '),
            style: F.over.copyWith(color: p.ink2, height: 1.5),
          ),
        ),
      ],
      if (missing.isNotEmpty) ...[
        const SizedBox(height: S.x1),
        _values(Figure(
          l?.sleepDetailDeviceMissingStages(label, missing.join(' / ')) ??
              '$label does not report ${missing.join(' or ')}; that time is '
                  'counted in its other stages.',
          style: F.over.copyWith(color: p.ink3, height: 1.5),
        ),
        ),
      ],
    ];
  }

  /// The shape of the night in one short line: cycles, wake-ups, longest
  /// stretch. Null when the pipeline published none of them.
  ///
  /// The wake-up count is a FLOOR: a 1 Hz wrist cannot see the 3-15 s arousals
  /// a lab counts. The info button beside the line says so.
  String? _shape(BuildContext c, SleepData d, int cycles) {
    final l = AppLocalizations.of(c);
    final w = d.awakenings?.round();
    final longest = d.longestSleepMin;
    final parts = [
      if (cycles > 0)
        l?.sleepDetailNightCycles(cycles) ??
            '$cycles cycle${cycles == 1 ? '' : 's'}',
      if (w != null)
        w == 0
            ? (l?.sleepDetailNightNoWakeups ?? 'no wake-ups of 5 min or more')
            : (l?.sleepDetailNightWakeups(w) ??
                '$w wake-up${w == 1 ? '' : 's'} of 5 min or more'),
      if (longest != null)
        l?.sleepDetailNightLongest(hm(longest)) ??
            'longest stretch ${hm(longest)}',
    ];
    if (parts.isEmpty) return null;
    final line = parts.join(' · ');
    return line[0].toUpperCase() + line.substring(1);
  }

  /// The night split into stretches we watched and holes we did not:
  /// `(stages, columns)`, where a null stage list is time the band was not
  /// recording and is drawn as NOTHING.
  ///
  /// A gap is the only honest mark for "not a measurement". There is no fifth
  /// lane and there should not be one — a lane is a stage, and this is the
  /// absence of one.
  static List<(List<SleepStage>?, int)> _runs(List<SleepStage?> st) {
    final out = <(List<SleepStage>?, int)>[];
    var i = 0;
    while (i < st.length) {
      var j = i;
      while (j + 1 < st.length && (st[j + 1] == null) == (st[i] == null)) {
        j++;
      }
      out.add(st[i] == null
          ? (null, j - i + 1)
          : (st.sublist(i, j + 1).cast<SleepStage>(), j - i + 1),
      );
      i = j + 1;
    }
    return out;
  }

  /// A [Scrubber], not a drag gesture: what matters is where the pointer IS,
  /// and the 44 pt tap rule does not apply to a continuous readout. What DOES
  /// apply is that the readout has to exist without a pointer — [Scrubber]
  /// carries the slider role and speaks [describe] at each step.
  Widget _hypnogram(BuildContext c, P p, SleepData d, List<SleepStage?> stages,
          Map<String, dynamic> n, double height,
  ) =>
      ValueListenableBuilder<int?>(
        valueListenable: _scrubT,
        builder: (c, _, _) => Scrubber(
        value: _fracIn(_scrubT.value, _spanOf(n)),
        onChanged: (v) {
          final at = _instantAt(v, _spanOf(n)), was = _scrubT.value;
          // Felt when the finger crosses into another stage.
          if (was != null &&
              SleepData.stageAt(n, was) != SleepData.stageAt(n, at)) {
            tick();
          }
          _scrubT.value = at;
        },
        label: AppLocalizations.of(c)?.sleepDetailHypnogramLabel ?? 'Hypnogram',
        describe: (v) {
          final l = AppLocalizations.of(c);
          final t0 = (n['onset_ts'] as num?)?.toInt();
          final t1 = (n['wake_ts'] as num?)?.toInt();
          final at = (t0 == null || t1 == null || t1 <= t0)
              ? (l?.sleepDetailPercentThroughNight((v * 100).round()) ??
                  '${(v * 100).round()}% through the night')
              : clockOfTs(t0 + ((t1 - t0) * v).round());
          // The same boundaries the panel reads, at the same second.
          final (known, st) = (t0 == null || t1 == null || t1 <= t0)
              ? (
                  stages.isNotEmpty,
                  stages.isEmpty
                      ? null
                      : stages[(v * (stages.length - 1))
                          .round()
                          .clamp(0, stages.length - 1,
                    )],
            )
              : SleepData.stageAt(n, t0 + ((t1 - t0) * v).round());
          final base = _scrubBase(c, at, known, st);
          // The panel under this chart is silent while a finger is on it, so
          // the slider speaks the whole reading, signals included.
          return (t0 == null || t1 == null || t1 <= t0)
              ? base
              : _scrubSays(c, p, d, base, t0 + ((t1 - t0) * v).round());
        },
        child: SizedBox(
          height: height,
          child: Stack(children: [
            // One painter per watched stretch, laid out by its width in
            // columns, with nothing at all where the band was not recording.
            // Every painter gets the same height, so the four lanes stay on the
            // same four lines across the whole night.
            // The night draws itself in from bedtime to waking.
            DrawIn((c, t) => ClipRect(
              clipper: SweepClip(t),
              child: Row(children: [
              for (final (st, cols) in _runs(stages))
                Expanded(
                  flex: cols,
                  child: st == null
                      ? const SizedBox.expand()
                      : CustomPaint(
                          size: Size.infinite,
                          painter: Hypnogram(st, p),
                        ),
                ),
            ],
          ),
            )),
            if (_fracIn(_scrubT.value, _spanOf(n)) case final f?)
              // Aligned by fraction rather than by a measured offset, so the
              // cursor needs no width from the layout.
              Align(
                alignment: Alignment(f * 2 - 1, 0),
                child: SizedBox(width: 2, height: double.infinity,
                    child: ColoredBox(color: p.ink),
              ),
              ),
          ],
      ),
        ),
      ),
);

  /// The stretch a night's chart runs over: onset to wake, or a unit-less
  /// stand-in when the night has no bounds (then the cursor is a percentage and
  /// only the hypnogram, which needs no clock, uses it).
  static (int, int) _spanOf(Map<String, dynamic> n) {
    final t0 = (n['onset_ts'] as num?)?.toInt();
    final t1 = (n['wake_ts'] as num?)?.toInt();
    return (t0 == null || t1 == null || t1 <= t0) ? (0, 1000000) : (t0, t1);
  }

  /// Where [t] sits across [span], or null when it is outside it.
  static double? _fracIn(int? t, (int, int) span) =>
      t == null || t < span.$1 || t > span.$2
          ? null
          : (t - span.$1) / (span.$2 - span.$1);

  static int _instantAt(double v, (int, int) span) =>
      span.$1 + ((span.$2 - span.$1) * v).round();

  /// The slider's first words: the time and, when the night is staged at all,
  /// the stage there ("not measured" for a known hole). A night with no
  /// staging says no stage, as its panel shows none.
  String _scrubBase(BuildContext c, String at, bool known, SleepStage? stage) {
    if (!known) return at;
    final l = AppLocalizations.of(c);
    final name = stage == null
        ? (l?.sleepDetailNotMeasured ?? 'not measured')
        : _stageName(c, stage);
    return l?.sleepDetailScrubAt(at, name) ?? '$at, $name';
  }

  /// The night's signals at second [t]: the cells the panel lists under the
  /// stage, and what the slider speaks, from one place.
  List<ChartPanelCell> _signalCells(
      BuildContext c, P p, SleepData d, int t) {
    final l = AppLocalizations.of(c);
    num? at(String key) {
      final list = d.timeline[key];
      if (list is! List) return null;
      num? best;
      var bestGap = 1 << 30;
      for (final e in list) {
        if (e is Map && e['t'] is num && e['v'] is num) {
          final gap = ((e['t'] as num).round() - t).abs();
          if (gap < bestGap) {
            bestGap = gap;
            best = e['v'] as num;
          }
        }
      }
      return bestGap > 900 ? null : best;
    }

    // A signal gets a cell when the night recorded it at all; then a moment
    // without it reads a dash rather than the cell disappearing.
    bool recorded(String key) {
      final list = d.timeline[key];
      return list is List &&
          list.any((e) => e is Map && e['t'] is num && e['v'] is num);
    }

    String? reading(String key, int places, String unit) {
      final v = at(key);
      return v == null
          ? null
          : sleepReadingText(l, places == 0 ? v.round() : v, places, unit);
    }

    return [
      if (recorded('hr'))
        ChartPanelCell(l?.sleepDetailHeartRate ?? 'Heart rate',
            color: p.on(C.red), value: reading('hr', 0, 'bpm'),
        ),
      if (recorded('hrv'))
        ChartPanelCell(l?.sleepDetailHrv ?? 'HRV',
            color: p.on(C.green), value: reading('hrv', 0, 'ms'),
        ),
      if (recorded('resp'))
        ChartPanelCell(l?.sleepDetailBreathing ?? 'Breathing',
            color: p.on(C.teal), value: reading('resp', 1, 'br/min'),
        ),
    ];
  }

  /// [base] (the time and stage) with every signal at second [t] after it:
  /// the whole reading the panel shows, for the slider to speak while the
  /// panel is silent.
  String _scrubSays(BuildContext c, P p, SleepData d, String base, int t) {
    final l = AppLocalizations.of(c);
    final none = l?.metricDetailNoRecordLabel ?? 'No record';
    return [
      base,
      for (final x in _signalCells(c, p, d, t))
        '${x.label} ${x.value ?? none}',
    ].join(', ');
  }

  /// The panel under a night chart: at rest the stage and every signal at wake
  /// (Latest), while scrubbing the same at that instant (Selected). Both
  /// charts share one scrub fraction; each panel reads its own chart's instant.
  ///
  /// The stage comes from the night's timestamped boundaries ([n], so a
  /// device's own staging reads its own night); each signal is its nearest
  /// reading within 15 minutes or a dash — never a neighbour further away.
  /// Skin temperature has a lane in the chart but no cell here: it is the raw
  /// sensor count minus the day so far's median, so the number has no unit and
  /// moves as the day grows.
  /// The stage has its own line under its own chart ([_stageAt]), so neither
  /// repeats the other.
  Widget _scrubPanel(
      BuildContext c, P p, SleepData d, Map<String, dynamic> n) {
    final t0 = (n['onset_ts'] as num?)?.toInt();
    final t1 = (n['wake_ts'] as num?)?.toInt();
    if (t0 == null || t1 == null || t1 <= t0) return const SizedBox.shrink();
    // The shared instant, when this night contains it; else this chart rests.
    final scrubbed = _fracIn(_scrubT.value, (t0, t1)) != null;
    final t = scrubbed ? _scrubT.value! : t1;

    final stage = SleepData.stageAt(n, t).$2;
    final cells = _signalCells(c, p, d, t);
    if (cells.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: S.x3),
      child: ChartPanel(
        time: clockOfTs(t),
        // Every half hour and the wake itself: the caption reserves the
        // tallest of these, so a scrub never reflows the panel.
        timeSpan: [
          for (var s = t0; s < t1; s += 1800) clockOfTs(s),
          clockOfTs(t1),
        ],
        scrubbed: scrubbed,
        color: stage == null ? p.ink2 : p.on(Hypnogram.cols(p)[stage]!),
        cells: cells,
      ),
    );
  }

  /// The line under the stages: the moment under the finger and its stage. At
  /// rest it says what the chart does, on the same line, so a touch moves
  /// nothing. The slider speaks the reading itself.
  Widget _stageAt(BuildContext c, P p, Map<String, dynamic> n) {
    final l = AppLocalizations.of(c);
    final t0 = (n['onset_ts'] as num?)?.toInt();
    final t1 = (n['wake_ts'] as num?)?.toInt();
    if (t0 == null || t1 == null || t1 <= t0) return const SizedBox.shrink();
    final (known, stage) =
        _scrubT.value == null
            ? (false, null)
            : SleepData.stageAt(n, _scrubT.value!);
    // Large text needs a second line for the longest stage name. Both states
    // hold the same height.
    final lines = bigText(c) ? 2 : 1;
    final style = F.cap;
    return ConstrainedBox(
      constraints: BoxConstraints(
          minHeight: MediaQuery.textScalerOf(c)
                  .scale(style.fontSize! * style.height!) *
              lines),
      child: _fracIn(_scrubT.value, (t0, t1)) == null
          ? Text(l?.sleepDetailTapDragNone ?? 'Tap or drag for any moment',
              maxLines: lines,
              overflow: TextOverflow.ellipsis,
              style: style.copyWith(color: p.ink3))
          : ExcludeSemantics(
              child: Text(
                  key: const ValueKey('sleep-stage-at'),
                  [
                    clockOfTs(_scrubT.value!),
                    if (known)
                      stage == null
                          ? l?.sleepDetailNotMeasuredCap ?? 'Not measured'
                          : _stageName(c, stage),
                  ].join(' · '),
                  maxLines: lines,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(
                      fontWeight: FontWeight.w600,
                      color: stage == null
                          ? p.ink2
                          : p.on(Hypnogram.cols(p)[stage]!))),
            ),
    );
  }

  String _stageName(BuildContext c, SleepStage s) {
    final l = AppLocalizations.of(c);
    return switch (s) {
      SleepStage.awake => l?.sleepDetailStageAwake ?? 'Awake',
      SleepStage.rem => l?.sleepDetailStageRem ?? 'REM',
      SleepStage.light => l?.sleepDetailStageLight ?? 'Light sleep',
      SleepStage.deep => l?.sleepDetailStageDeep ?? 'Deep sleep',
    };
  }

  /// The hypnogram with each lane named on its left, so nobody has to match a
  /// colour to a key. What each stage came to is behind the info button.
  ///
  /// The plot comes first: the name column is capped at [_nameShare] of the
  /// card and ellipsizes past it ("Бодрствование" at 3x would otherwise eat
  /// the chart).
  static const _nameShare = .3;

  Widget _labelledHypnogram(BuildContext c, P p, SleepData d,
      List<SleepStage?> stages, Map<String, dynamic> n, double lane,
      Map<SleepStage, String> totals, double nameW,
  ) {
    final l = AppLocalizations.of(c);
    final ink = Hypnogram.cols(p);

    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Spoken by the scrubber's own readout.
      ExcludeSemantics(
        child: SizedBox(
          width: nameW,
          child: Column(children: [
            for (final s in SleepStage.values)
              SizedBox(
                height: lane,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _laneName(l, s, stages, totals),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: _laneNameStyle.copyWith(
                        color: p.on(ink[s]!)),
                  ),
                ),
              ),
          ]),
        ),
      ),
      const SizedBox(width: S.x2),
      Expanded(child: _hypnogram(c, p, d, stages, n, lane * 4)),
    ]);
  }

  static final _laneNameStyle = F.over.copyWith(fontWeight: FontWeight.w600);

  /// A lane the night never used, and has no figure for, stays unnamed: a
  /// band that folds REM into light should not print REM at all.
  static String _laneName(AppLocalizations? l, SleepStage s,
          List<SleepStage?> stages, Map<SleepStage, String> totals) =>
      totals[s] != null || stages.contains(s) ? s.label(l) : '';

  /// The width of the widest of [ts] on one line, at the reader's text size.
  static double _widest(BuildContext c, Iterable<String> ts, TextStyle st) {
    var w = 0.0;
    for (final t in ts) {
      final tp = TextPainter(
          text: TextSpan(text: t, style: st),
          textScaler: MediaQuery.textScalerOf(c),
          textDirection: Directionality.of(c),
          maxLines: 1,
      )
        ..layout();
      w = math.max(w, tp.width);
      tp.dispose();
    }
    return w.ceilToDouble();
  }

  /// The width of the stage names beside the bars of a chart [w] wide.
  static double _laneNameWidth(BuildContext c, double w,
      List<SleepStage?> stages, Map<SleepStage, String> totals) {
    final l = AppLocalizations.of(c);
    return math.min(
        _widest(
            c,
            [for (final s in SleepStage.values) _laneName(l, s, stages, totals)],
            _laneNameStyle),
        w * _nameShare);
  }

  /// What each stage came to, as the stage list prints it: a device's own
  /// minutes, a device-staged night's exact minutes, or our estimator's range.
  /// Awake is always one figure. A stage with nothing to say is left out.
  Map<SleepStage, String> _stageTotals(Map<String, dynamic> n,
      {bool device = false,
  }) {
    if (device) {
      final m = (n['stage_min'] as Map?) ?? const {};
      final reported = vendorStagesReported(n['family'] as String?);
      String? at(String k) =>
          reported.contains(k) && m[k] is num ? hm((m[k] as num).toDouble()) : null;
      return {
        SleepStage.awake: ?at('wake'),
        SleepStage.rem: ?at('rem'),
        SleepStage.light: ?at('light'),
        SleepStage.deep: ?at('deep'),
      };
    }
    final vendor = n['sleep_source'] == 'vendor_staged';
    final r = vendor ? null : _ranges(n);
    String? exact(String k) =>
        vendor && n[k] is num ? hm((n[k] as num).toDouble()) : null;
    final awake = n['awake_min'] as num?;
    return {
      SleepStage.awake: ?(awake == null ? null : hm(awake)),
      SleepStage.rem: ?(exact('rem_min') ??
          (r != null && n['rem_min'] != null ? _rangeText(r.rem) : null)),
      SleepStage.light: ?(exact('light_min') ?? (r == null ? null : _rangeText(r.light))),
      SleepStage.deep: ?(exact('deep_min') ?? (r == null ? null : _rangeText(r.deep))),
    };
  }

  /// One stage of the night: a name and what it came to. The value is one
  /// string — the range for a staged figure, a plain duration for Awake — so
  /// the column has ONE right edge down the whole table. It is `Flexible`
  /// rather than fixed because "1h 15m–2h 30m" is twice the width the old
  /// minutes column was sized for; above the big-text threshold the row
  /// restacks rather than squeeze, exactly like [MetricRow].
  Widget _stageRow(BuildContext c, P p, (String, String, Color) s) {
    final dot = Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: s.$3, shape: BoxShape.circle),
    );
    final name = Text(s.$1, style: F.body.copyWith(color: p.ink));
    final value = Figure(s.$2,
        textAlign: TextAlign.right,
        style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600),
    );
    if (!bigText(c)) {
      return Row(children: [
        dot,
        const SizedBox(width: S.x3),
        Expanded(child: name),
        const SizedBox(width: S.x3),
        Flexible(child: _values(value)),
      ],
      );
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      dot,
      const SizedBox(width: S.x3),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          name,
          const SizedBox(height: S.x1),
          _values(Figure(s.$2, style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600,
                  ),
                ),
      ),
    ],
          ),
        ),
      ],
    );
  }

  /// SLP-13 — the stage figures as a list, for when the chart has no room for
  /// them beside the lanes. Ranges, and no share column: a percentage is
  /// computed from the exact minute count, so it would restore the precision
  /// the range exists to retire. Awake keeps a single figure, because
  /// `stageIntervals` publishes no interval for it.
  Widget _stages(
      BuildContext c, P p, Map<SleepStage, String> totals) {
    final l = AppLocalizations.of(c);
    if (totals.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: S.x3),
        child: _values(StatusCard(
          l?.sleepDetailNoStageSplitTitle ?? 'No stage split for this night',
          l?.sleepDetailNoStageSplitBody ??
              'No beat timing across the whole window.',
          icon: LucideIcons.chartNoAxesColumn,
        )),
      );
    }
    // The same figures, and the same colours, as the lanes on the chart.
    final ink = Hypnogram.cols(p);
    return Padding(
      padding: const EdgeInsets.only(top: S.x3),
      child: Column(children: [
        for (final s in const [
          SleepStage.deep,
          SleepStage.rem,
          SleepStage.light,
          SleepStage.awake,
        ])
          if (totals[s] case final v?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x2),
              child: _stageRow(c, p, (s.label(l), v, ink[s]!)),
            ),
      ]),
    );
  }

  // ── AGAINST YOUR USUAL ────────────────────────────────────────────────────

  /// The four comparisons that used to be five progress bars against invented
  /// denominators (`1 - waso/120`, `1 - sol/3600`) — numbers with no owner,
  /// which moved when nothing physiological had. Each row is now the user's own
  /// distribution: the middle half of their recent nights, and where last night
  /// landed in it.
  ///
  /// This section absorbs the separate "what was different" block a delta table
  /// would have been. Deltas and verdicts are the same comparison rendered
  /// twice; the strip IS the delta, the sentence beside it IS the verdict.
  Widget? _versusUsual(
      BuildContext c, P p, SleepData d, Map<String, dynamic> n,
  ) {
    final l = AppLocalizations.of(c);
    final rows = <Widget>[];
    VoidCallback? opens(String key) =>
        Shown.data<SleepData>(c, SleepSection.night)?.isLatestNight == true
            ? () => go(c, MetricDetail(key))
            : null;
    final have = [
      d.tstHistory.length,
      d.deepHistory.length,
      d.effHistory.length,
      d.onsetHistory.length,
    ].reduce(math.max);

    final tst = (n['duration_min'] as num?)?.toDouble();
    if (tst != null) {
      rows.add(_Compare(
        counted: have,
        label: l?.sleepDetailTimeAsleep ?? 'Time asleep',
        onTap: opens('sleep'),
        rising: Rising.good,
        value: hm(tst),
        tonight: tst,
        history: d.tstHistory,
        low: l?.sleepDetailShorterThanUsual ?? 'shorter than usual',
        high: l?.sleepDetailLongerThanUsual ?? 'longer than usual',
        dfmt: (v) => hm(v),
      ),
      );
    }

    // SLP-13 — the deep row keeps its band but stops asserting a difference off
    // a figure the chart has just published as a range. `blur` is this
    // night's own half-width in minutes: the verdict only fires when the WHOLE
    // interval sits outside the band, and it drops the magnitude, because the
    // size of a gap between one fuzzy number and a band of fuzzy numbers is the
    // most confident thing on the card and the least supported.
    final deepRange =
        n['sleep_source'] == 'vendor_staged' ? null : _ranges(n)?.deep;
    if (n['sleep_source'] == 'vendor_staged' && n['deep_min'] is num) {
      // The device's own count: no estimator interval to blur it by.
      final deep = (n['deep_min'] as num).toDouble();
      rows.add(_Compare(
        counted: have,
          label: l?.sleepDetailStageDeep ?? 'Deep sleep',
        onTap: opens('deep'),
        rising: Rising.good,
        value: hm(deep),
        tonight: deep,
        history: d.deepHistory,
        low: l?.sleepDetailLessThanUsual ?? 'less than usual',
        high: l?.sleepDetailMoreThanUsual ?? 'more than usual',
        dfmt: (v) => hm(v),
      ),
      );
    } else if (deepRange != null) {
      final deep = deepRange.pointSec / 60;
      rows.add(_Compare(
        counted: have,
        label: l?.sleepDetailStageDeep ?? 'Deep sleep',
        onTap: opens('deep'),
        rising: Rising.good,
        value: _rangeText(deepRange),
        tonight: deep,
        blur: (deepRange.hiSec - deepRange.loSec) / 120,
        history: d.deepHistory,
        low: l?.sleepDetailLessThanUsual ?? 'less than usual',
        high: l?.sleepDetailMoreThanUsual ?? 'more than usual',
        dfmt: (v) => hm(v),
      ),
      );
    }

    // REM the same way: a range for our own staging, a count for a device's.
    final remRange =
        n['sleep_source'] == 'vendor_staged' ? null : _ranges(n)?.rem;
    if (_stageTotals(n)[SleepStage.rem] case final text?) {
      rows.add(_Compare(
        counted: have,
        label: l?.sleepDetailStageRem ?? 'REM',
        rising: Rising.good,
        value: text,
        tonight: remRange == null
            ? (n['rem_min'] as num).toDouble()
            : remRange.pointSec / 60,
        blur: remRange == null
            ? 0
            : (remRange.hiSec - remRange.loSec) / 120,
        history: d.remHistory,
        low: l?.sleepDetailLessThanUsual ?? 'less than usual',
        high: l?.sleepDetailMoreThanUsual ?? 'more than usual',
        dfmt: (v) => hm(v),
      ));
    }

    final eff = (n['efficiency'] as num?)?.toDouble();
    if (eff != null) {
      rows.add(_Compare(
        counted: have,
        label: l?.wearableRowEfficiency ?? 'Sleep efficiency',
        onTap: opens('efficiency'),
        rising: Rising.good,
        value: _pct(eff * 100),
        tonight: eff * 100,
        history: d.effHistory,
        low: l?.sleepDetailLowerThanUsual ?? 'lower than usual',
        high: l?.sleepDetailHigherThanUsual ?? 'higher than usual',
      ),
      );
    }

    // Timing is measured on an axis anchored at last night's onset: every past
    // night becomes signed minutes relative to it, wrapped across midnight, so
    // 11:50 PM and 12:10 AM are twenty minutes apart rather than 23 hours. The
    // band edges are formatted back into clock times, which is the only form
    // anyone reads a bedtime in.
    final onset = (n['onset_ts'] as num?)?.round();
    if (onset != null && d.onsetHistory.isNotEmpty) {
      final rel = [for (final o in d.onsetHistory) _relMinutes(o, onset)];
      rows.add(_Compare(
        counted: have,
        label: l?.sleepDetailFellAsleep ?? 'Fell asleep',
        value: clockOfTs(onset),
        tonight: 0,
        history: rel,
        low: l?.sleepDetailEarlierThanUsual ?? 'earlier than usual',
        high: l?.sleepDetailLaterThanUsual ?? 'later than usual',
        dfmt: (v) => hm(v),
      ),
      );
    }

    if (rows.isEmpty) return null;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      RowGroup(rows),
      Padding(
        padding: const EdgeInsets.fromLTRB(S.x1, S.x2, S.x1, 0),
        child: Text(
            // Too few nights: the count, which says the comparison is coming
            // and when.
            have < _minNights
                ? l?.sleepDetailNightsSoFar(have, _minNights) ??
                    '$have of $_minNights nights so far'
                : l?.sleepDetailBarExplainNights(have) ??
                    'The bar is the middle half of your last $have nights.',
            style: F.cap.copyWith(color: p.ink3)),
      ),
    ]);
  }

  /// Signed minutes from [ref] to [t], as times of day, wrapped to ±12 h.
  static double _relMinutes(int t, int ref) {
    final a = DateTime.fromMillisecondsSinceEpoch(t * 1000);
    final b = DateTime.fromMillisecondsSinceEpoch(ref * 1000);
    var diff = (a.hour * 60 + a.minute) - (b.hour * 60 + b.minute);
    if (diff > 720) diff -= 1440;
    if (diff < -720) diff += 1440;
    return diff.toDouble();
  }

  // ── UNUSUAL ───────────────────────────────────────────────────────────────

  /// Only what genuinely stands out, and only against this user's own record.
  ///
  /// An extreme is a FACT — "the shortest night in your last 28" needs no
  /// threshold, no population norm and no model. Everything softer than an
  /// extreme is already visible one section up, where it belongs. When nothing
  /// qualifies, that is the answer and it is shown.
  Widget? _unusual(BuildContext c, P p, SleepData d, Map<String, dynamic> n) {
    final l = AppLocalizations.of(c);
    final items = <Widget>[];

    // How long the night was against other nights is the first row of
    // "Against your usual", so it is not a card here too.

    // Detection against the user's own resting baseline, never a diagnosis: a
    // sleeping heart rate this far above baseline is the signal the illness
    // watch is built on, and it is worth saying on the night it happens.
    // ONE CARD ABOUT THE NIGHT'S AUTONOMIC STATE, EVER.
    //
    // When the rough-night card is up it says everything this one says and
    // more, off a strictly harder gate: `elevated` is a flat baseline + 4 bpm
    // on one channel, the rough card needs two of four channels past their own
    // minimal detectable change on this person's scale. Showing both puts two
    // cards on one observation and the reader cannot tell they are one.
    final rough = Shown.data<RoughNight>(c, SleepSection.observation);
    if (rough != null) {
      items.add(RoughNightCard(
        // Another night is another card: nothing picked or saving carries over.
        key: ValueKey(rough.day),
        night: rough,
        onDismiss: _model.dismissObservation,
      ),
      );
    }

    final noc = n['nocturnal'];
    final vsBase = noc is Map ? noc['vs_baseline_bpm'] as num? : null;
    // Closing or answering the rough card must not bring this one up instead.
    final dismissed = Prefs.getString(kRoughNightDismissed, '') == d.day;
    if (rough == null &&
        !dismissed &&
        noc is Map &&
        noc['elevated'] == true &&
        vsBase != null) {
      items.add(InsightCard(
        l?.sleepDetailSleepingHrHighTitle ?? 'Sleeping heart rate ran high',
        l?.sleepDetailSleepingHrHighBody(displayFixed(vsBase, 1)) ??
            '${displayFixed(vsBase, 1)} bpm above your usual. Common after alcohol, a late meal, a hard session or an infection starting. A measurement, not a diagnosis.',
        icon: LucideIcons.heartPulse,
        color: C.orange,
      ),
      );
    }

    if (items.isEmpty) {
      // Nothing to say, so no section: a heading and a card for "nothing"
      // is a line to read that asks for nothing.
      return null;
    }

    return Column(children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const SizedBox(height: S.x3),
        items[i],
      ],
    ],
    );
  }

  // ── OVERNIGHT SIGNALS ─────────────────────────────────────────────────────

  Widget _overnight(BuildContext c, P p, SleepData d) {
    final loc = AppLocalizations.of(c);
    /// One lane as `(timestamp, value)`. The timestamp is the point — the
    /// signals arrive on different cadences.
    List<(int, double)> stamped(String key) {
      final l = d.timeline[key];
      if (l is! List) return const [];
      return [
        for (final e in l)
          if (e is Map && e['v'] is num && e['t'] is num)
            ((e['t'] as num).round(), (e['v'] as num).toDouble()),
      ];
    }

    final n = d.night;
    final hr = stamped('hr'),
        hrv = stamped('hrv'),
        resp = stamped('resp'),
        temp = stamped('skin_temp');
    final all = [...hr, ...hrv, ...resp, ...temp];

    // The night's own nocturnal summary — measured, and until now shown
    // nowhere on the screen that owns it.
    final noc = d.night['nocturnal'];
    final respV = (d.night['resp'] is Map)
        ? (d.night['resp'] as Map)['value'] as num?
        : null;
    // Three, not four: `InlineMetrics` divides the card evenly, and a fourth
    // column truncates "14.2 br/min" to "14.2 br/…" at 390 pt. The nocturnal
    // dip was the fourth and is the one number here that is a ratio of two
    // others rather than a reading of its own.
    final summary = <(String, String, Color)>[
      if (noc is Map && noc['sleeping_hr_avg'] != null)
        (loc?.sleepDetailSleepingHr ?? 'Sleeping HR',
            sleepReadingText(loc, noc['sleeping_hr_avg'] as num, 0, 'bpm'),
            C.red,
        ),
      if (noc is Map && noc['sleeping_hr_min'] != null)
        (loc?.sleepDetailLowest ?? 'Lowest',
            sleepReadingText(loc, noc['sleeping_hr_min'] as num, 0, 'bpm'),
            C.blue,
        ),
      if (respV != null)
        (loc?.sleepDetailBreathingCaps ?? 'Breathing',
            sleepReadingText(loc, respV, 1, 'br/min'), C.teal,
        ),
    ];

    if (all.isEmpty) {
      return summary.isEmpty
          ? _noOvernightLines(c)
          : Surface(child: InlineMetrics(summary),
            );
    }

    // ONE grid for all lanes. `NightStack` reads index as instant, so lanes of
    // different lengths spread across the same width put different times under
    // one vertical slice — which is the entire premise of a stacked night view.
    // The window is the night the axis labels name, and the column count is the
    // densest lane, capped: past ~a column per pixel the extra buckets only add
    // holes.
    var t0 = (n['onset_ts'] as num?)?.round() ??
        all.map((e) => e.$1).reduce((a, b) => a < b ? a : b);
    var t1 = (n['wake_ts'] as num?)?.round() ??
        all.map((e) => e.$1).reduce((a, b) => a > b ? a : b);
    if (t1 <= t0) {
      t0 = all.map((e) => e.$1).reduce((a, b) => a < b ? a : b);
      t1 = all.map((e) => e.$1).reduce((a, b) => a > b ? a : b);
    }
    // The bucket width is set by the SPARSEST lane, not the densest.
    //
    // Heart rate is stored per minute and breathing and skin temperature per
    // five, so a grid sized to heart rate leaves four empty buckets between
    // every breathing sample — and an empty bucket is a HOLE, which the painter
    // correctly draws as a break. The breathing lane was therefore drawn as a
    // dotted line on every night the app has ever rendered, describing a sensor
    // dropout that never happened. Sizing the grid to the slowest lane makes
    // every lane continuous and costs the fast lane nothing a 330 pt chart
    // could have shown anyway. Lanes with almost nothing in them are excluded
    // from the vote (they really are sparse) and the floor keeps a stray short
    // lane from coarsening the whole night.
    //
    // The vote counts points INSIDE the window, not stored points. These lanes
    // are ALL-DAY curves — `hr_curve` at one a minute, `resp_day`/
    // `skin_temp_day` at one per five — so voting on their total length picked
    // ~385 columns from the 24 h heart-rate lane and left the 5-min lanes with
    // a hole in three buckets out of four, on every normal night.
    int inWindow(List<(int, double)> l) {
      var n = 0;
      for (final (t, _) in l) {
        if (t >= t0 && t <= t1) n++;
      }
      return n;
    }

    final lens = [
      for (final l in [hr, hrv, resp, temp])
        if (inWindow(l) >= 8) inWindow(l),
    ];
    // The floor is the admission threshold, not 60: a lane admitted with 48
    // in-window samples was still stretched over 60 buckets and drawn broken.
    final cols = t1 <= t0
        ? 0
        : lens.isEmpty
            ? 2
            : lens.reduce(math.min).clamp(8, 480);

    /// Bucket mean per column; null where the lane has nothing in that
    /// bucket. A null is a HOLE — the painter breaks the line rather than
    /// drawing across a gap the data never covered.
    List<double?> grid(List<(int, double)> v) {
      final sum = List<double>.filled(cols, 0), cnt = List<int>.filled(cols, 0);
      for (final (t, x) in v) {
        if (t < t0 || t > t1) continue;
        final i = (((t - t0) / (t1 - t0)) * (cols - 1)).round().clamp(0, cols - 1,
        );
        sum[i] += x;
        cnt[i]++;
      }
      return [
        for (var i = 0; i < cols; i++)
          cnt[i] == 0 ? null : sum[i] / cnt[i],
      ];
    }

    final series = <List<double?>>[], colors = <Color>[];
    final legend = <(String, Color)>[];
    final axes = <AxisSpec?>[];
    final units = <String>[];

    // Each lane keeps its own scale — they are different quantities — but the
    // scale is PINNED to the night's own range and its unit is named. Three
    // unlabelled lines on three invisible axes was the least readable chart
    // in the app.
    void lane(List<(int, double)> raw, String label, String unit, Color col,
        {String Function(double) format = axisInt, bool range = true,
    }) {
      if (raw.isEmpty || cols == 0) return;
      final g = grid(raw);
      final present = <double>[for (final v in g) ?v];
      if (present.length < 2) return;
      series.add(g);
      colors.add(col);
      // The night's own low and high, in numbers. A lane is auto-fitted to
      // its night, so without them a 52–55 bpm night and a 48–80 one drew
      // the same height of wiggle and nothing on the card told them apart.
      var lo = present.first, hi = present.first;
      for (final v in present) {
        if (v < lo) lo = v;
        if (v > hi) hi = v;
      }
      legend.add((
          range
              ? '$label ${format(lo)}–${format(hi)} ${uiText(c, unit)}'
              : '$label (${uiText(c, unit)})',
          col,
      ));
      axes.add(AxisSpec.of(present, ticks: 2, format: format));
      units.add(unit);
    }

    // Solved against the card, like every other mark: raw pigment measures
    // 1.7-2.5:1 on white and a lane's colour is what tells you which signal
    // you are looking at.
    lane(hr, loc?.sleepDetailHeartRate ?? 'Heart rate', 'bpm', p.on(C.red));
    lane(hrv, loc?.sleepDetailHrv ?? 'HRV', 'ms', p.on(C.green));
    lane(resp, loc?.sleepDetailBreathing ?? 'Breathing', 'br/min', p.on(C.teal),
    );
    // Skin temperature is ADC-relative — a deviation, never a °C. The unit
    // says so rather than implying a thermometer. No low–high: sensor counts
    // like "-206.6–68.2" read as impossible temperatures.
    lane(temp, loc?.sleepDetailSkinTemp ?? 'Skin temp', 'rel', p.on(C.orange),
        format: axisFixed, range: false,
    );

    if (series.isEmpty) {
      return summary.isEmpty
          ? _noOvernightLines(c)
          : Surface(child: InlineMetrics(summary),
            );
    }
    final linked = n['onset_ts'] is num &&
        n['wake_ts'] is num &&
        t0 == (n['onset_ts'] as num).round() &&
        t1 == (n['wake_ts'] as num).round();
    return Surface(
      child: Column(children: [
        if (summary.isNotEmpty) ...[
          InlineMetrics(summary),
          const SizedBox(height: S.x5),
        ],
        ChartFrame(
          section: SleepSection.signals,
          title: loc?.sleepDetailThroughTheNight ?? 'Through the night',
          unit: units.map((u) => uiText(c, u)).join(' · '),
          height: 44.0 * series.length + 20,
          xLabels: [
            clockOfTs(n['onset_ts'] as num?),
            clockOfTs(n['wake_ts'] as num?),
          ],
          legend: legend,
          // No footnote. The legend already names each lane and its unit, and
          // the lanes are visibly separate — a paragraph explaining that they
          // are separate was describing the picture instead of letting it work.
          // The hypnogram's cursor, on the same onset→wake clock: scrub
          // either chart and both show the same instant, with the readout
          // under each. Only when the night has both ends, which is what
          // makes the two time bases one.
          child: linked
              ? ValueListenableBuilder<int?>(
valueListenable: _scrubT,
builder: (c, _, _) => Scrubber(
                  value: _fracIn(_scrubT.value, (t0, t1)),
                  onChanged: (v) => _scrubT.value = _instantAt(v, (t0, t1)),
                  label: loc?.sleepDetailThroughTheNight ?? 'Through the night',
                  describe: (v) {
                    final t = _instantAt(v, (t0, t1));
                    final (known, stage) = SleepData.stageAt(n, t);
                    return _scrubSays(
                        c, p, d, _scrubBase(c, clockOfTs(t), known, stage), t,
                      );
                  },
                  child: CustomPaint(
                      size: Size.infinite,
                      painter: NightStack(series, colors,
                          axes: axes,
                          selectedX: _fracIn(_scrubT.value, (t0, t1)),
                          cursor: p.ink,
                      ),
                    ),
                ),
)
              : CustomPaint(
                  size: Size.infinite,
                  painter: NightStack(series, colors, axes: axes),
                  ),
        ),
        if (linked)
          ValueListenableBuilder<int?>(
            valueListenable: _scrubT,
            builder: (c, _, _) => _scrubPanel(c, p, d, n),
          ),
      ],
      ),
    );
  }

  // ── TONIGHT ───────────────────────────────────────────────────────────────

  /// What to do before the next night: the target bedtime and the alarm.
  /// Vitals only has no need or target to show, so there it is the alarm, and
  /// nothing without a band.
  Widget _tonight(BuildContext c, P p, SleepData? d) {
    final l = AppLocalizations.of(c);
    final alarm = alarmArmOfContext(c);
    final paired = alarm != null && c.select<AppState, bool>((a) => a.isPaired);
    final target = VitalsOnlyMode.instance.on ||
            (d == null && Shown.failed(c, SleepSection.history)) ||
            // Neither figure: the sleep plan below says why, once.
            (d != null && d.need.isEmpty && d.bedtime.isEmpty)
        ? null
        : Slow(
            section: SleepSection.history,
            // The rows below keep their place while the plan is read.
            memoryId: 'sleep-tonight',
            child: d == null
                ? const Text('—')
                : _target(c, d),
          );
    if (target == null && !paired) return const SizedBox.shrink();
    return Section(
      l?.sleepDetailTonightSection ?? 'Tonight',
      Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x1),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ?target,
          // The alarm buzzes the band; without one it has nothing to arm.
          if (paired) ...[
            if (target != null) Divider(color: p.line, height: 1),
            Fast(child: alarmDoor(c, alarm.$1, alarm.$2, inCard: true)),
          ],
        ]),
      ),
    );
  }

  Widget _target(BuildContext c, SleepData d) {
    final l = AppLocalizations.of(c);
    final need = d.need.value, bed = d.bedtime.value, debt = d.debt.value;
    final down = debt != null && debt >= 1
        ? l?.sleepDetailYouAreDown(hm(debt)) ?? 'you are ${hm(debt)} down'
        : '';
    return Column(children: [
      if (bed != null)
        PlanRow(LucideIcons.bedDouble, C.blue, l?.planBedBy ?? 'Bed by',
            clock(bed)),
      if (bed != null && need != null)
        Divider(color: P.of(c).line, height: 1),
      if (need != null)
        PlanRow(LucideIcons.moon, C.blue, l?.planSleepNeed ?? 'Sleep need',
            hm(need),
            sub: down.isEmpty ? '' : _capitalise(down)),
    ]);
  }
}

// ── the comparison row ──────────────────────────────────────────────────────

/// One figure of the night on the user's own recent nights.
class _Compare extends StatelessWidget {
  final String label, value, low, high;
  final double tonight;
  final List<double> history;
  final Rising rising;

  /// Opens the figure's own history. Null on a past night: that page is about
  /// the days up to now.
  final VoidCallback? onTap;

  /// How far [tonight] could be wrong on this row's own axis, in the same
  /// units. Zero for a measured quantity. Non-zero on a row whose value is an
  /// ESTIMATE with a published interval (SLP-13): it is only called outside the
  /// range when the whole interval is, and the words then state the direction
  /// without a size, because the size would be a difference of two things
  /// neither of which is a count.
  final double blur;

  /// Renders the SIZE of a difference on this row's axis. Null says only the
  /// direction: points of a percentage read as noise.
  final String Function(double)? dfmt;

  /// The nights the line under the card already names; a row over a different
  /// number of nights says its own.
  final int counted;

  const _Compare({
    required this.label,
    required this.value,
    required this.tonight,
    this.blur = 0,
    this.rising = Rising.neither,
    this.onTap,
    required this.history,
    required this.low,
    required this.high,
    this.dfmt,
    required this.counted,
  });

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final band = _band(history);
    // The value is real, the comparison is not available yet: say which is
    // which rather than dropping the row or drawing an empty range.
    if (band == null) {
      return MetricRow(label, value,
          onTap: onTap,
          // The line under the card already counts the nights.
          sub: counted < _minNights ? '' : l?.sleepDetailNoPersonalRangeYet(history.length, _minNights) ??
              'No personal range yet — ${history.length} of $_minNights nights.');
    }
    final side = tonight + blur < band.lo
        ? Side.below
        : tonight - blur > band.hi
            ? Side.above
            : Side.inside;
    final words = side == Side.below ? low : high;
    return MetricRow(label, value,
        onTap: onTap,
        // A few nights fewer is the same usual; far fewer is said.
        sub: band.n * 4 >= counted * 3
            ? ''
            : l?.sleepDetailBarExplainNights(band.n) ??
                'The bar is the middle half of your last ${band.n} nights.',
        usual: UsualMark(tonight, UsualRange(band.lo, band.hi, centre: band.mid),
            rising: rising,
            called: side,
            word: side == Side.inside
                ? null
                : blur > 0 || dfmt == null
                    ? _capitalise(words)
                    : '${dfmt!((tonight - band.mid).abs())} $words'));
  }
}

/// When tonight matters more than last night: the Sleep screen leads with it.
bool isEvening(DateTime now) => now.hour >= 19 || now.hour < 4;
