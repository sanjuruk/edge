// Today's insights: what moved over the last days, and one thing to do.
// The finding is `ai/insights.dart`; this file only words it and opens the
// numbers behind it.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../ai/insights.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../profile/profile.dart' show SetRow;
import '../ui2.dart';
import 'against_usual.dart';
import 'circadian_detail.dart';
import 'home_screen.dart';
import 'metric_detail.dart';

/// What [d] is worth saying today, at most two lines.
///
/// The rows under it draw last night against the usual range, so a vital that
/// sits inside its range there is not called out here; [watching] is the
/// illness watch, which already speaks for the body.
List<Insight> homeInsights(HomeData d,
    {required String today,
    required int hour,
    bool watching = false,
    bool scores = true,
    AppLocalizations? l}) {
  if (d.sleepProvisional ||
      d.recoveryState == 'night_in_progress' ||
      d.recoveryState == 'provisional') {
    return const [];
  }
  bool inside(String key) => overnightAgainstUsual(d, l)
      .any((v) => v.key == key && v.mark.side == Side.inside);
  return findInsights(
    d.insightDays,
    today: today,
    recoveryTier: !scores || d.readiness.value == null
        ? null
        : readinessBand(d.readiness.value).tier,
    evening: hour >= 18 || hour < 4,
    scores: scores,
    quiet: {
      if (watching || inside('resting_hr')) InsightKind.restingHrUp,
      if (watching || inside('hrv')) InsightKind.hrvDown,
      if (watching || inside('resp_rate')) InsightKind.breathingUp,
      if (watching) ...[InsightKind.restingHrDown, InsightKind.hrvUp],
      // No walk for a body that may be getting sick, or on a day that already
      // has its steps.
      if (watching || _stepsMet(d)) InsightKind.stepsDown,
    },
  ).take(2).toList();
}

bool _stepsMet(HomeData d) =>
    d.stepGoal > 0 && (d.steps.value ?? 0) >= d.stepGoal;

class InsightRows extends StatelessWidget {
  final List<Insight> insights;

  /// The plan's bedtime, in minutes of the day.
  final num? bedtime;
  const InsightRows(this.insights, {super.key, this.bedtime});

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    return RowGroup([
      for (final i in insights)
        SetRow(
          _icon(i.kind),
          insightText(i, l),
          sub: switch (i.advice) {
            final a? => adviceText(a, l, bedtime: bedtime),
            null => '',
          },
          onTap: () => go(c, _numbers(i.kind)),
        ),
    ]);
  }
}

IconData _icon(InsightKind k) => switch (k) {
      InsightKind.restingHrUp || InsightKind.restingHrDown => LucideIcons.heart,
      InsightKind.hrvDown || InsightKind.hrvUp => LucideIcons.activity,
      InsightKind.breathingUp => LucideIcons.wind,
      InsightKind.sleepShort => LucideIcons.bedDouble,
      InsightKind.sleepLate => LucideIcons.moon,
      InsightKind.strainUp => LucideIcons.zap,
      InsightKind.stepsDown => LucideIcons.footprints,
    };

Widget _numbers(InsightKind k) => switch (k) {
      InsightKind.restingHrUp ||
      InsightKind.restingHrDown =>
        const MetricDetail('resting_hr'),
      InsightKind.hrvDown || InsightKind.hrvUp => const MetricDetail('hrv'),
      InsightKind.breathingUp => const MetricDetail('resp_rate'),
      InsightKind.sleepShort => const MetricDetail('sleep'),
      InsightKind.sleepLate => const CircadianDetail(),
      InsightKind.strainUp => const MetricDetail('strain'),
      InsightKind.stepsDown => const MetricDetail('steps'),
    };

String insightText(Insight i, AppLocalizations? l) {
  final n = i.days;
  final whole = i.change.round();
  final one = displayFixed(i.change, 1);
  return switch (i.kind) {
    InsightKind.restingHrUp => l?.insightRestingHrUp(whole, n) ??
        'Resting HR up $whole bpm for $n nights',
    InsightKind.restingHrDown => l?.insightRestingHrDown(whole, n) ??
        'Resting HR down $whole bpm for $n nights',
    InsightKind.hrvDown =>
      l?.insightHrvDown(whole, n) ?? 'HRV down $whole ms for $n nights',
    InsightKind.hrvUp =>
      l?.insightHrvUp(whole, n) ?? 'HRV up $whole ms for $n nights',
    InsightKind.breathingUp => l?.insightBreathingUp(one, n) ??
        'Breathing rate up $one a minute for $n nights',
    InsightKind.sleepShort => l?.insightSleepShort(hm(whole), n) ??
        'Sleeping ${hm(whole)} less for $n nights',
    InsightKind.sleepLate => l?.insightSleepLate(hm(whole), n) ??
        'Falling asleep ${hm(whole)} later for $n nights',
    InsightKind.strainUp =>
      l?.insightStrainUp(one, n) ?? 'Strain up $one for $n days',
    InsightKind.stepsDown => l?.insightStepsDown(thousands(whole), n) ??
        '${thousands(whole)} fewer steps a day for $n days',
  };
}

String adviceText(InsightAdvice a, AppLocalizations? l, {num? bedtime}) =>
    switch (a) {
      InsightAdvice.easyToday => l?.insightEasyToday ?? 'Keep today easy',
      InsightAdvice.easierSoon =>
        l?.insightEasierSoon ?? 'Plan an easier day next',
      InsightAdvice.bed => bedtime == null
          ? l?.insightBedEarlier ?? 'Go to bed a little earlier tonight'
          : l?.insightBedBy(clock(bedtime)) ??
              'Be in bed by ${clock(bedtime)}',
      InsightAdvice.walk => l?.insightWalk ?? 'Add a short walk today',
      InsightAdvice.keepGoing => l?.insightKeepGoing ?? 'Keep your routine',
      InsightAdvice.watch =>
        l?.insightWatch ?? 'See if it settles over the next nights',
    };
