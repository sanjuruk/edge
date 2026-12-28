import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../../models/metric.dart';
import '../profile/profile.dart' show SetRow;
import '../ui2.dart';
import 'home_screen.dart' show HomeData;

/// One overnight vital set against its stored usual range.
typedef Moved = ({
  String key,
  IconData icon,
  Color color,
  String label,
  String value,
  String unit,
  Side side,
  String lo,
  String hi,
});

/// Last night's vitals that have both a settled reading and a usual range.
///
/// Every range is the pipeline's own (the day bundle's `baselines` block), so
/// this never disagrees with Health or the rings. A vital still settling is
/// left out: "above your usual" about a number that can move is not news.
List<Moved> overnightAgainstUsual(HomeData d, [AppLocalizations? l]) {
  Moved? of(String key, String block, IconData icon, Color color, String label,
      Metric m, String unit, int decimals, bool provisional) {
    final v = m.value;
    final range = UsualRange.fromBaseline(d.baselines?[block]);
    if (v == null || range == null || provisional) return null;
    String text(double n) => displayFixed(n, decimals);
    return (
      key: key,
      icon: icon,
      color: color,
      label: label,
      value: text(v.toDouble()),
      unit: unit,
      side: range.side(v.toDouble()),
      lo: text(range.lo),
      hi: text(range.hi),
    );
  }

  return [
    ?of('resting_hr', 'resting_hr', LucideIcons.heart, C.red,
        l?.homeDriverRhr ?? 'Resting heart rate', d.rhr, 'bpm', 0,
        d.rhrProvisional),
    ?of('hrv', 'hrv', LucideIcons.activity, C.green, l?.homeDriverHrv ?? 'HRV',
        d.hrv, 'ms', 0, d.hrvProvisional),
    ?of('resp_rate', 'resp', LucideIcons.wind, C.teal,
        l?.homeDriverResp ?? 'Breathing rate', d.resp, 'br/min', 1,
        d.respProvisional),
  ];
}

/// Only what left its usual range, or one line saying nothing did.
class WhatMovedCard extends StatelessWidget {
  final List<Moved> vitals;
  final ValueChanged<String>? onOpen;
  const WhatMovedCard(this.vitals, {super.key, this.onOpen});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final out = [
      for (final m in vitals)
        if (m.side != Side.inside) m,
    ];
    if (vitals.isEmpty) return const SizedBox.shrink();
    if (out.isEmpty) {
      return Surface(
        child: Row(children: [
          Icon(LucideIcons.circleCheck, size: 18, color: p.on(C.green)),
          const SizedBox(width: S.x3),
          Expanded(
            child: Text(
                l?.homeNothingMoved ?? 'Overnight vitals in your usual range',
                style: F.body.copyWith(color: p.ink)),
          ),
        ]),
      );
    }
    return Surface(
      pad: const EdgeInsets.fromLTRB(S.x4, S.x3, S.x4, S.x1),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          header: true,
          child: Text(l?.homeWhatMoved ?? 'What moved',
              style: F.head.copyWith(color: p.ink)),
        ),
        for (final (i, m) in out.indexed) ...[
          if (i > 0) Divider(color: p.line, height: 1),
          SetRow(m.icon, m.color, '${m.label} · ${m.value} ${m.unit}',
              sub: '${usualWord(l, m.side)} · '
                  '${usualRangeText(l, m.lo, m.hi, '')}',
              onTap: onOpen == null ? null : () => onOpen!(m.key)),
        ],
      ]),
    );
  }
}
