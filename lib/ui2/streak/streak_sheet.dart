// streak_sheet.dart: the workout awards page.
//
// A pushed page in the app's detail frame (back bar with the title, share icon
// once an award is held) that opens from the line on Activity. Top to bottom:
// the award in its ring, the workouts so far and this week's, the next award,
// and all five. No cards inside it; spacing does the structure.
// [StreakSheetBody] is the content; the name is from when this was a bottom
// sheet.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../../data/local_repository.dart';
import '../../state/app_state.dart';
import '../grammar.dart';
import '../screens/metric_detail.dart' show detailScaffold;
import '../theme.dart';
import 'award_tier.dart';
import 'streak_badge.dart';
import 'streak_card.dart';
import 'streak_heatmap.dart';
import 'streak_loader.dart';
import 'streak_logic.dart';
import 'streak_strings.dart';
import 'streak_tile.dart';

const bool _kShowHeatMap = false;

/// Opens the awards page. Share goes straight to the system share sheet.
Future<void> openStreak(BuildContext c, StreakData data) =>
    Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => StreakScreen(data)));

/// The awards as a page: the app's detail frame around [StreakSheetBody]. It
/// opens on the snapshot it was given and re-reads when the app comes back to
/// the foreground, so a page left open does not share old numbers.
class StreakScreen extends StatefulWidget {
  final StreakData data;
  const StreakScreen(this.data, {super.key});

  @override
  State<StreakScreen> createState() => _StreakScreenState();
}

class _StreakScreenState extends State<StreakScreen> {
  late StreakData _data = widget.data;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onRestart: _refresh);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final LocalRepository? repo;
    try {
      repo = context.read<AppState>().repo;
    } catch (_) {
      return; // no app state above (a gallery or a test): keep the snapshot
    }
    final d = await loadStreak(repo);
    if (mounted && d != null) setState(() => _data = d);
  }

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final data = _data;
    return detailScaffold(
      c,
      l?.awardsTitle ?? 'Workout awards',
      [StreakSheetBody(data, header: false)],
      trailing: AwardTier.at(data.tier) == null
          ? null
          : _ShareButton((bc) => shareStreakCard(bc, data)),
    );
  }
}

/// The 44 pt share target.
class _ShareButton extends StatelessWidget {
  final void Function(BuildContext)? onShare;
  const _ShareButton(this.onShare);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return Builder(
      builder: (bc) => Pressable(
        onTap: onShare == null ? null : () => onShare!(bc),
        semanticLabel: l?.awardsShareA11y ?? 'Share your awards',
        child: SizedBox(
          width: S.tap,
          height: S.tap,
          child: Center(
            child: Icon(LucideIcons.share, size: 20, color: p.on(C.green)),
          ),
        ),
      ),
    );
  }
}

class StreakSheetBody extends StatelessWidget {
  final StreakData data;

  /// Called with the share button's own context (so the iPad popover points at
  /// it). Null hides nothing; the button shows whenever a tier is held.
  final void Function(BuildContext)? onShare;

  /// The title row with the share icon. Off on the screen, whose back bar
  /// carries both.
  final bool header;

  const StreakSheetBody(this.data, {super.key, this.onShare, this.header = true});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final d = data;
    final next = d.next;
    final tier = AwardTier.at(d.tier);
    final status = d.isNew
        ? (l?.awardsNoneSub(AwardTier.spark.need,
                awardTierName(l, AwardTier.spark)) ??
            '${AwardTier.spark.need} workouts earn you Spark.')
        : d.thisWeek > 0
            ? workoutsThisWeekText(l, d.thisWeek)
            : null;
    final sec = F.head.copyWith(color: p.ink);
    final cap = F.cap.copyWith(color: p.ink3);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (header)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: S.tap),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l?.awardsTitle ?? 'Workout awards',
                    style: sec,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (tier != null)
                  // flush with the content edge: the 44 pt target hangs 12 pt
                  // into the padding, the icon stays on the edge
                  Transform.translate(
                    offset: Offset(
                      Directionality.of(c) == TextDirection.rtl ? -S.x3 : S.x3,
                      0,
                    ),
                    child: _ShareButton(onShare),
                  ),
              ],
            ),
          ),
        // the mark, then the number
        Padding(
          padding: const EdgeInsets.only(top: S.x6),
          child: Center(child: StreakHomeBadge(d, size: 96)),
        ),
        const SizedBox(height: S.x4),
        _count(c, d.total),
        if (status != null) ...[
          const SizedBox(height: S.x2),
          Text(status,
              style: F.cap.copyWith(color: p.ink2),
              textAlign: TextAlign.center),
        ],
        const SizedBox(height: S.x5),
        // the next award
        if (next != null && !d.isNew) ...[
          Padding(
            padding: const EdgeInsets.only(top: S.x2, bottom: S.x1),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: S.x3,
              children: [
                Text(
                  awardNextInText(l, AwardTier.values[next.tier], next.left),
                  style: cap,
                  textAlign: TextAlign.center,
                ),
                Text(streakNextOfText(l, d.total, next.need),
                    style: cap, textAlign: TextAlign.center),
              ],
            ),
          ),
        ],
        // The 26-week heat map is off for now (the owner is undecided on it,
        // 2026-12-23). Flip _kShowHeatMap to bring it back; the widget, its
        // strings and its tests stay.
        if (_kShowHeatMap) ...[
        Padding(
          padding: const EdgeInsets.only(top: S.x5, bottom: S.x2),
          child: Text(l?.streakHeat ?? 'Last 26 weeks', style: sec),
        ),
        StreakHeatMap(d),
        Padding(
          padding: const EdgeInsets.only(top: S.x3),
          child: Text(
            l?.streakHeatNote ??
                'Stronger orange means more workout minutes.',
            style: cap,
          ),
        ),
        ],
        // all five
        Padding(
          padding: const EdgeInsets.only(top: S.x5, bottom: S.x2),
          child: Text(l?.awardsShelf ?? 'Awards', style: sec),
        ),
        _Shelf(d),
      ],
    );
  }
}

/// The number and its unit: "48 workouts". Side by side on a baseline, or
/// stacked where they do not fit one line.
Widget _count(BuildContext c, int workouts) {
  const gap = S.x2;
  final p = P.of(c);
  final number = Text(
    '$workouts',
    style: streakNumStyle(F.n48).copyWith(color: p.ink),
    maxLines: 1,
  );
  final unit = Text(
    AppLocalizations.of(c)?.awardsUnit(workouts) ??
        (workouts == 1 ? 'workout' : 'workouts'),
    style: F.head.copyWith(color: p.ink),
    textAlign: TextAlign.center,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
  );
  final stacked = Column(
    children: [
      FittedBox(fit: BoxFit.scaleDown, child: number),
      unit,
    ],
  );
  if (bigText(c)) return stacked;
  return LayoutBuilder(builder: (c, box) {
    final both = TextPainter(
      text: TextSpan(style: DefaultTextStyle.of(c).style, children: [
        TextSpan(text: number.data, style: number.style),
        TextSpan(text: unit.data, style: unit.style),
      ]),
      textDirection: Directionality.of(c),
      textScaler: MediaQuery.textScalerOf(c),
    )..layout();
    final fits = both.width + gap <= box.maxWidth;
    both.dispose();
    if (!fits) return stacked;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [number, SizedBox(width: gap), unit],
    );
  });
}

/// All five awards: earned ones filled, the next one outlined with its
/// countdown, the rest grey with the workouts they need.
class _Shelf extends StatelessWidget {
  final StreakData d;
  const _Shelf(this.d);

  @override
  Widget build(BuildContext c) {
    final earned = d.tier + 1;
    // Three across, two once the text is large enough that a tier name and its
    // caption no longer fit a third of the sheet.
    final cols = bigText(c) ? 2 : 3;
    return LayoutBuilder(
      builder: (c, box) {
        final w = box.maxWidth / cols;
        return Wrap(
          runSpacing: S.x4,
          children: [
            for (final t in AwardTier.values)
              SizedBox(
                width: w,
                child: _ShelfCell(
                  t,
                  d,
                  earned: t.index < earned,
                  next: t.index == earned,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ShelfCell extends StatelessWidget {
  final AwardTier tier;
  final StreakData d;
  final bool earned, next;
  const _ShelfCell(
    this.tier,
    this.d, {
    required this.earned,
    required this.next,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final name = awardTierName(l, tier);
    final caption = earned
        ? null
        : next
        ? streakNextOfText(l, d.total, tier.need)
        : workoutsText(l, tier.need);
    final label = earned
        ? (l?.awardsEarnedA11y(name, tier.need) ??
            '$name, earned at ${tier.need} workouts.')
        : next
            ? (l?.awardsNearA11y(name, d.total, tier.need) ??
                '$name, not earned yet. ${d.total} of ${tier.need} workouts.')
            : (l?.awardsFarA11y(name, tier.need) ??
                '$name, not earned yet. Earned at ${tier.need} workouts.');
    return Semantics(
      image: true,
      label: label,
      child: ExcludeSemantics(
        child: Column(
          children: [
            StreakBadge(
              tier,
              size: 60,
              look: earned
                  ? BadgeLook.earned
                  : next
                  ? BadgeLook.next
                  : BadgeLook.locked,
              progress: earned ? 1 : d.total / tier.need,
            ),
            const SizedBox(height: S.x1),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                name,
                style: F.cap.copyWith(
                  color: earned
                      ? p.ink
                      : next
                      ? p.ink2
                      : p.ink3,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
              ),
            ),
            if (caption != null)
              Text(
                caption,
                style: F.over.copyWith(
                  color: next ? p.ink2 : p.ink3,
                  fontWeight: FontWeight.w400,
                  letterSpacing: 0,
                ),
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
    );
  }
}
