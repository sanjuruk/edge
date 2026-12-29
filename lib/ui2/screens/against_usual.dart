import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../../models/metric.dart';
import '../../state/units_controller.dart';
import '../ui2.dart';
import 'health_screen.dart' show skinTempText;
import 'home_screen.dart' show HomeData;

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

/// Health's opening line: how many of last night's vitals sit in the user's own
/// range. The rows under it show which ones do not. Nothing when no vital has a
/// range yet.
class UsualSummary extends StatelessWidget {
  final List<Vital> vitals;

  /// The night the readings are from, when it is not last night.
  final String? night;
  const UsualSummary(this.vitals, {super.key, this.night});

  @override
  Widget build(BuildContext c) {
    if (vitals.isEmpty) return const SizedBox.shrink();
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final n = vitals.where((v) => v.mark.side == Side.inside).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(S.x1, 0, S.x1, S.x3),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            l?.healthWithinUsual(n, vitals.length) ??
                '$n of ${vitals.length} vitals within your usual',
            style: F.head.copyWith(color: p.ink)),
        if (night case final night?) ...[
          const SizedBox(height: S.x1),
          Text(night, style: F.cap.copyWith(color: p.ink3)),
        ],
      ]),
    );
  }
}
