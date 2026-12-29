import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/decimal_text.dart';
import '../../models/metric.dart';
import '../profile/profile.dart' show SetRow;
import '../ui2.dart';
import 'home_screen.dart' show ChartPoint, HomeData, denseDays;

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
  UsualRange range,
});

/// Last night's vitals that have both a settled reading and a usual range.
///
/// Every range is the pipeline's own (the day bundle's `baselines` block), so
/// this never disagrees with Health or the rings. A vital still settling is
/// left out: "above your usual" about a number that can move is not news.
List<Moved> overnightAgainstUsual(HomeData d, [AppLocalizations? l]) =>
    vitalsAgainstUsual(
      l,
      baselines: d.baselines,
      rhr: d.rhrProvisional ? Metric.empty : d.rhr,
      hrv: d.hrvProvisional ? Metric.empty : d.hrv,
      resp: d.respProvisional ? Metric.empty : d.resp,
    );

/// The same comparison from the readings themselves, for Health.
List<Moved> vitalsAgainstUsual(
  AppLocalizations? l, {
  required Map<String, dynamic>? baselines,
  required Metric rhr,
  required Metric hrv,
  required Metric resp,
}) {
  Moved? of(String key, String block, IconData icon, Color color, String label,
      Metric m, String unit, int decimals) {
    final v = m.value;
    final range = UsualRange.fromBaseline(baselines?[block]);
    if (v == null || range == null) return null;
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
      range: range,
    );
  }

  return [
    ?of('resting_hr', 'resting_hr', LucideIcons.heart, C.red,
        l?.homeDriverRhr ?? 'Resting heart rate', rhr, 'bpm', 0),
    ?of('hrv', 'hrv', LucideIcons.activity, C.green, l?.homeDriverHrv ?? 'HRV',
        hrv, 'ms', 0),
    ?of('resp_rate', 'resp', LucideIcons.wind, C.teal,
        l?.homeDriverResp ?? 'Breathing rate', resp, 'br/min', 1),
  ];
}

/// Only what left its usual range, or one line saying nothing did.
class WhatMovedCard extends StatelessWidget {
  final List<Moved> vitals;
  final ValueChanged<String>? onOpen;

  /// The stored days of one vital, for the small line in its row. Null draws
  /// no line.
  final Future<List<ChartPoint>> Function(String key)? history;

  /// The day the card is about; the line ends there. Null is today.
  final DateTime? asOf;
  const WhatMovedCard(this.vitals,
      {super.key, this.onOpen, this.history, this.asOf});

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
              trailing: history == null || bigText(c)
                  ? null
                  : _RecentLine(m, history!, asOf,
                      key: ValueKey('recent-${m.key}-$asOf')),
              onTap: onOpen == null ? null : () => onOpen!(m.key)),
        ],
      ]),
    );
  }
}

/// The last two weeks of one vital over its usual range. Its room is held from
/// the start, so the row does not move when the days arrive, and it stays
/// empty when they cannot be read: the words beside it already say the news.
class _RecentLine extends StatefulWidget {
  final Moved vital;
  final Future<List<ChartPoint>> Function(String key) history;
  final DateTime? asOf;
  const _RecentLine(this.vital, this.history, this.asOf, {super.key});

  @override
  State<_RecentLine> createState() => _RecentLineState();
}

class _RecentLineState extends State<_RecentLine> {
  static const _days = 14;
  List<double?> _d = const [];

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final d = denseDays(await widget.history(widget.vital.key), _days,
          asOf: widget.asOf);
      if (mounted) setState(() => _d = d);
    } catch (_) {
      // No line. The metric's own page reports a failed read.
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final range = widget.vital.range;
    final known = [for (final v in _d) ?v];
    final axis = known.length < 3 ? null : range.axis(known);
    return ExcludeSemantics(
      child: SizedBox(
        width: 72,
        height: 32,
        child: axis == null
            ? null
            : Stack(fit: StackFit.expand, children: [
                BandLayer(range, axis, p.wash(C.green)),
                // Room for the dots at both ends, which are drawn around
                // their point.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: S.x1),
                  child: CustomPaint(
                    painter: LineChart(_d, p.on(widget.vital.color),
                        fill: false, dots: true, dotInk: p.card, axis: axis),
                  ),
                ),
              ]),
      ),
    );
  }
}

/// Health's opening line: how many of last night's vitals sit in the user's own
/// range, and which ones do not. Nothing when no vital has a range yet.
class UsualSummary extends StatelessWidget {
  final List<Moved> vitals;

  /// The night the readings are from, when it is not last night.
  final String? night;
  const UsualSummary(this.vitals, {super.key, this.night});

  @override
  Widget build(BuildContext c) {
    if (vitals.isEmpty) return const SizedBox.shrink();
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final out = [
      for (final m in vitals)
        if (m.side != Side.inside) m,
    ];
    final n = vitals.length - out.length;
    final sub = [
      ?night,
      for (final m in out) '${m.label}: ${usualWord(l, m.side)}',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(S.x1, 0, S.x1, S.x3),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            l?.healthWithinUsual(n, vitals.length) ??
                '$n of ${vitals.length} vitals within your usual',
            style: F.head.copyWith(color: p.ink)),
        if (sub.isNotEmpty) ...[
          const SizedBox(height: S.x1),
          Text(sub, style: F.cap.copyWith(color: p.ink3)),
        ],
      ]),
    );
  }
}
