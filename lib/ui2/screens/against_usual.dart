import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../../models/metric.dart';
import '../../state/units_controller.dart';
import '../ui2.dart';
import 'health_screen.dart' show skinTempText;
import 'home_screen.dart' show HomeData, hm, readinessBand;

/// One overnight vital set against its stored usual range.
typedef Vital = ({
  String key,
  String label,
  String value,
  String unit,
  UsualMark mark,
});

/// Last night's vitals that have both a settled reading and a usual range.
///
/// Every range is the pipeline's own (the day bundle's `baselines` block), so
/// this never disagrees with Health or the rings. A vital still settling is
/// left out: "above your usual" about a number that can move is not news.
List<Vital> overnightAgainstUsual(HomeData d,
        [AppLocalizations? l, UnitsController? units]) =>
    vitalsAgainstUsual(
      l,
      baselines: d.baselines,
      rhr: d.rhrProvisional ? Metric.empty : d.rhr,
      hrv: d.hrvProvisional ? Metric.empty : d.hrv,
      resp: d.respProvisional ? Metric.empty : d.resp,
      skinTemp: d.skinTempProvisional ? null : d.skinTemp,
      units: units,
    );

/// The same comparison from the readings themselves, for Health.
List<Vital> vitalsAgainstUsual(
  AppLocalizations? l, {
  required Map<String, dynamic>? baselines,
  required Metric rhr,
  required Metric hrv,
  required Metric resp,
  Map<String, dynamic>? skinTemp,
  UnitsController? units,
}) {
  Vital? of(String key, String block, String label, Metric m, String unit,
      int decimals, Rising rising) {
    final v = m.value;
    final range = UsualRange.fromBaseline(baselines?[block]);
    if (v == null || range == null) return null;
    return (
      key: key,
      label: label,
      value: displayFixed(v.toDouble(), decimals),
      unit: unit,
      mark: UsualMark(v.toDouble(), range, rising: rising),
    );
  }

  final temp = skinTempText(skinTemp, units: units, l: l);
  final tempMark = skinTempMark(skinTemp, baselines);
  return [
    ?of('hrv', 'hrv', l?.homeDriverHrv ?? 'HRV', hrv, 'ms', 0, Rising.good),
    ?of('resting_hr', 'resting_hr', l?.homeDriverRhr ?? 'Resting heart rate',
        rhr, 'bpm', 0, Rising.bad),
    ?of('resp_rate', 'resp', l?.healthRowRespRate ?? 'Respiratory rate', resp,
        'br/min', 1, Rising.neither),
    if (temp != null && tempMark != null)
      (
        key: 'skin_temp',
        label: l?.healthRowSkinTemp ?? 'Skin temperature',
        value: temp.value,
        unit: temp.unit,
        mark: tempMark,
      ),
  ];
}

/// Skin temperature is stored as a deviation already, so its range is the
/// deviation the pipeline calls normal (one either way). Null until as many
/// nights are banked as every other range asks for.
UsualMark? skinTempMark(
    Map<String, dynamic>? skinTemp, Map<String, dynamic>? baselines) {
  final z = skinTemp?['value'];
  if (z is! num ||
      skinTemp?['provisional'] == true ||
      UsualRange.fromBaseline(baselines?['skin_temp']) == null) {
    return null;
  }
  return UsualMark(z.toDouble(), const UsualRange(-1, 1));
}

/// Last night's vitals, each on its own usual range. All of them, every day:
/// the list stays where it is and only the dots move.
class AgainstUsualCard extends StatelessWidget {
  final List<Vital> vitals;
  final ValueChanged<String>? onOpen;
  const AgainstUsualCard(this.vitals, {super.key, this.onOpen});

  @override
  Widget build(BuildContext c) => vitals.isEmpty
      ? const SizedBox.shrink()
      : RowGroup([
          for (final v in vitals)
            MetricRow(v.label, v.value,
                unit: v.unit,
                usual: v.mark,
                onTap: onOpen == null ? null : () => onOpen!(v.key)),
        ]);
}

/// What the readings say together: the one that left its range by name, or
/// that none did. With several out it counts, and the rows name them.
///
/// Null while the illness watch is showing ([watching]) and none left its
/// range: the watch adds up recent nights, so "all normal" beside it would
/// read as the opposite answer.
({String title, bool rest})? usualHeadline(
    AppLocalizations? l, List<Vital> vitals, {bool watching = false}) {
  final out = vitals.where((v) => v.mark.side != Side.inside).toList();
  if (out.length > 1) {
    final n = vitals.length - out.length;
    return (
      title: l?.healthWithinUsual(n, vitals.length) ??
          '$n of ${vitals.length} within your usual',
      rest: false,
    );
  }
  if (out.isEmpty && watching) return null;
  return out.isEmpty
      ? (
          title: l?.usualAllYours ?? 'Your vitals are where they normally sit',
          rest: false,
        )
      : (title: usualPhrase(l, out.single), rest: vitals.length > 1 && !watching);
}

/// "HRV is above your usual", for a reading outside its range.
String usualPhrase(AppLocalizations? l, Vital v) => v.mark.side == Side.above
    ? l?.usualAboveYours(v.label) ?? '${v.label} is above your usual'
    : l?.usualBelowYours(v.label) ?? '${v.label} is below your usual';

/// The line under Today's verdict, longest first: the reading that moved and
/// the night it followed, then the reading alone. Empty when no vital has a
/// usual range yet.
///
/// Only a reading that points the way the verdict does is given as its reason:
/// "Take it easy" is not because HRV is up. With none, the night stands alone.
/// On a [past] day too: "Your vitals are" would speak of now.
List<String> verdictReasons(
    AppLocalizations? l, HomeData d, List<Vital> vitals,
    {bool watching = false, bool past = false}) {
  if (vitals.isEmpty) return const [];
  final slept = d.sleepProvisional ? null : d.sleepMin.value;
  final easy = readinessBand(d.readiness.value).tier < 2;
  final out = vitals.where((v) => v.mark.side != Side.inside).toList();
  final moved = out.where((v) => v.mark.good == !easy).firstOrNull ??
      out.where((v) => v.mark.good == null).firstOrNull;
  final line = moved != null
      ? usualPhrase(l, moved)
      : out.isEmpty && !easy && !watching && !past
          ? l?.usualAllYours ?? 'Your vitals are where they normally sit'
          : null;
  if (line == null) {
    return [
      if (slept != null)
        l?.homeWhySleptOnly(hm(slept)) ?? 'After ${hm(slept)} of sleep.',
    ];
  }
  return [
    if (slept != null)
      l?.homeWhyAfterSleep(line, hm(slept)) ??
          '$line, after ${hm(slept)} of sleep.',
    line,
  ];
}

/// Health's opening card: [usualHeadline] over the rows it sums up. Without a
/// headline (no vital has a range yet) only [night] is left, if there is one.
class UsualSummary extends StatelessWidget {
  final List<Vital> vitals;

  /// The night the readings are from, when it is not last night.
  final String? night;

  /// The illness watch is on the same page.
  final bool watching;
  const UsualSummary(this.vitals,
      {super.key, this.night, this.watching = false});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final said = vitals.isEmpty
        ? null
        : usualHeadline(l, vitals, watching: watching);
    if (said == null) {
      // The rows below leave their night to this card, so it is still named.
      return night == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: S.x2),
              child: Text(night!, style: F.cap.copyWith(color: p.ink3)),
            );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: S.x3),
      child: Surface(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(said.title, style: F.t2.copyWith(color: p.ink)),
          if (said.rest)
            Text(
                l?.usualRestNormal ??
                    'Everything else is where it normally sits.',
                style: F.body.copyWith(color: p.ink2)),
          if (night case final night?)
            Text(night, style: F.cap.copyWith(color: p.ink3)),
        ]),
      ),
    );
  }
}
