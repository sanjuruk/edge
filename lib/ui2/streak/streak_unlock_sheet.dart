// streak_unlock_sheet.dart: the moment a new tier is earned.
//
// The content of the unlock sheet (streak_unlock.dart wires the modal route and
// the "shown once" gate; this widget has no Navigator calls). It plays once on
// one clock: the ring closes, the outlined shape fills with its color and
// swells, a light and a ring of the same color spread behind it, the number
// rolls from n-1 to n (only the changed digits), "day streak", the 14-cell
// strip behind a glowing head, then Done and a soft Share.
//
// Tap on the badge jumps to the end. Reduce motion shows the final state at once
// and never starts a ticker. Haptics are plain HapticFeedback.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../grammar.dart';
import '../theme.dart';
import 'award_tier.dart';
import 'streak_badge.dart';
import 'streak_heatmap.dart';
import 'streak_logic.dart';
import 'streak_strings.dart';

const double _authoredW = 338, _gap = 4;

/// Where the badge is on the clock, in ms: the ring closed, the shape lit.
const double _closed = 900, _lit = 1300;

/// The whole celebration, in ms.
const double _total = 2700;

double _unit(double x) => x.clamp(0.0, 1.0);

/// 0 before [a], 1 after [b].
double _seg(double t, double a, double b) => _unit((t - a) / (b - a));
double _ease(double x) => 1 - math.pow(1 - x, 3).toDouble();
double _smooth(double x) => x * x * (3 - 2 * x);

/// What the sheet reads around the badge: number, label, strip, buttons.
class _Ui {
  final double t;
  const _Ui(this.t);
  double get name => _smooth(_seg(t, _closed + 100, _lit));
  double get roll => _ease(_seg(t, 1250, 1530));
  double get label => _smooth(_seg(t, 1450, 1730));
  double get shift => -8 * _smooth(_seg(t, 1570, 2110));
  double get strip => _smooth(_seg(t, 1750, 1980));
  double get fill => _seg(t, 1940, 2540);
  double get b1 => _ease(_seg(t, 2440, 2640));
  double get b2 => _ease(_seg(t, 2500, 2700));
}

class StreakUnlockSheet extends StatefulWidget {
  final AwardTier tier;

  /// The streak that earned the tier (the number rolls from days - 1).
  final int days;

  /// What comes after this tier; null at the top.
  final NextTier? next;
  final VoidCallback? onShare, onDone;

  /// Heat level (0..4) of each of the last 14 days, oldest first. Null lights
  /// every counted day at one level (a counted day, not a number of minutes).
  final List<int>? levels;

  const StreakUnlockSheet({
    super.key,
    required this.tier,
    required this.days,
    required this.next,
    this.onShare,
    this.onDone,
    this.levels,
  });

  @override
  State<StreakUnlockSheet> createState() => _StreakUnlockSheetState();
}

class _StreakUnlockSheetState extends State<StreakUnlockSheet>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late final ValueNotifier<double> _clock = ValueNotifier(0);
  double _skipped = 0, _el = 0;
  int _felt = 0;

  /// The ring closing, then the award lighting up.
  static const _haptics = [
    (_closed, HapticFeedback.lightImpact),
    (_closed + 120, HapticFeedback.mediumImpact),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Motion.enabled(context)) {
      if (_ticker.isActive) _ticker.stop();
      _clock.value = _total;
    } else if (!_ticker.isActive && _clock.value < _total) {
      _ticker.start();
    }
  }

  void _tick(Duration e) {
    _el = e.inMicroseconds / 1000;
    final ms = _el + _skipped;
    while (_felt < _haptics.length && ms >= _haptics[_felt].$1) {
      // Not felt when it was skipped over.
      if (ms - _haptics[_felt].$1 < 250) _haptics[_felt].$2();
      _felt++;
    }
    _clock.value = math.min(ms, _total);
    if (ms >= _total) _ticker.stop();
  }

  void _skip() => _skipped = _total - _el;

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c), l = AppLocalizations.of(c);
    final w = widget;
    // Sheet inset S.x5 on the sides and bottom (the top is the art's own headroom).
    return Padding(
      padding: const EdgeInsets.fromLTRB(S.x5, 0, S.x5, S.x5),
      // Scrolls only if it does not fit (a short screen), and then keeps Done and
      // Share reachable. Not primary: a scroll view that has nothing to scroll
      // must not take the sheet's swipe-down from it.
      child: SingleChildScrollView(
      primary: false,
      child: LayoutBuilder(
      builder: (c, box) {
        final badge = math.min(box.maxWidth, _authoredW) * .5;
        return ValueListenableBuilder<double>(
          valueListenable: _clock,
          builder: (c, t, _) {
            final ui = _Ui(t);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  image: true,
                  label: streakTierA11y(l, w.tier, w.days),
                  child: ExcludeSemantics(
                    child: Pressable(
                      onTap: t < _total ? _skip : null,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(
                                top: S.x16, bottom: S.x5),
                            child: _Badge(w.tier, badge, t),
                          ),
                          Opacity(
                            opacity: ui.name,
                            child: Transform.translate(
                              offset: Offset(0, ui.shift),
                              child: Text(
                                awardTierName(l, w.tier),
                                style: F.t2.copyWith(color: p.ink),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                          _NumberGroup(
                            tier: w.tier,
                            days: w.days,
                            ui: ui,
                            p: p,
                            label: l?.streakUnit(w.days) ?? 'day streak',
                          ),
                          _Strip(
                            ui: ui,
                            p: p,
                            width: box.maxWidth,
                            days: w.days,
                            levels: w.levels,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (w.next != null)
                  Padding(
                    padding: const EdgeInsets.only(top: S.x3),
                    child: Opacity(
                      opacity: ui.strip,
                      child: Text(
                        l?.streakUnlockNext(
                              awardTierName(l, AwardTier.values[w.next!.tier]),
                              w.next!.need,
                            ) ??
                            'Next: ${awardTierName(l, AwardTier.values[w.next!.tier])} at ${w.next!.need} days',
                        style: F.cap.copyWith(color: p.ink2),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: S.x5),
                  child: _Rise(
                    a: ui.b1,
                    child: BigButton(
                      l?.actionDone ?? 'Done',
                      onTap: w.onDone,
                    ),
                  ),
                ),
                if (w.onShare != null)
                  Padding(
                    padding: const EdgeInsets.only(top: S.x3),
                    child: _Rise(
                      a: ui.b2,
                      child: BigButton(
                        l?.streakShare ?? 'Share',
                        icon: LucideIcons.share,
                        soft: true,
                        onTap: w.onShare,
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    ),
    ),
    );
  }
}

/// The badge at [t]: its ring closes, then the shape lights up over a light of
/// its own color.
class _Badge extends StatelessWidget {
  final AwardTier tier;
  final double size, t;
  const _Badge(this.tier, this.size, this.t);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final lit = _smooth(_seg(t, _closed, _lit));
    final spread = _ease(_seg(t, _closed, 2000));
    final color = p.mark(awardColor(tier));
    return SizedBox.square(
      dimension: size,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Transform.scale(
            scale: 1 + .9 * _ease(lit),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  color.withValues(alpha: (p.dark ? .34 : .26) * lit),
                  color.withValues(alpha: 0),
                ]),
              ),
            ),
          ),
        ),
        if (spread > 0 && spread < 1)
          Positioned.fill(
            child: Transform.scale(
              scale: 1 + .45 * spread,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: color.withValues(alpha: .6 * (1 - spread)),
                      width: 2),
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: CustomPaint(
            painter: StreakBadgePainter(
              tier,
              p,
              look: BadgeLook.next,
              progress: _smooth(_seg(t, 100, _closed)),
              lit: lit,
              pop: 1 + .22 * math.sin(math.pi * _seg(t, _closed, 1500)),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Fades and rises 10 px as [a] goes 0 to 1; not tappable until it is mostly there.
class _Rise extends StatelessWidget {
  final double a;
  final Widget child;
  const _Rise({required this.a, required this.child});

  @override
  Widget build(BuildContext c) => IgnorePointer(
    ignoring: a < .5,
    child: Opacity(
      opacity: a,
      child: Transform.translate(offset: Offset(0, 10 * (1 - a)), child: child),
    ),
  );
}

/// The number: only the digits that change roll (the old one drops out, the
/// new one drops in), dim to the badge's color; "day streak" rises under it; the group
/// lifts 8 px once it has settled.
class _NumberGroup extends StatelessWidget {
  final AwardTier tier;
  final int days;
  final _Ui ui;
  final P p;
  final String label;
  const _NumberGroup({
    required this.tier,
    required this.days,
    required this.ui,
    required this.p,
    required this.label,
  });

  @override
  Widget build(BuildContext c) {
    final nw = '$days', od = '${days - 1}'.padLeft(nw.length);
    final dim = p.dark ? Award.numDimDk : Award.numDimLt,
        lit = p.on(awardColor(tier));
    final col = Color.lerp(dim, lit, ui.roll)!;
    final style = F.n48.copyWith(color: col);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Transform.translate(
        offset: Offset(0, ui.shift),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                textDirection: TextDirection.ltr,
                children: [
                  for (var i = 0; i < nw.length; i++)
                    _Digit(
                      old: od[i].trim(),
                      now: nw[i],
                      roll: ui.roll,
                      style: style,
                    ),
                ],
              ),
            ),
            Opacity(
              opacity: ui.label,
              child: Transform.translate(
                offset: Offset(0, 6 * (1 - ui.label)),
                child: Text(label, style: F.head.copyWith(color: p.ink2)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Digit extends StatelessWidget {
  final String old, now;
  final double roll;
  final TextStyle style;
  const _Digit({
    required this.old,
    required this.now,
    required this.roll,
    required this.style,
  });

  @override
  Widget build(BuildContext c) {
    final changed = old != now;
    const travel = 36.0;
    final clear = style.copyWith(color: Colors.transparent);
    return ClipRect(
      child: Stack(
        children: [
          Text('0', style: clear), // tabular figures: every digit is this wide
          if (!changed) Text(now, style: style),
          if (changed && old.isNotEmpty)
            Transform.translate(
              offset: Offset(0, roll * travel),
              child: Text(
                old,
                style: style.copyWith(
                  color: style.color!.withValues(alpha: 1 - roll),
                ),
              ),
            ),
          if (changed)
            Transform.translate(
              offset: Offset(0, -(1 - roll) * travel),
              child: Text(
                now,
                style: style.copyWith(
                  color: style.color!.withValues(alpha: roll),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 14 cells, the last min(14, days) lit left to right behind a glowing head.
class _Strip extends StatelessWidget {
  final _Ui ui;
  final P p;
  final double width;
  final int days;
  final List<int>? levels;
  const _Strip({
    required this.ui,
    required this.p,
    required this.width,
    required this.days,
    required this.levels,
  });

  @override
  Widget build(BuildContext c) {
    final pal = streakHeatPalette(p);
    final cw = (width - 13 * _gap) / 14,
        ch = cw * 14 / 20,
        pitch = cw + _gap,
        ln = math.min(14, days);
    final fill = ui.fill, head = fill * (ln + .6);
    return Padding(
      padding: const EdgeInsets.only(top: S.x4 + S.x1),
      child: Opacity(
        opacity: ui.strip,
        child: Transform.translate(
          offset: Offset(0, ui.shift),
          child: ExcludeSemantics(
            child: SizedBox(
              width: width,
              height: ch,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var j = 0; j < 14; j++)
                    Positioned(
                      left: j * pitch,
                      child: () {
                        final lit = j >= 14 - ln,
                            jj = j - (14 - ln),
                            q = lit ? _unit(head - jj) : 0.0;
                        final lv = lit
                            ? (levels != null && j < levels!.length
                                  ? levels![j].clamp(1, 4)
                                  : 3)
                            : 0;
                        return Transform.scale(
                          scale: 1 + .3 * math.sin(math.pi * _unit(q)),
                          child: Container(
                            width: cw,
                            height: ch,
                            decoration: BoxDecoration(
                              color: q > 0
                                  ? Color.lerp(pal[0], pal[lv], _ease(q))
                                  : pal[0],
                              borderRadius: BorderRadius.circular(R.sm / 2),
                            ),
                          ),
                        );
                      }(),
                    ),
                  if (fill > 0 && fill < .99)
                    Positioned(
                      left:
                          (14 - ln + math.min(ln.toDouble(), head)) * pitch +
                          cw * .35 -
                          15,
                      top: ch / 2 - 15,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              Award.stripHead.withValues(
                                alpha: p.dark ? .95 : .76,
                              ),
                              Award.stripHeadEnd.withValues(
                                alpha: p.dark ? .45 : .36,
                              ),
                              Award.stripHeadEnd.withValues(alpha: 0),
                            ],
                            stops: const [0, .5, 1],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
