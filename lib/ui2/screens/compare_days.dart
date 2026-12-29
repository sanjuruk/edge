import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../data/local_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/date_text.dart';
import '../../state/vitals_only.dart';
import '../ui2.dart';
import 'detail_load.dart';
import 'home_screen.dart' show hm, prettyDay, repoOf;
import 'metric_detail.dart' show chooseDay, detailScaffold;

/// One line of the comparison. [diff] is `b - a`, and only when BOTH days
/// carry the figure: a missing side is never read as zero.
class CompareRow {
  const CompareRow(this.key, this.a, this.b);
  final String key;
  final num? a, b;
  num? get diff => (a == null || b == null) ? null : b! - a!;
}

const compareKeys = ['recovery', 'strain', 'sleep', 'rhr', 'hrv'];

/// Rows for [compareKeys], in that order, from two `key -> value` maps
/// (absent or null = not measured that day).
List<CompareRow> compareRows(Map<String, num?> a, Map<String, num?> b) =>
    [for (final k in compareKeys) CompareRow(k, a[k], b[k])];

/// Where the screen reads from. The default reads the stored day through the
/// repository seam; a test injects its own.
abstract class CompareDaysSource {
  /// Local day labels with data, newest first.
  Future<List<String>> days();

  /// The stored headline figures of one day (absent = not measured).
  /// A read that fails throws; it is never turned into missing figures.
  Future<Map<String, num?>> figures(String day);
}

class _RepoSource implements CompareDaysSource {
  _RepoSource(this.r);
  final LocalRepository? r;
  @override
  Future<List<String>> days() async => r == null ? <String>[] : r!.availableDays();

  @override
  Future<Map<String, num?>> figures(String day) => compareFiguresFrom(r!, day);
}

/// The five headline figures for [day], read through the repository.
///
/// The Today request falls back to the latest complete day when today's row
/// cannot be read, and that day's numbers must never appear under today's
/// label: when the repository reports it served a different day, every figure
/// is missing (a dash), not borrowed.
@visibleForTesting
Future<Map<String, num?>> compareFiguresFrom(LocalRepository r, String day) =>
    // One bundle decode per day for the three getters.
    r.sharingDayReads(() async {
      final heart = await r.getDayHeart(day);
      final served = heart['served_day'];
      if (served is String && served != day) {
        return const <String, num?>{
          'recovery': null,
          'strain': null,
          'sleep': null,
          'rhr': null,
          'hrv': null,
        };
      }
      final strain = await r.getDayStrain(day);
      final sleep = await r.getDaySleep(day);
      final hrv = heart['hrv'];
      return <String, num?>{
        'recovery': heart['recovery'] as num?,
        'strain': strain['strain'] as num?,
        // The night's duration, as the Sleep screen shows it. A nap-only
        // day has no `has_sleep`, so it stays a dash.
        'sleep': sleep['has_sleep'] == true
            ? sleep['duration_min'] as num?
            : null,
        'rhr': heart['resting_hr'] as num?,
        'hrv': hrv is Map ? hrv['rmssd'] as num? : null,
      };
    });

class CompareDays extends StatefulWidget {
  const CompareDays({super.key, this.source});

  /// Defaults to the repository in [AppState].
  final CompareDaysSource? source;
  @override
  State<CompareDays> createState() => _CompareDaysState();
}

class _CompareDaysState extends State<CompareDays> {
  late final CompareDaysSource _src =
      widget.source ?? _RepoSource(repoOf(context));
  final _dates = DetailLoad<List<String>>('compare_dates');
  final _rows = DetailLoad<List<CompareRow>>('compare_days');
  late final _model = DetailSections([_dates, _rows]);
  String? _a, _b;

  @override
  void initState() {
    super.initState();
    VitalsOnlyMode.instance.addListener(_onVitals);
    _loadDates(LoadCause.initial);
  }

  @override
  void dispose() {
    VitalsOnlyMode.instance.removeListener(_onVitals);
    _model.dispose();
    super.dispose();
  }

  void _onVitals() => setState(() {});

  Future<void> _loadDates(LoadCause cause) async {
    final about = About.undated(_dates.key);
    final outcome =
        await _dates.refresh(about, cause, _src.days, (_) => about);
    // Only the read that published may reset the pickers.
    final days = _dates.last;
    if (outcome is! RefreshLoaded || !mounted || days == null ||
        days.length < 2) {
      return;
    }
    _a = days[1];
    _b = days[0];
    _compare(cause);
  }

  void _compare(LoadCause cause) {
    final a = _a!, b = _b!;
    final about = About.undated(_rows.key, [a, b]);
    _rows.refresh(about, cause, () async {
      final left = await _src.figures(a);
      final right = await _src.figures(b);
      return compareRows(left, right);
    }, (_) => about);
  }

  /// Picking the opposite day swaps the pair so a day never compares to itself.
  void _pick(bool left, String v) {
    final mine = left ? _a : _b, other = left ? _b : _a;
    if (v == mine) return;
    if (v == other) {
      _a = left ? v : mine;
      _b = left ? mine : v;
    } else if (left) {
      _a = v;
    } else {
      _b = v;
    }
    _compare(LoadCause.day);
  }

  String _fmt(String k, num? v) {
    if (v == null) return '—';
    if (k == 'sleep') return hm(v);
    return k == 'strain' ? v.toStringAsFixed(1) : '${v.round()}';
  }

  String _fmtDiff(String k, num? d) {
    if (d == null) return '—';
    final shown = _fmt(k, d.abs());
    // No sign on a difference that rounds away: "+0" reads as a change.
    return shown == _fmt(k, 0) ? shown : signed(d.toDouble(), shown);
  }

  String _label(String k, AppLocalizations? l) => switch (k) {
        'recovery' => l?.readinessDetailTitle ?? 'Recovery',
        'strain' => l?.homeRingStrain ?? 'Strain',
        'sleep' => l?.healthTimeAsleep ?? 'Time asleep',
        'rhr' => l?.healthRowRestingHr ?? 'Resting heart rate',
        _ => l?.healthRowHrv ?? 'HRV',
      };

  /// The head of a day's column, and how you change it.
  Widget _dayHead(BuildContext c, P p, AppLocalizations? l, bool left) {
    final day = left ? _a : _b;
    final days = Shown.data<List<String>>(c, _dates.key);
    return Pressable(
      onTap: day == null || days == null || days.length < 2
          ? null
          : () async {
              final v = await chooseDay(c, days, day);
              if (v != null && mounted) _pick(left, v);
            },
      semanticLabel: day == null
          ? null
          : '${prettyDay(day, l)}. ${l?.metricDetailChooseDayHelp ?? 'Choose a day'}',
      child: Text.rich(
        TextSpan(children: [
          // The weekday is in the spoken name; here it would break the column.
          TextSpan(text: day == null ? '—' : 
              localizedDate(DateTime.parse(day), l?.localeName ?? 'en',
                  pattern: 'd MMM')),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(LucideIcons.chevronDown, size: 15, color: p.tint),
          ),
        ]),
        textAlign: TextAlign.end,
        style: F.cap.copyWith(color: p.tint, fontWeight: FontWeight.w600),
      ),
    );
  }

  @override
  Widget build(BuildContext c) => ShownScope(source: _model, builder: _build);

  Widget _build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final title = l?.compareDaysTitle ?? 'Compare days';
    final days = Shown.data<List<String>>(c, _dates.key);
    if (Shown.failed(c, _dates.key) || Shown.failed(c, _rows.key)) {
      return detailScaffold(c, title, [
        const SizedBox(height: S.x4),
        StatusCard(l?.wellnessLoadFailedTitle ?? 'This could not be read',
            l?.wellnessLoadFailedBody ?? 'Nothing was deleted.',
            fix: l?.reportSaveRetry ?? 'Try again',
            onFix: () => days == null
                ? _loadDates(LoadCause.retry)
                : _compare(LoadCause.retry),
            icon: LucideIcons.databaseZap),
      ]);
    }
    if (days == null) {
      // Until the dates arrive, the rows card is the placeholder.
      return detailScaffold(c, title, [
        _card(c, p, l, detailRegion<List<String>>(c, _dates.key,
            value: days, shape: () => const [],
            body: (_) => _rowList(p, l, _shapeRows))),
      ]);
    }
    if (days.length < 2) {
      return detailScaffold(c, title, [
        Text(l?.compareDaysNeedTwo ?? 'Needs two days with data.',
            style: F.body.copyWith(color: p.ink2)),
      ]);
    }
    return detailScaffold(c, title, [
      _card(c, p, l, detailRegion<List<CompareRow>>(c, _rows.key,
          value: Shown.data<List<CompareRow>>(c, _rows.key),
          shape: () => _shapeRows,
          body: (all) => _rowList(p, l, [
                for (final r in all)
                  if (!VitalsOnlyMode.instance.hides(r.key)) r
              ]))),
    ]);
  }

  // Every compared measure with no figures, so the rows card mounts.
  static final _shapeRows = [
    for (final k in compareKeys) CompareRow(k, null, null),
  ];

  /// One measure. At big text the name takes its own line. Each day's value
  /// is spoken with its day: the columns have no header of their own.
  Widget _row(BuildContext c, P p, AppLocalizations? l, CompareRow r) {
    Widget cell(String s, String? day, Color col) => Expanded(
        flex: 2,
        child: Text(s,
            textAlign: TextAlign.end,
            semanticsLabel: day == null ? null : '${prettyDay(day, l)}: $s',
            style: F.body.copyWith(color: col)));
    final name = Text(_label(r.key, l), style: F.body.copyWith(color: p.ink));
    final values = [
      cell(_fmt(r.key, r.a), _a, p.ink),
      cell(_fmt(r.key, r.b), _b, p.ink),
      cell(_fmtDiff(r.key, r.diff), null, p.ink2),
    ];
    return bigText(c)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [name, Row(children: values)])
        : Row(children: [Expanded(flex: 3, child: name), ...values]);
  }

  /// The days stay on top, outside the loading rows, so a slow read never
  /// stops you from picking another.
  Widget _card(BuildContext c, P p, AppLocalizations? l, Widget rows) =>
      Surface(
        pad: const EdgeInsets.symmetric(horizontal: S.x4),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.only(top: S.x3),
            child: Row(children: [
              const Spacer(flex: 3),
              Expanded(flex: 2, child: _dayHead(c, p, l, true)),
              Expanded(flex: 2, child: _dayHead(c, p, l, false)),
              Expanded(
                  flex: 2,
                  child: Text(l?.compareDaysDifference ?? 'Difference',
                      textAlign: TextAlign.end,
                      style: F.cap.copyWith(color: p.ink3))),
            ]),
          ),
          Semantics(container: true, child: rows),
        ]),
      );

  Widget _rowList(P p, AppLocalizations? l, List<CompareRow> rows) =>
      Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(color: p.line, height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: S.x3),
              child: _row(context, p, l, rows[i]),
            ),
          ],
        ]);
}
