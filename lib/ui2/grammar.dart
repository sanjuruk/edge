import 'skeleton/async_section.dart';
// THE UX GRAMMAR
//
// Every card has a job. Cards are not decoration, and a screen that reaches
// for a card without being able to name which of the seven it is has not
// finished thinking.
//
//   A · Signal      one number, glanceable, lives in grids
//   B · Progress    something moving toward a goal
//   C · Trend       something changing over time
//   D · Insight     something the system noticed
//   E · Action      something the user should do
//   F · Status      something absent or uncertain
//   G · Deep dive   a gateway into serious data
//
// Plus the non-card primitives (rows, inline metrics, sections) and the
// widgets that encode the behavioural rules — Recommendation, GoalTrajectory,
// Observation, Consistency.
//
// Two rules the components enforce so screens cannot break them:
//
//   • ABSENCE IS A STATUS, NOT A DASH. There is no "empty" variant of Signal
//     or Trend. A metric with no value renders `StatusCard(what, why, fix:)`.
//     The audit found 102 bare `—` with no reason attached; the fix is that
//     the component that would draw one does not exist.
//   • EVERY TAP TARGET IS ≥ 44 pt. Not by convention — `Pressable` is the only
//     gesture primitive in lib/ui2 and `Scrubber` the only drag (the tokens
//     test enforces both, `Listener` included), and `Pressable` applies the
//     minimum itself. There is no longer an `expand: false` to opt out with,
//     and the golden sweep measures every Pressable in every case rather than
//     the five tabs of the shell.

import '../l10n/display_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/decimal_text.dart' show parseTypedNumber;
import '../l10n/presentation_text.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../data/journal_fields.dart' show formatMinuteOfDay;
import '../models/metric.dart';
import 'skeleton/unit_paint.dart' show GuideUnitMark;
import 'charts.dart';
import 'scroll_hint.dart';
import 'theme.dart';
import 'trend.dart';
import 'skeleton/guide_plot.dart' show GuideDecoration;

/// [base] plus the room the system's gesture bar takes, for a list that runs to
/// the bottom edge of the screen and scrolls under it.
EdgeInsets pagePad(BuildContext c, EdgeInsets base) =>
    base.copyWith(bottom: base.bottom + MediaQuery.paddingOf(c).bottom);

/// ── PRESSABLE ── the only gesture primitive in lib/ui2 ────────────────────
///
/// Guarantees a 44 pt minimum hit area regardless of how small the visual is,
/// and gates its own press feedback through [motion]. Everything tappable in
/// this library — cards, links, tabs, buttons — is built on it.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;

  /// Screen-reader label. Required for anything whose child is not plain text
  /// (an icon-only control). Leave it out where the child's own words say it:
  /// both are read, so "Save" was spoken twice.
  final String? semanticLabel;

  /// Runs again and again while the finger stays down (a stepper), until it
  /// says false. [onTap] stays the single press.
  final bool Function()? onHold;

  // There is no `expand: false`. It used to exist, documented as "the hit area
  // is still expanded via the parent's slop" — no such mechanism was ever in
  // this codebase, so what it actually did was drop the 44 pt minimum at seven
  // call sites: an 18 × 18 destructive delete, two 20-22 pt closes and a
  // screen's primary action among them. An opt-out nobody can audit is not a
  // guarantee, so the opt-out is gone and the seven visuals are unchanged —
  // only their hit boxes grew.

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.onHold,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  /// How it looks, and whether the finger is still there. A quick tap is over
  /// before it can be seen, so the look finishes going down first.
  bool _down = false, _finger = false;
  bool _focused = false;
  Timer? _held;

  void _press([_]) {
    _finger = true;
    setState(() => _down = true);
  }

  void _release([_]) {
    _held?.cancel();
    _finger = false;
    if (mounted && _down && (_settled || !Motion.enabled(context))) {
      setState(() => _down = _settled = false);
    }
  }

  bool _settled = false;
  void _pressed() {
    if (!_down) return;
    _settled = true;
    if (!_finger) _release();
  }

  void _hold(_) {
    _press();
    _held = Timer.periodic(Motion.fast, (_) {
      if (widget.onHold?.call() != true) _held?.cancel();
    });
  }

  @override
  void dispose() {
    _held?.cancel();
    super.dispose();
  }

  // Eligibility changes keep the child mounted; focus and press state do not.
  @override
  void didUpdateWidget(Pressable old) {
    super.didUpdateWidget(old);
    if (widget.onTap == null) {
      _focused = _down = _finger = _settled = false;
      _held?.cancel();
    }
  }

  // The guide run (guides/guide_dim.dart) paints its dim or skeleton INSIDE the
  // component, so it moves with the content in every frame. The mark sits BELOW this
  // control's own Semantics: the first render object of a Pressable (what
  // `tester.getSemantics(find.byType(Pressable))` reads) stays its semantics node, so
  // a screen reader and the tree tests see exactly what they saw before guides.
  @override
  Widget build(BuildContext c) {
    Widget out = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: S.tap, minHeight: S.tap),
      // widthFactor/heightFactor pin the Align to its child's size. Without
      // them Align fills every pixel it is offered, which turned each card
      // into a greedy box that ate the whole scroll view — caught by the
      // first golden, and invisible in any layout with a bounded parent.
      child: Align(
        alignment: Alignment.center,
        widthFactor: 1,
        heightFactor: 1,
        child: widget.child,
      ),
    );
    final enabled = widget.onTap != null;
    return Semantics(
      button: enabled ? true : null,
      label: widget.semanticLabel,
      // Enter/Space (ActivateIntent is bound to both by default) fire onTap, and
      // a ring shows while focus is keyboard-driven.
      child: GuideUnitMark(component: c, child: FocusableActionDetector(
        enabled: enabled,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: R.rMd,
            border: _focused
                ? Border.all(color: P.of(c).ink, width: 2)
                : null,
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onTapDown: enabled ? _press : null,
            onTapUp: enabled ? _release : null,
            onTapCancel: enabled ? _release : null,
            onLongPressStart: enabled && widget.onHold != null ? _hold : null,
            onLongPressEnd: enabled && widget.onHold != null ? _release : null,
            onLongPressCancel: enabled && widget.onHold != null ? _release : null,
            // The shade answers at once; the dip follows and springs back.
            child: Opacity(
              opacity: _down ? .8 : 1,
              child: AnimatedScale(
                scale: _down ? .965 : 1,
                duration: motion(c, _down ? Motion.fast : Motion.slow),
                curve: _down ? Curves.easeOut : Curves.easeOutBack,
                onEnd: _pressed,
                child: out,
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// A sideways swipe as a shortcut for a previous and a next button that are on
/// the screen too: it says nothing to a screen reader because they do.
class Swipes extends StatelessWidget {
  final VoidCallback onPrevious, onNext;
  final Widget child;
  const Swipes(
      {super.key,
      required this.onPrevious,
      required this.onNext,
      required this.child});

  @override
  Widget build(BuildContext c) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v.abs() < 200) return;
          v > 0 ? onPrevious() : onNext();
        },
        child: child,
      );
}

/// ── PANNER ── a drag or pinch that moves content by the finger's travel ──
///
/// [Scrubber] maps the finger to a place on a strip; this moves something by
/// how far the fingers went — a photo inside its frame — and reports a pinch
/// as a scale since [onStart]. Same contract as the scrubber: the slider role
/// with [onIncrease]/[onDecrease], so the position can be stepped without a
/// drag, spoken via [value], plus [actions] for whatever else the gesture
/// does (zoom). Null [onMove] is an inert wrapper (nothing to move yet).
class Panner extends StatelessWidget {
  final VoidCallback? onStart;

  /// Finger travel since the last update, and the pinch scale since
  /// [onStart] (1 for a one-finger drag).
  final void Function(Offset delta, double scale)? onMove;

  final String label;
  final String? value, increasedValue, decreasedValue;
  final VoidCallback? onIncrease, onDecrease;
  final Map<CustomSemanticsAction, VoidCallback>? actions;
  final Widget child;

  const Panner({
    super.key,
    required this.label,
    required this.child,
    this.onStart,
    this.onMove,
    this.value,
    this.increasedValue,
    this.decreasedValue,
    this.onIncrease,
    this.onDecrease,
    this.actions,
  });

  @override
  Widget build(BuildContext c) {
    final move = onMove;
    if (move == null) return child;
    return Semantics(
      label: label,
      slider: true,
      value: value,
      increasedValue: increasedValue,
      decreasedValue: decreasedValue,
      onIncrease: onIncrease,
      onDecrease: onDecrease,
      customSemanticsActions: actions,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: (_) => onStart?.call(),
        onScaleUpdate: (e) => move(e.focalPointDelta, e.scale),
        child: child,
      ),
    );
  }
}

/// ── SCRUBBER ── the only continuous drag in lib/ui2 ───────────────────────
///
/// It lives here for the same reason [Pressable] does: a drag is a gesture, and
/// a gesture nobody can audit is a control somebody cannot reach. The hypnogram
/// scrub used to be a bare `Listener` on a screen — a precise drag along a
/// 110 pt strip, over a silent painter, with no discrete alternative at all, so
/// per-stage timing was unreachable without a pointer.
///
/// What this adds over the `Listener` it replaces: the slider role, so VoiceOver
/// and Switch Control expose increase/decrease and can walk it a step at a time;
/// [describe], so the position is spoken rather than only drawn; and a tap
/// anywhere on the strip that jumps straight there, which is the whole gesture
/// for anyone who cannot hold a drag steady.
class Scrubber extends StatelessWidget {
  /// 0…1 along the strip. Null means nothing has been placed yet.
  final double? value;
  final ValueChanged<double> onChanged;

  /// What the control IS — 'Hypnogram'.
  final String label;

  /// What the current position READS as — '03:12, light sleep'. This is the
  /// entire readout for a screen-reader user, so it says the value, not the
  /// fraction.
  final String Function(double) describe;

  /// One increase/decrease step. The default walks the strip in twenty moves,
  /// which is about a twenty-minute resolution on a night.
  final double step;

  final Widget child;

  /// PRESS AND HOLD instead of touch-and-drag, for a chart that sits inside a
  /// tappable card: a tap still opens the card, a hold reads a value, and
  /// [onEnd] fires when the finger lifts so the readout can go away.
  final bool hold;
  final VoidCallback? onEnd;

  const Scrubber({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    required this.describe,
    required this.child,
    this.step = .05,
    this.hold = false,
    this.onEnd,
  });

  @override
  Widget build(BuildContext c) {
    final v = value;
    // From nothing, increase enters at the start and decrease at the end —
    // either direction places the cursor rather than doing nothing.
    final up = ((v ?? -step) + step).clamp(0.0, 1.0);
    final down = ((v ?? 1 + step) - step).clamp(0.0, 1.0);
    // A local function so the heavy-work guard can follow the callback.
    void end() => onEnd?.call();
    return Semantics(
      label: label,
      slider: true,
      value: v == null
          ? (AppLocalizations.of(c)?.scrubberNothingSelected ??
                'Nothing selected')
          : describe(v),
      // Flutter requires both neighbours alongside a value, and it is right to:
      // they are what a screen reader reads as you step, so a slider that only
      // states where it IS gives no feedback for the action it just performed.
      increasedValue: describe(up),
      decreasedValue: describe(down),
      onIncrease: () => onChanged(up),
      onDecrease: () => onChanged(down),
      child: LayoutBuilder(
        builder: (_, box) {
          final w = box.maxWidth;
          void set(Offset o) =>
              onChanged(w <= 0 ? 0 : (o.dx / w).clamp(0.0, 1.0));
          if (hold) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPressStart: (e) => set(e.localPosition),
              onLongPressMoveUpdate: (e) => set(e.localPosition),
              onLongPressEnd: (_) => end(),
              onLongPressCancel: end,
              child: child,
            );
          }
          // Decide dominance before accepting the arena: a diagonal move can
          // cross horizontal slop while still belonging to the page scroll.
          // Raw recognizers don't inherit the device's touch slop the way
          // GestureDetector does, so hand it over explicitly.
          final gs = MediaQuery.maybeGestureSettingsOf(c);
          return RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                () => TapGestureRecognizer(),
                (r) => r
                  ..gestureSettings = gs
                  ..onTapUp = (e) => set(e.localPosition),
              ),
              _ScrubDragRecognizer: GestureRecognizerFactoryWithHandlers<_ScrubDragRecognizer>(
                () => _ScrubDragRecognizer(),
                (r) {
                  r.gestureSettings = gs;
                  r.dragStartBehavior = DragStartBehavior.down;
                  r.onlyAcceptDragOnThreshold = true;
                  r.onStart = (e) => set(e.localPosition);
                  r.onUpdate = (e) => set(e.localPosition);
                  r.onEnd = (_) => end();
                  r.onCancel = end;
                },
              ),
              LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(),
                (r) {
                  r.gestureSettings = gs;
                  r.onLongPressStart = (e) => set(e.localPosition);
                  r.onLongPressMoveUpdate = (e) => set(e.localPosition);
                  r.onLongPressEnd = (_) => end();
                  r.onLongPressCancel = end;
                }),
            },
            child: child,
          );
        },
      ),
    );
  }
}

/// Owns the pending pointer displacement; Flutter owns the drag after intent
/// is accepted. A long press uses its separate recognizer and stays free-axis.
class _ScrubDragRecognizer extends HorizontalDragGestureRecognizer {
  Offset _pending = Offset.zero;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _pending = Offset.zero;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) _pending += event.delta;
    if (event is PointerPanZoomUpdateEvent) _pending = event.pan;
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind kind, double? slop,
  ) =>
      super.hasSufficientGlobalDistanceToAccept(kind, slop) &&
      _pending.dx.abs() > 1.5 * _pending.dy.abs();
}

/// One cell of a [ChartPanel]: a label and what the series reads at the shown
/// instant. A null [value] reads a dash — nothing was recorded there, and the
/// panel never fills it from a neighbour.
@immutable
class ChartPanelCell {
  final String label;

  /// The series colour: the swatch beside the label.
  final Color? color;
  final String? value;

  /// The value's own ink; the plain ink when null.
  final Color? valueColor;

  /// Keep the swatch's width when [color] is null, so a cell whose colour
  /// depends on its value does not rewrap its label between values.
  final bool reserveSwatch;
  const ChartPanelCell(this.label,
      {this.color, this.value, this.valueColor, this.reserveSwatch = false,
  });
}

/// ── CHART PANEL ── what a chart reads at one instant, always on screen ────
///
/// An inset box under the chart that is there at rest (`Latest · <day>`, the
/// newest reading) and while a finger is on the chart (`Selected · <day>`), so
/// the chart never changes height under the thumb and nothing is readable only
/// while it is held. Every series is listed with its value at that instant; a
/// series with nothing there reads a dash — never a neighbour's value, never an
/// interpolation.
///
/// One semantic owner at a time. While a finger is on the chart the slider
/// ([Scrubber.describe]) speaks the whole selected reading, so the caption and
/// the cells are excluded. At rest the slider has nothing selected, so the
/// panel speaks the Latest reading itself: the caption and every cell as one
/// `Latest · <day>, label value, …` node. Either way each shown value is
/// spoken once. What the slider does not say is spoken here always: each of
/// [stats] as one `label value` node, and [onOpen] as an `Open <day>` button.
class ChartPanel extends StatelessWidget {
  /// The caption's time: a day or a clock time. Null reads a dash.
  final String? time;

  /// A finger is on the chart: Selected, with a border and caption in [color].
  final bool scrubbed;

  /// The series colour for the caption and the border while [scrubbed].
  final Color color;

  /// The series read at [time]. A single cell is drawn large.
  final List<ChartPanelCell> cells;

  /// Summary figures of that one series (a 7-day average), spoken `label value`.
  final List<ChartPanelCell> stats;

  /// Every [time] the panel can show. The caption reserves the height of the
  /// tallest of them, so a scrub never reflows the panel.
  final List<String> timeSpan;

  /// Opens the shown day; null on a day with no value, and then the panel
  /// offers nothing to press and draws no chevron. When it is set the panel
  /// ends its value line in a chevron.
  final VoidCallback? onOpen;
  final String? openLabel;

  /// An optional small line under the cells (which devices fed the shown day).
  /// Never spoken on its own: at rest it ends the resting reading; while
  /// scrubbed the slider owns it.
  final String? note;

  /// Keep the note's line height even when [note] is empty, so the panel does
  /// not change size between days with and without one.
  final bool reserveNote;

  const ChartPanel({
    super.key,
    required this.time,
    required this.scrubbed,
    required this.color,
    required this.cells,
    this.stats = const [],
    this.timeSpan = const [],
    this.onOpen,
    this.openLabel,
    this.note,
    this.reserveNote = false,
  });

  static const panelKey = ValueKey('chart-panel');
  static const captionKey = ValueKey('chart-panel-caption');
  static const valueKey = ValueKey('chart-panel-value');
  static const noteKey = ValueKey('chart-panel-note');
  static const absent = '—';

  /// The tallest caption of a span, per (span, width, style, scale, direction,
  /// strings): measured once, not on every pointer move.
  static final _captionHeights = <Object, double>{};

  static const _border = 1.5;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final big = cells.length == 1;
    // A line under the chart, not a box in the card: the chart is the picture
    // and this is its caption. The line takes the series' color while a finger
    // is down, and nothing moves.
    final panel = Container(
      key: panelKey,
      decoration: BoxDecoration(
        border: Border(
            top: BorderSide(
                color: scrubbed ? color : p.line,
                width: _border)),
      ),
      padding: const EdgeInsets.symmetric(vertical: S.x2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: !scrubbed,
            label: scrubbed ? null : _reading(c),
            child: ExcludeSemantics(child: _caption(c, p)),
          ),
          const SizedBox(height: S.x1),
          _withOpenMark(
            c,
            p,
            big: big,
            child: _equal(c, [
              for (final x in cells)
                ExcludeSemantics(child: _cell(c, p, x, big: big)),
            ]),
          ),
          if (stats.isNotEmpty) ...[
            const SizedBox(height: S.x2),
            _equal(c, [
              for (final x in stats)
                KeyedSubtree(
                  key: ValueKey('chart-panel-stat:${x.label}'),
                  child: Semantics(
                    container: true,
                    label: '${x.label} ${x.value ?? _none(c)}',
                    child: ExcludeSemantics(child: _cell(c, p, x)),
                  ),
                ),
            ]),
          ],
          if (reserveNote || (note ?? '').isNotEmpty) ...[
            const SizedBox(height: S.x1),
            ExcludeSemantics(
              child: Text(
                (note ?? '').isEmpty ? ' ' : note!,
                key: noteKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: F.over.copyWith(color: p.ink3),
              ),
            ),
          ],
        ],
      ),
    );
    if (onOpen == null) return panel;
    return Semantics(
      container: true,
      button: true,
      label: openLabel,
      onTap: onOpen,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onOpen,
        // The node above says what a tap does; a second one had no name.
        excludeFromSemantics: true,
        child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: S.tap), child: panel,
        ),
      ),
    );
  }

  /// What a screen reader says for a value that was not recorded.
  static String _none(BuildContext c) =>
      AppLocalizations.of(c)?.metricDetailNoRecordLabel ?? 'No record';

  /// The resting reading as one sentence: the caption, then each cell.
  String _reading(BuildContext c) {
    final l = AppLocalizations.of(c);
    final none = _none(c);
    final reading = [
      '${l?.chartPanelLatest ?? 'Latest'} · ${time ?? absent}',
      for (final x in cells) '${x.label} ${x.value ?? none}',
    ].join(', ');
    return (note ?? '').isEmpty ? reading : '$reading · $note';
  }

  Widget _caption(BuildContext c, P p) {
    final l = AppLocalizations.of(c);
    final latest = l?.chartPanelLatest ?? 'Latest';
    final selected = l?.chartPanelSelected ?? 'Selected';
    const measure = F.cap;
    final style = measure.copyWith(color: scrubbed ? color : p.ink3);
    final scaler = MediaQuery.textScalerOf(c);
    final dir = Directionality.of(c);
    final now = time ?? absent;
    return LayoutBuilder(builder: (_, box) {
      double tallest(Iterable<String> times) {
        var h = 0.0;
        for (final mode in [latest, selected]) {
          for (final at in times) {
            final tp = TextPainter(
              text: TextSpan(text: '$mode · $at', style: measure),
              textDirection: dir,
              textScaler: scaler,
            )..layout(maxWidth: box.maxWidth);
            h = math.max(h, tp.height);
            tp.dispose();
          }
        }
        return h;
      }

      final key = (
        measure, scaler, box.maxWidth, dir, '$latest|$selected',
        Object.hashAll(timeSpan), timeSpan.length,
        );
      var height = _captionHeights[key];
      if (height == null) {
        height = tallest(timeSpan);
        if (_captionHeights.length > 64) _captionHeights.clear();
        _captionHeights[key] = height;
      }
      // A caption the span does not hold is measured alone.
      if (!timeSpan.contains(now)) height = math.max(height, tallest([now]));
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Text('${scrubbed ? selected : latest} · $now',
            key: captionKey, style: style,
          ),
      );
    },
    );
  }

  /// The cells with a chevron at the trailing edge, centred on the value line,
  /// when the day opens. A panel that offers to open ([openLabel]) keeps the
  /// chevron's width on a day that cannot, so scrubbing onto a gap day never
  /// rewraps a label or changes the height. The chevron is only a picture:
  /// the panel already speaks `Open <day>`.
  Widget _withOpenMark(BuildContext c, P p,
      {required bool big, required Widget child,
  }) {
    if (onOpen == null && openLabel == null) return child;
    const size = 18.0;
    final tp = TextPainter(
      text: TextSpan(
          text: absent,
          style: (big ? F.n24 : F.cap).copyWith(
              fontWeight: big ? FontWeight.w700 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: Directionality.of(c),
      textScaler: MediaQuery.textScalerOf(c),
    )..layout();
    final line = tp.height;
    tp.dispose();
    final rtl = Directionality.of(c) == TextDirection.rtl;
    return Row(
      // One value sits on its label's line; several sit under their labels.
      crossAxisAlignment:
          big ? CrossAxisAlignment.center : CrossAxisAlignment.end,
      children: [
        Expanded(child: child),
        const SizedBox(width: S.x2),
        SizedBox(
          width: size,
          height: line,
          child: onOpen == null
              ? null
              : OverflowBox(
                  minHeight: size,
                  maxHeight: size,
                  child: ExcludeSemantics(
                    child: Icon(
                        rtl ? LucideIcons.chevronLeft : LucideIcons.chevronRight,
                        size: size,
                        color: p.ink3,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  /// Equal-width cells: one row when they fit, wrapped when they do not.
  Widget _equal(BuildContext c, List<Widget> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    final scale = math.max(1.0, MediaQuery.textScalerOf(c).scale(1));
    const gap = S.x3;
    final minW = 92.0 * scale;
    return LayoutBuilder(builder: (_, box) {
      final w = box.maxWidth;
      final cols = w.isFinite
          ? ((w + gap) / (minW + gap)).floor().clamp(1, items.length)
          : items.length;
      final cellW = w.isFinite ? ((w - gap * (cols - 1)) / cols) - .01 : minW;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var r = 0; r * cols < items.length; r++) ...[
            if (r > 0) const SizedBox(height: S.x2),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var k = 0; k < cols; k++) ...[
                    if (k > 0) const SizedBox(width: gap),
                    SizedBox(
                        width: cellW,
                        child: r * cols + k < items.length
                            ? items[r * cols + k]
                            : null,
                      ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
    );
  }

  Widget _cell(BuildContext c, P p, ChartPanelCell cell, {bool big = false}) {
    final present = cell.value != null;
    final style = (big ? F.n24 : F.cap).copyWith(
        color: present ? (cell.valueColor ?? p.ink) : p.ink3,
        fontWeight: big ? FontWeight.w700 : FontWeight.w600,
        fontFeatures: const [FontFeature.tabularFigures()],
    );
    // A dash is as tall as a number, so a gap does not shorten the panel.
    final tp = TextPainter(
      text: TextSpan(text: absent, style: style),
      textDirection: Directionality.of(c),
      textScaler: MediaQuery.textScalerOf(c),
    )..layout();
    final height = tp.height;
    tp.dispose();
    final swatch = cell.color == null && !cell.reserveSwatch
        ? null
        : SizedBox(
            width: 9,
            height: 9,
            child: cell.color == null
                ? null
                : DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: cell.color,
                      border: Border.all(color: p.line, width: .5),
                    ),
                  ),
          );
    // A label is a constant, so it wraps rather than clipping.
    final label = Text(cell.label,
        style: F.cap.copyWith(color: big ? p.ink2 : p.ink3));
    final value = ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Row(
          key: big ? valueKey : null,
          mainAxisAlignment:
              big ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                // Figures are large. A word ("Above usual") reads as text.
                child: Text(cell.value ?? absent,
                    maxLines: 1,
                    style: big && present && !cell.value!.contains(RegExp(r'\d'))
                        ? style.merge(F.body.copyWith(
                            color: style.color, fontWeight: FontWeight.w600))
                        : style),
              ),
            ),
          ]),
    );
    // One value: name on the left, number on the right, like every row.
    if (big) {
      return Row(children: [
        if (swatch != null) ...[swatch, const SizedBox(width: S.x2)],
        Expanded(child: label),
        const SizedBox(width: S.x2),
        Expanded(child: value),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (swatch != null) ...[
            Padding(padding: const EdgeInsets.only(top: 4), child: swatch),
            const SizedBox(width: S.x1),
          ],
          Expanded(child: label),
        ]),
        Padding(padding: const EdgeInsets.only(top: 2), child: value),
      ],
    );
  }
}

/// The base card surface. Elevation, not outline.
class Surface extends StatelessWidget {
  final Widget child;
  final EdgeInsets pad;
  final VoidCallback? onTap;
  final Color? color;
  final int elevation;
  final String? semanticLabel;

  /// The chosen one of several cards: outlined, like [P.tile].
  final bool picked;

  const Surface({
    super.key,
    required this.child,
    this.pad = const EdgeInsets.all(S.x4),
    this.onTap,
    this.color,
    this.elevation = 1,
    this.semanticLabel,
    this.picked = false,
  });

  // The guide mark is INSIDE the Pressable (around the card), never outside it: the
  // Surface's first render object stays the Pressable's semantics node, as before guides.
  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: GuideUnitMark(component: c, child: Container(
        width: double.infinity,
        padding: pad,
        decoration: BoxDecoration(
          // A see-through tint would let the shadow under it muddy the color.
          color: elevation > 0
              ? Color.alphaBlend(color ?? p.card, p.card)
              : color ?? p.card,
          borderRadius: R.rLg,
          boxShadow: p.el(elevation),
        ),
        foregroundDecoration: picked
            ? BoxDecoration(borderRadius: R.rLg, border: p.tile(true).border)
            : null,
        child: child,
      ),
      ),
    );
  }
}

/// A decorated box that is ONE guide unit, though it is not a [Surface]: a guide run
/// dims it, or draws its placeholders, as a whole, so the dim reaches the edges of
/// the drawn box (decoration and padding) and nothing inside is dimmed a second time.
/// With [card] true it counts as a card of the page (the guide's three-card window);
/// without, it is a plain unit (the day selector bar). With no guide running it is a
/// plain proxy: no pixel, layout or semantics change.
class GuideBox extends StatelessWidget {
  final bool card;
  final Widget child;
  const GuideBox({super.key, this.card = false, required this.child});

  @override
  Widget build(BuildContext c) => GuideUnitMark(component: c, child: child);
}

/// Full-width section. Whitespace separates concepts, not borders.
class Section extends StatelessWidget {
  final bool wrapTitle;
  final String title;
  final String? action;
  final Widget child;
  final VoidCallback? onAction;

  /// A small control before [action].
  final Widget? beside;

  const Section(
    this.title,
    this.child, {
    super.key,
    this.action,
    this.onAction,
    this.beside,
    this.wrapTitle = false,
  });

  @override
  Widget build(BuildContext c) => GuideUnitMark(component: c, child: _section(c));

  Widget _section(BuildContext c) {
    final p = P.of(c);
    final large = bigText(c);
    final heading = Text(
      title,
      style: F.head.copyWith(color: p.ink),
      maxLines: wrapTitle ? null : 2,
      overflow: wrapTitle ? TextOverflow.visible : TextOverflow.ellipsis,
    );
    final link = action == null
        ? null
        : Pressable(
            onTap: onAction,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: large ? 0 : S.x2),
              child: Text(
                action!,
                style: F.chip.copyWith(color: p.ink2),
                maxLines: large ? 3 : 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(S.x1, S.x5, S.x1, S.x2),
          // Large text puts the action under the title: side by side, one of
          // them was cut.
          child: large
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading,
                    if (beside case final beside?)
                      Row(children: [
                        beside,
                        const SizedBox(width: S.x3),
                        if (link != null) Flexible(child: link),
                      ])
                    else
                      ?link,
                  ],
                )
              // spaceBetween owns the gap, so the action sits on the right edge
              // however short the title is. The TITLE is the half that gives:
              // Flexible, two lines, ellipsised.
              : Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: heading),
                    if (beside case final beside?)
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        beside,
                        ?link,
                      ])
                    else if (link != null)
                      Flexible(child: link),
                  ],
                ),
        ),
        child,
      ],
    );
  }
}

// ══════════════════ A · SIGNAL ══════════════════
/// Three [SignalCard]s sharing one line: the icon stands above the number and
/// the name sits under it, so a third of a phone holds all three.
class SignalScope extends InheritedWidget {
  final bool compact;
  const SignalScope({super.key, required this.compact, required super.child});

  static bool compactOf(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<SignalScope>()?.compact ?? false;

  @override
  bool updateShouldNotify(SignalScope old) => old.compact != compact;
}

/// One number. Glanceable. Lives in grids.
class SignalCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label, value, unit, sub;

  final VoidCallback? onTap;

  /// A small dial in the header row's slack — steps is the only caller today,
  /// showing progress toward its goal without a second card. It brings its own
  /// loading boundary: the card's fade covers the figures only.
  final Widget? trailing;

  /// A figure that can still move (the night is still settling): the value is
  /// drawn grey, as a provisional ring is.
  final bool muted;

  /// The load model's section this figure belongs to.
  final Object? section;

  const SignalCard(
    this.icon,
    this.color,
    this.label,
    this.value, {
    super.key,
    this.unit = '',
    this.sub = '',
    this.onTap,
    this.trailing,
    this.muted = false,
    this.section,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final waiting = section != null && Shown.waiting(c, section!);
    final compact = SignalScope.compactOf(c);
    final name = Text(
      label,
      style: F.cap.copyWith(color: p.ink2),
      // Two: a half-width tile cannot hold "Frecuencia respiratoria" on one.
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    return Surface(
      pad: EdgeInsets.all(compact ? S.x3 : S.x4),
      onTap: waiting ? null : onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: p.on(color)),
              // As tall as the ring that can arrive beside the name, so the
              // card keeps its height when it does.
              const SizedBox(width: S.x2, height: S.x5),
              Expanded(child: compact ? const SizedBox.shrink() : name),
              ?trailing,
            ],
          ),
          const SizedBox(height: S.x3),
          // The unit shrinks with its number: in some languages it is the
          // longer of the two.
          // Side by side the line keeps its height, so the names below stay
          // level however far one number shrank.
          SizedBox(
            height: compact
                ? MediaQuery.textScalerOf(c).scale(F.n24.fontSize!) *
                    F.n24.height!
                : null,
            child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Slow(section: section,
                  child: Figure(
                    value,
                    style: F.n24.copyWith(color: muted ? p.ink3 : p.ink),
                    maxLines: 1,
                  ),
                ),
                if (unit.isNotEmpty) ...[
                  const SizedBox(width: S.x1),
                  Text(uiText(c, unit), style: F.cap.copyWith(color: p.ink3)),
                ],
              ],
            ),
          )),
          if (compact) ...[const SizedBox(height: S.x1), name],
          if (sub.isNotEmpty) ...[
            const SizedBox(height: S.x1),
            Slow(section: section,
              child: Figure(
              sub,
              style: F.over.copyWith(color: p.ink3),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            ),
          ],
        ],
      ),
    );
  }
}

// ══════════════════ B · PROGRESS ══════════════════
/// Something moving toward a goal. Current → target.
class ProgressCard extends StatelessWidget {
  final String label, value, target;
  final double frac;
  final Color color;
  final IconData? icon;

  const ProgressCard(
    this.label,
    this.value,
    this.target,
    this.frac,
    this.color, {
    super.key,
    this.icon,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final amount = Wrap(
      spacing: S.x2,
      children: [
        Text(
          value,
          style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600),
        ),
        Text(target, style: F.cap.copyWith(color: p.ink3)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Label and amount share a line until the text scale makes that a choice
        // between truncating a measurement and growing the card. `1h 38m / of
        // 2h 00m` overflowed by 262 px at 3× — and by 105 px with the golden's
        // own two-character fixture, which is how it shipped.
        if (bigText(c))
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 15, color: p.on(color)),
                    const SizedBox(width: S.x2),
                  ],
                  Expanded(
                    child: Text(label, style: F.cap.copyWith(color: p.ink2)),
                  ),
                ],
              ),
              const SizedBox(height: S.x1),
              amount,
            ],
          )
        else
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: p.on(color)),
                const SizedBox(width: S.x2),
              ],
              Expanded(
                child: Text(label, style: F.cap.copyWith(color: p.ink2)),
              ),
              amount,
            ],
          ),
        const SizedBox(height: S.x2),
        _Bar(frac: frac, color: color),
      ],
    );
  }
}

/// The one progress bar. Everything with a fraction uses it. A null [frac]
/// is the moving bar of work under way with no fraction to show yet.
class _Bar extends StatelessWidget {
  final double? frac;
  final Color color;
  final double height;
  const _Bar({required this.frac, required this.color, this.height = 8});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return ClipRRect(
      borderRadius: R.rPill,
      child: LinearProgressIndicator(
        value: frac?.clamp(0, 1),
        minHeight: height,
        backgroundColor: p.track,
        valueColor: AlwaysStoppedAnimation(p.on(color)),
      ),
    );
  }
}

/// The one progress bar, for screens outside this file. A function, not a
/// widget, so the bar stays one class and the loading baseline keeps its row.
Widget progressBar({
  required double? frac,
  required Color color,
  double height = 8,
}) => _Bar(frac: frac, color: color, height: height);

// ══════════════════ C · TREND ══════════════════
/// Something changing. Value → context → direction.
///
/// Given a [band] and the [latest] reading it is the shared trend header: the
/// value, a word ("Normal for you" / "Above usual" / "Below usual"), an arrow,
/// the difference from usual, and a sparkline drawn over the band on an axis
/// scaled to it, so a calm month looks calm. Without one it is the plain card:
/// [delta] and [window] as the caller wrote them.
///
/// With [dayOf], pressing and holding the sparkline reads the day under the
/// finger in place of [window]; a tap still opens [onTap].
class TrendCard extends StatefulWidget {
  final String label, value, unit, delta, window;
  final bool up;

  /// Whether the move is good news — or NULL when there is nothing to compare
  /// against. Null draws no arrow and passes no judgement: the card states
  /// [delta] as the caller wrote it ("no baseline") and stops there. Unused
  /// when a [band] is given; the band decides.
  final bool? good;

  /// DENSE — see [MetricRow.series].
  final List<double?> series;
  final Color color;
  final VoidCallback? onTap;

  /// Your usual range. Non-null switches the card to the verdict header.
  final UsualRange? band;

  /// The reading judged against [band] — the number [value] prints.
  final double? latest;

  /// Null for a metric with no better direction.
  final bool? higherBetter;

  /// How a raw number in this metric prints, without its unit.
  final String Function(double)? format;

  /// The day a series slot stands for, for the press-and-hold readout.
  final String Function(int slot)? dayOf;

  const TrendCard(
    this.label,
    this.value,
    this.unit,
    this.delta,
    this.window,
    this.series,
    this.color, {
    super.key,
    this.up = false,
    this.good = true,
    this.onTap,
    this.band,
    this.latest,
    this.higherBetter = true,
    this.format,
    this.dayOf,
  });

  @override
  State<TrendCard> createState() => _TrendCardState();
}

class _TrendCardState extends State<TrendCard> {
  int? _held;

  String _fmt(double v) => widget.format?.call(v) ?? axisFixedOrInt(v);

  @override
  Widget build(BuildContext c) {
    final w = widget;
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final displayUnit = uiText(c, w.unit);
    final u = displayUnit.isEmpty ? '' : ' $displayUnit';
    final band = w.latest == null ? null : w.band;
    final side = band?.side(w.latest!);
    final verdictDetail = band == null
        ? ''
        : vsUsualText(
            l,
            '${signed(w.latest! - band.usual, _fmt((w.latest! - band.usual).abs()))}$u',
            '${_fmt(band.usual)}$u',
          );
    final j = band == null ? w.good : null;
    // The arrow says which WAY, the colour says whether that is good news, and
    // those are independent: "HRV down" and "resting heart rate down" draw the
    // same arrow in different hues. Hue alone is not a channel, so the reading
    // goes in the label too.
    //
    // With no baseline there is no way and no news — an arrow and a hue would
    // both be inventions, so neither is drawn and the label says nothing about
    // better or worse.
    final dir = j == null ? p.ink3 : p.on(j ? C.green : C.orange);
    final judgement = band != null
        ? '${usualWord(l, side!)}, $verdictDetail'
        : (j == null
            ? ''
            : uiText(c, j ? 'an improvement' : 'worse than usual'));
    final change = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (j != null) ...[
          Icon(
            w.up ? LucideIcons.arrowUpRight : LucideIcons.arrowDownRight,
            size: 14,
            color: dir,
          ),
          const SizedBox(width: S.x1),
        ],
        Flexible(
          child: Text(
            w.delta,
            style: F.cap.copyWith(color: dir, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
    final held = _held;
    final heldValue =
        held == null || held >= w.series.length ? null : w.series[held];
    final small = held == null || w.dayOf == null
        ? w.window
        : '${w.dayOf!(held)} · ${heldValue == null ? (l?.metricDetailNoRecordLabel ?? 'No record') : '${_fmt(heldValue)}$u'}';

    final vals = [
      for (final v in w.series)
        if (v != null && v.isFinite) v,
    ];
    final axis = band?.axis(vals, format: _fmt);
    final ink = p.on(w.color);
    Widget plot = Stack(fit: StackFit.expand, children: [
      if (band != null && axis != null)
        BandLayer(band, axis, p.wash(w.color)),
      CustomPaint(
        size: Size.infinite,
        // No `dotInk` when there is no band: `dots` is off then, and the
        // knockout colour is only ever read inside the head-dot branch.
        painter: LineChart(w.series, ink,
            fill: false,
            dots: band != null,
            dotInk: p.card,
            axis: axis,
            selectedX: held == null || w.series.length < 2
                ? null
                : held / (w.series.length - 1),
          ),
      ),
    ],
    );
    if (w.dayOf != null && w.series.length > 1) {
      // Excluded from semantics: the card's own label carries the summary and
      // the card is a button into the metric screen, whose chart is the
      // screen-reader slider.
      plot = ExcludeSemantics(
        child: Scrubber(
          hold: true,
          value: held == null ? null : held / (w.series.length - 1),
          step: 1 / (w.series.length - 1),
          label: w.label,
          describe: (v) => '',
          onChanged: (v) {
            final slot = (v * (w.series.length - 1)).round();
            if (slot != _held) setState(() => _held = slot);
          },
          onEnd: () => setState(() => _held = null),
          child: plot,
        ),
      );
    }

    return Surface(
      onTap: w.onTap,
      semanticLabel:
          '${w.label}, ${w.value} $displayUnit${band == null && w.delta.isNotEmpty ? ', ${w.delta}' : ''} ${w.window}${judgement.isEmpty ? '' : ', $judgement'}'
              .trim(),
      child: ExcludeSemantics(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(w.label, style: F.cap.copyWith(color: p.ink2)),
          const SizedBox(height: S.x2),
          // A realistic value — `7h 42m`, not the two characters the golden used
          // to pass on — pushed the delta and its arrow clean off the card: 202 px
          // at 2×, 458 at 3×. Above the restack point the change moves to its own
          // run rather than off the edge.
          if (bigText(c))
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: S.x2,
              runSpacing: S.x1,
              children: [
                Text(w.value, style: F.n34.copyWith(color: p.ink)),
                Text(displayUnit, style: F.cap.copyWith(color: p.ink3)),
                if (band == null) change,
              ],
            )
          else
            // The value and the change share a line only when both fit, the
            // change at the end; otherwise the change takes the next run, and
            // the value is cut only when it is wider than the whole card. A
            // Row could not say that: the value, a Spacer and the change were
            // three flex peers, so each got a third of the line and `8h 32m`
            // read `8h 3…` with room beside it. (`unit` was once Expanded for
            // the same shove, and split the line 50/50.) Full width, or
            // spaceBetween has no room to push into.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: S.x2,
                runSpacing: S.x1,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Text(
                          w.value,
                          style: F.n34.copyWith(color: p.ink),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (displayUnit.isNotEmpty) ...[
                        const SizedBox(width: S.x1),
                        Text(displayUnit, style: F.cap.copyWith(color: p.ink3)),
                      ],
                    ],
                  ),
                  // An empty change is still a line tall: beside a full-width
                  // value it would take a blank run of its own.
                  if (band == null && (j != null || w.delta.isNotEmpty)) change,
                ],
              ),
            ),
          if (band != null) ...[
            const SizedBox(height: S.x1),
            ReadingVerdict(
              side: side!,
              detail: verdictDetail,
              higherBetter: w.higherBetter,
            ),
          ],
          const SizedBox(height: S.x1),
          Text(small, style: F.over.copyWith(color: p.ink3)),
          const SizedBox(height: S.x4),
          SizedBox(height: 64, child: plot),
        ],
      )),
    );
  }
}

// ══════════════════ D · INSIGHT ══════════════════
/// Something the system noticed. Recommendation → reason → action.
class InsightCard extends StatelessWidget {
  final String headline, reason, action;
  final IconData icon;
  final Color color;

  const InsightCard(
    this.headline,
    this.reason, {
    super.key,
    this.action = '',
    this.icon = LucideIcons.sparkles,
    this.color = C.blue,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = p.on(color);
    return Surface(
      color: p.wash(color, strength: .65),
      elevation: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.wash(color),
                  borderRadius: R.rSm,
                ),
                child: Icon(icon, size: 16, color: ink),
              ),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: F.body.copyWith(
                        color: p.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: S.x1),
                    Text(
                      reason,
                      style: F.cap.copyWith(color: p.ink2, height: 1.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (action.isNotEmpty) ...[
            const SizedBox(height: S.x2),
            Padding(
              padding: const EdgeInsets.only(left: S.x10 + S.x1),
              child: _Cta(action, ink),
            ),
          ],
        ],
      ),
    );
  }
}

/// The "do the thing →" affordance. Always a label plus an arrow, never an
/// arrow alone.
class _Cta extends StatelessWidget {
  final String label;
  final Color color;

  /// The arrow is the promise that this goes somewhere. A `StatusCard` whose
  /// fix is advice ("Wear the band overnight") has nothing to tap, so it gets
  /// the emphasis without the arrow — 60% of cards were drawing a dead link.
  final bool arrow;
  const _Cta(this.label, this.color, {this.arrow = true});

  @override
  Widget build(BuildContext c) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(
          label,
          style: F.cap.copyWith(color: color, fontWeight: FontWeight.w600),
        ),
      ),
      if (arrow) ...[
        const SizedBox(width: S.x1),
        Icon(LucideIcons.arrowRight, size: 13, color: color),
      ],
    ],
  );
}

// ══════════════════ E · ACTION ══════════════════
/// Something the user should do.
class ActionCard extends StatelessWidget {
  final String title, meta, cta;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  /// Replaces the [icon] tile, for a card whose subject has a picture of its
  /// own (the athlete type emblem).
  final Widget? leading;

  const ActionCard(
    this.title,
    this.meta,
    this.cta,
    this.icon,
    this.color, {
    super.key,
    this.onTap,
    this.leading,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    // A long button label on slightly enlarged text restacks too: beside it
    // the title column gets so narrow that words split.
    // ponytail: length heuristic; measure with TextPainter if it misfires
    final wide = bigText(c) ||
        (cta.length > 10 && MediaQuery.textScalerOf(c).scale(1) > 1.15);
    // The CTA is never Flexible: it is a button label, and a clipped one reads
    // as a different word. Below the restack point it wins the row against the
    // title, which is the right loser; above it, it takes its own line.
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      // Grey: the card is one of several things on the page, not its action.
      decoration: p.button(ButtonKind.second),
      child: Text(
        cta,
        style: F.chip
            .copyWith(color: p.buttonInk(ButtonKind.second, off: onTap == null)),
      ),
    );
    final head = Row(
      children: [
        leading ??
            Container(
              width: S.tap,
              height: S.tap,
              alignment: Alignment.center,
              decoration:
                  BoxDecoration(color: p.wash(color), borderRadius: R.rMd),
              child: Icon(icon, size: 20, color: p.on(color)),
            ),
        const SizedBox(width: S.x3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: F.body.copyWith(
                  color: p.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(meta, style: F.cap.copyWith(color: p.ink3)),
            ],
          ),
        ),
        if (!wide) ...[const SizedBox(width: S.x3), badge],
      ],
    );
    return Surface(
      onTap: onTap,
      child: !wide
          ? head
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                head,
                const SizedBox(height: S.x3),
                Align(alignment: Alignment.centerLeft, child: badge),
              ],
            ),
    );
  }
}

// ══════════════════ F · STATUS ══════════════════

/// How much of the window a gap has to swallow before it is allowed to be the
/// reason. An hour: a radio hiccup or a shower is not why a night went
/// unscored, and offering one as the cause is the false diagnosis with an
/// unactionable fix that costs more trust than the bare absence did.
///
/// The WINDOW does the rest of the work — it decides WHERE a gap has to fall,
/// which is the part that separates "on the charger all night" from "took it
/// off at lunch". A proportional gate on top of it reads well and is wrong:
/// the night window is deliberately wide enough to hold any bedtime, so a
/// third of it is nearly five hours, and the ordinary three-hour charge that
/// really did cost the night would be thrown away for being too short.
const int _kGapMinSec = 60 * 60;

/// THE MEASURED REASON A METRIC IS MISSING, when the wear record holds one.
///
/// [wear] is one or two `getDayWear` maps — two when the window crosses
/// midnight, because a night's gap starts on the evening BEFORE the day it is
/// filed under. Touching off-stretches are joined across that seam first, or a
/// band off from 11:20 PM to 2:14 AM would be two sub-threshold gaps meeting at
/// midnight instead of the one three-hour hole it was.
///
/// Each map's `segments` are `{on, start, end, len_min}`
/// over the OBSERVABLE day, so the leading and trailing holes are on the list
/// too — a night whose records begin at 9 am really does carry its 00:00–09:00
/// gap. Reads as a wear MEASUREMENT only when the key is there: an ABSENT
/// `segments` is "we never looked", and `[]` from an older bundle is not
/// "the band was never off your wrist" either, so both return null.
///
/// [fromSec]/[toSec] are the window the missing metric was read from. The gap
/// has to be the one that plausibly explains THAT window — a hole at 3 pm says
/// nothing about a night — and when none does, this returns null and the caller
/// says nothing extra rather than reaching for the nearest gap it can find.
String? wearGapWhy(
  List<Map<String, dynamic>?> wear, {
  required int fromSec,
  required int toSec,
}) {
  if (toSec <= fromSec) return null;
  final off = <List<int>>[];
  for (final w in wear) {
    final segs = w?['segments'];
    if (segs is! List) continue;
    for (final s in segs) {
      if (s is! Map || s['on'] != false) continue;
      final a = (s['start'] as num?)?.toInt(), b = (s['end'] as num?)?.toInt();
      if (a != null && b != null && b > a) off.add([a, b]);
    }
  }
  if (off.isEmpty) return null;
  off.sort((x, y) => x[0].compareTo(y[0]));
  final joined = <List<int>>[off.first];
  for (final o in off.skip(1)) {
    if (o[0] <= joined.last[1]) {
      joined.last[1] = math.max(joined.last[1], o[1]);
    } else {
      joined.add(o);
    }
  }
  int? bestStart, bestEnd;
  var best = 0;
  for (final o in joined) {
    final overlap = math.min<int>(o[1], toSec) - math.max<int>(o[0], fromSec);
    if (overlap < _kGapMinSec || overlap <= best) continue;
    best = overlap;
    bestStart = o[0];
    bestEnd = o[1];
  }
  if (bestStart == null || bestEnd == null) return null;
  // The stretch's OWN bounds, not the part of it inside the window: the gap is
  // a thing that happened, and clipping it to the question would report a
  // shorter absence than the one that was measured.
  return 'Your band was off your wrist ${_clock(bestStart)} – '
      '${_clock(bestEnd)}.';
}

String _clock(int epochSec) {
  final d = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);
  return formatMinuteOfDay(d.hour * 60 + d.minute);
}

/// Something unavailable or uncertain. WHAT is missing → WHY → WHAT FIXES IT.
///
/// This is the only correct rendering of an absent metric anywhere in the app.
/// Never an error, never a bare dash, never a zero.
/// A bar under a [StatusCard]'s body: what has been done of what is in
/// flight, with one line saying what the bar is a fraction OF. A null
/// [fraction] draws the moving bar of work under way with no count yet.
class StatusProgress {
  final double? fraction;
  final String line;
  const StatusProgress(this.fraction, this.line);
}

class StatusCard extends StatelessWidget {
  final String what, why, fix;
  final IconData icon;
  final VoidCallback? onFix;

  /// Progress of the thing the card says is happening. Null draws no bar,
  /// which every card had before; only a card backed by a real count or a
  /// real time window passes one.
  final StatusProgress? progress;

  /// Replaces the [icon] glyph — a small spinner in place of a static icon is
  /// the whole difference between "this is missing" and "this is happening",
  /// and the rest of the card (title, body, fix) is identical either way.
  final Widget? leading;

  const StatusCard(
    this.what,
    this.why, {
    super.key,
    this.fix = '',
    this.icon = LucideIcons.circleHelp,
    this.onFix,
    this.leading,
    this.progress,
  });

  /// One card for everything missing, not one card each: a partial night used
  /// to stack several and read as broken. Null when nothing is.
  static StatusCard? together(String title, List<StatusCard> cards,
          {String Function(String)? say}) =>
      cards.length < 2
          ? cards.firstOrNull
          : StatusCard(
              title,
              [
                // Translated part by part: the joined block matches no string.
                for (final s in cards)
                  [s.what, s.why, s.fix]
                      .where((t) => t.isNotEmpty)
                      .map((t) => say?.call(t) ?? t)
                      .map((t) => RegExp(r'[.!?。।]$').hasMatch(t) ? t : '$t.')
                      .join(' '),
              ].join('\n'),
              icon: LucideIcons.circleDashed,
            );

  /// Build straight from an abstention — turns the metric's own note into the
  /// honest three-part copy instead of a dash. Returns null when [m] actually
  /// has a value.
  ///
  /// THE PIPELINE'S REASON OUTRANKS THE SCREEN'S. [why] is a sentence written
  /// into a widget by someone who never saw the day, so it is the FALLBACK, not
  /// the answer: whenever the metric came back carrying a reason of its own,
  /// that reason is what renders. And when there is neither — no note, no
  /// [why] — the card says it does not know. It used to say "No measurement
  /// covering this period", which is a cause, and it was printed on days with
  /// 89 % wear and a scored night.
  /// [gap] is a MEASURED reason from the wear record — see [wearGapWhy]. It
  /// ranks between the two existing sources, which is the only place it can
  /// honestly sit: the pipeline saw the day and keeps the first sentence, so a
  /// gap is ADDED to it, while a [why] written into a widget by someone who
  /// never saw the day is replaced by the thing that was measured. Null gap
  /// leaves every existing card byte-identical. A need_baseline card leaves
  /// the gap out: what it is missing is more nights, not that stretch.
  static StatusCard? forMetric(
    String what,
    Metric? m, {
    String unit = 'nights',
    String why = '',
    String? gap,
  }) {
    if (m != null && !m.isEmpty) return null;
    final need = needMessageFromNote(m?.note, unit: unit);
    // A need_baseline note is rendered as the FIX ("Need 3 more nights"), so
    // its why stays the generic one — every other note is the why itself.
    final told = need == null ? whyFromNote(m?.note) : null;
    return StatusCard(
      what,
      told != null
          ? (gap == null ? told : '$told $gap')
          : (need == null ? gap : null) ??
              (why.isNotEmpty
                  ? why
                  : need != null
                      ? 'Not enough history yet to know what normal looks like for you.'
                      : 'No reason was recorded.'),
      fix: need ?? '',
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return MergeSemantics(
        child: Surface(
      elevation: 0,
      color: p.card2,
      onTap: onFix,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              leading ?? Icon(icon, size: 16, color: p.ink3),
              const SizedBox(width: S.x2),
              Expanded(
                child: Text(
                  uiText(c, what),
                  style: F.body.copyWith(
                    color: p.ink2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          // A card may be a title and an action with no body. That is the
          // minimal-text ideal, not a broken card — what it must never be is a
          // title alone, which is why `fix` and `why` cannot both be empty at
          // the call sites that matter.
          if (why.isNotEmpty) ...[
            const SizedBox(height: S.x2),
            Text(
              presentationText(AppLocalizations.of(c), why),
              style: F.cap.copyWith(color: p.ink3, height: 1.5),
            ),
          ],
          if (progress case final pr?) ...[
            const SizedBox(height: S.x3),
            Semantics(
              label: pr.line,
              value: pr.fraction == null
                  ? null
                  : '${(pr.fraction!.clamp(0, 1) * 100).round()}%',
              child: _Bar(frac: pr.fraction, color: C.blue, height: 6),
            ),
            const SizedBox(height: S.x2),
            // Already the bar's semantic label: read once, not twice.
            ExcludeSemantics(
              child: Text(
                pr.line,
                style: F.cap.copyWith(color: p.ink3),
              ),
            ),
          ],
          if (fix.isNotEmpty) ...[
            const SizedBox(height: S.x3),
            _Cta(
              presentationText(AppLocalizations.of(c), fix),
              // Advice is not a link, so it does not look like one.
              onFix == null ? p.ink2 : p.tint,
              arrow: onFix != null,
            ),
          ],
        ],
      ),
    ));
  }
}

// ══════════════════ G · DEEP DIVE ══════════════════
/// A gateway into serious data.
class DeepDiveCard extends StatelessWidget {
  final String label, value, unit, cta;
  final Widget? preview;
  final Color color;
  final VoidCallback? onTap;

  const DeepDiveCard(
    this.label,
    this.value,
    this.unit,
    this.cta,
    this.color, {
    super.key,
    this.preview,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Surface(
      onTap: onTap,
      semanticLabel: '$label, $value ${uiText(c, unit)}. $cta',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Same restack as TrendCard, for the same reason: `7h 42m` beside a
          // full-width label overflowed by 184 px at 3×.
          if (bigText(c))
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: F.cap.copyWith(color: p.ink2)),
                const SizedBox(height: S.x1),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: S.x1,
                  children: [
                    Text(value, style: F.n24.copyWith(color: p.ink)),
                    Text(uiText(c, unit), style: F.cap.copyWith(color: p.ink3)),
                  ],
                ),
              ],
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Same 50/50 split as above: Expanded and Flexible are both
                // flex: 1, so the reading started at the midpoint. Both
                // shrinkable with spaceBetween owning the gap anchors it.
                Flexible(
                  child: Text(
                    label,
                    style: F.cap.copyWith(color: p.ink2),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: S.x2),
                // One child, value and unit: as two, the free space also went
                // between them and the number stood alone in mid-card.
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(value,
                          style: F.n24.copyWith(color: p.ink), maxLines: 1),
                      const SizedBox(width: S.x1),
                      // The unit gives, not the number: "complete cycles" is
                      // the long half, and longer still in other languages.
                      Flexible(
                        child: Text(uiText(c, unit),
                            style: F.cap.copyWith(color: p.ink3)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          if (preview != null) ...[const SizedBox(height: S.x3), preview!],
          const SizedBox(height: S.x3),
          _Cta(cta, p.on(color)),
        ],
      ),
    );
  }
}

// ══════════════════ ROWS — for lists, not cards ══════════════════

/// A metric in a list: name, where it sits against your usual, and the value.
/// One thing to do or to know by: a coloured icon, its name, and the figure on
/// the right. The rows of Today's plan and of tonight.
class PlanRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label, value, sub;

  /// Reached: a green tick stands where the figure was.
  final bool done;
  final VoidCallback? onTap;

  const PlanRow(this.icon, this.color, this.label, this.value,
      {super.key, this.sub = '', this.done = false, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final large = bigText(c);
    final figure = Text(value,
        style: F.n17.copyWith(color: p.ink, fontWeight: FontWeight.w700));
    return Pressable(
      onTap: onTap,
      semanticLabel: [
        label,
        if (done) AppLocalizations.of(c)?.actionDone ?? 'Done',
        if (value.isNotEmpty) value,
        if (sub.isNotEmpty) sub,
      ].join('. '),
      // The label above says all of it.
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x2),
            child: Row(children: [
              Icon(icon, size: 20, color: p.on(color)),
              const SizedBox(width: S.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: F.body.copyWith(
                            color: p.ink, fontWeight: FontWeight.w600)),
                    if (large && value.isNotEmpty) figure,
                    if (sub.isNotEmpty)
                      Text(sub, style: F.cap.copyWith(color: p.ink3)),
                  ],
                ),
              ),
              if (!large && value.isNotEmpty) ...[
                const SizedBox(width: S.x3),
                figure,
              ],
              if (done) ...[
                const SizedBox(width: S.x2),
                Icon(LucideIcons.check, size: 20, color: p.on(C.green)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class MetricRow extends StatelessWidget {
  final String name, sub, value, unit;

  /// The reading on its own range. Null draws no track: a row with no usual
  /// range yet says nothing about one.
  final UsualMark? usual;

  final String? status;
  final VoidCallback? onTap;

  const MetricRow(
    this.name,
    this.value, {
    super.key,
    this.sub = '',
    this.unit = '',
    this.usual,
    this.status,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) => usual == null || bigText(c)
      ? _row(c, bigText(c))
      : LayoutBuilder(builder: (c, box) => _row(c, !_fits(c, box.maxWidth)));

  /// Whether the name keeps its words whole beside the track and the value: on
  /// a narrow phone a long word would break in the middle.
  bool _fits(BuildContext c, double width) {
    final figure = TextPainter(
      text: TextSpan(style: DefaultTextStyle.of(c).style, children: [
        TextSpan(text: value, style: _valueStyle),
        TextSpan(text: uiText(c, unit), style: F.cap),
      ]),
      textDirection: Directionality.of(c),
      textScaler: MediaQuery.textScalerOf(c),
    )..layout();
    final amount = math.max(_leastAmount, S.x3 + figure.width + 2);
    figure.dispose();
    return textFits(
        c, name, _nameStyle, width - S.x2 - UsualTrack.width - amount,
        lines: 2);
  }

  static const _leastAmount = 96.0;
  static final _nameStyle = F.body.copyWith(fontWeight: FontWeight.w600);
  static final _valueStyle = F.n17.copyWith(fontWeight: FontWeight.w700);

  /// [big] gives the value a line of its own.
  Widget _row(BuildContext c, bool big) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final displayUnit = uiText(c, unit);
    final usual = this.usual;
    // Inside the range the track says it; the words are for what left it.
    final out = usual != null && usual.side != Side.inside;
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: _nameStyle.copyWith(color: p.ink),
          maxLines: big ? null : 2,
          overflow: big ? null : TextOverflow.ellipsis,
        ),
        if (out)
          Text(usual.words(l),
              style: F.cap.copyWith(
                  color: usual.rising == Rising.neither
                      ? p.ink3
                      : usual.ink(p))),
        if (sub.isNotEmpty) Text(sub, style: F.cap.copyWith(color: p.ink3)),
      ],
    );
    final valueText = Text(
      value,
      style: _valueStyle.copyWith(color: p.ink),
      // At large text the value has a line of its own (see below), and a
      // value that is a WORD ('What applies to you' → a phrase) can still be
      // wider than that line. It wraps there rather than overflowing the row.
      maxLines: big ? null : 1,
      overflow: big ? null : TextOverflow.ellipsis,
    );
    final amount = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        // NOT Flexible on the one-line row: a truncated measurement is the one
        // thing this row must never show, so it is the name that gives way.
        if (big) Flexible(child: valueText) else valueText,
        if (unit.isNotEmpty) ...[
          const SizedBox(width: 2),
          Text(displayUnit, style: F.cap.copyWith(color: p.ink3)),
        ],
      ],
    );
    final said = status == null
        ? null
        : Text(
            status!,
            style: F.cap
                .copyWith(color: p.on(C.green), fontWeight: FontWeight.w600),
            textAlign: TextAlign.end,
          );
    return Pressable(
      onTap: onTap,
      // WHAT THE ROW SHOWS IS WHAT IT SAYS, in words where it draws.
      semanticLabel: [
        name,
        '$value $displayUnit'.trim(),
        ?status,
        if (usual != null) usual.words(l),
        if (sub.isNotEmpty) sub,
      ].join(', '),
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x2),
            child: big
                // A dense row cannot stay one line at accessibility sizes without
                // truncating the measurement, and a truncated measurement is
                // worse than a taller row.
                ? Row(children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title,
                          // No line for a value that is not there.
                          if (value.isNotEmpty ||
                              usual != null ||
                              said != null) ...[
                            const SizedBox(height: S.x1),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: S.x3,
                              runSpacing: S.x1,
                              children: [
                                if (value.isNotEmpty) amount,
                                if (usual != null) UsualTrack(usual),
                                ?said,
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ])
                // THE ROW RULE, and it holds for every label→value row in the
                // app: the name is the only flexible part, so the measurement
                // keeps its natural width and every row in a list ends on one
                // right edge. With a track the value has a least width, so the
                // tracks of a list stand in one column too.
                : Row(children: [
                    Expanded(child: title),
                    const SizedBox(width: S.x2),
                    if (usual != null) ...[
                      UsualTrack(usual),
                      ConstrainedBox(
                        constraints:
                            const BoxConstraints(minWidth: _leastAmount),
                        child: Padding(
                          padding:
                              const EdgeInsetsDirectional.only(start: S.x3),
                          child: amount,
                        ),
                      ),
                    ] else
                      amount,
                    if (said != null) ...[const SizedBox(width: S.x3), said],
                  ]),
          ),
        ),
      ),
    );
  }
}

/// Rows that belong together: one card, a hairline between each. THE list of
/// this app, so no screen draws its own.
class RowGroup extends StatelessWidget {
  final List<Widget> rows;
  const RowGroup(this.rows, {super.key});

  @override
  Widget build(BuildContext c) => rows.isEmpty
      ? const SizedBox.shrink()
      : Surface(
          pad: const EdgeInsets.symmetric(horizontal: S.x4),
          child: Column(children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) Divider(color: P.of(c).line, height: 1),
              row,
            ],
          ]),
        );
}

/// Related numbers that belong on one line, not in four cards.
class InlineMetrics extends StatelessWidget {
  /// Label, value, and the value's color when it is a series on a chart (null
  /// is plain ink).
  final List<(String, String, Color?)> items;
  final Object? section;
  const InlineMetrics(this.items, {super.key, this.section});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(
      children: [
        for (final e in items)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.$1, style: F.over.copyWith(color: p.ink3)),
                const SizedBox(height: S.x1),
                // scaleDown, NOT ellipsis. These are measurements sharing
                // one row, so the slot is a third of a card and a two-digit
                // fixture fits where a real one does not: at 2x text the
                // journey summary printed '+642…' and '−618…' where the
                // numbers are +642 m and −618 m. A shrunk measurement is
                // still the measurement; a truncated one is a different
                // number.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Slow(section: section, child: Figure(
                    e.$2,
                    style: F.n17.copyWith(
                        color: e.$3 == null ? p.ink : p.on(e.$3!)),
                    maxLines: 1,
                  ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ══════════════════ BEHAVIOURAL RULES ══════════════════

/// Recommendation → reason → action. Never a recommendation on its own; an
/// instruction the user cannot audit is an instruction they stop trusting.
class Recommendation extends StatelessWidget {
  final String rec, reason, action;
  final Color color;
  final VoidCallback? onTap;

  const Recommendation(
    this.rec,
    this.reason,
    this.action, {
    super.key,
    this.color = C.green,
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rec, style: F.t2.copyWith(color: p.ink)),
          const SizedBox(height: S.x2),
          Text(reason, style: F.body.copyWith(color: p.ink2, height: 1.5)),
          const SizedBox(height: S.x3),
          Row(
            children: [
              Flexible(
                child: Text(
                  action,
                  style: F.body.copyWith(
                    color: p.on(color),
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                ),
              ),
              const SizedBox(width: S.x1),
              Icon(LucideIcons.arrowRight, size: 15, color: p.on(color)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Current → target → the rate that connects them.
class GoalTrajectory extends StatelessWidget {
  final String label, current, target, rate;
  final double frac;
  final Color color;

  /// Which way the rate points. Purely presentational — the caller knows
  /// whether its own metric going down is good news.
  final bool rateDown;

  const GoalTrajectory(
    this.label,
    this.current,
    this.target,
    this.rate,
    this.frac,
    this.color, {
    super.key,
    this.rateDown = true,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = p.on(color);
    return Surface(
      semanticLabel:
          AppLocalizations.of(
            c,
          )?.supplementGoalSemantic(label, current, target, rate) ??
          '$label, $current toward $target. $rate',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: F.cap.copyWith(color: p.ink2)),
          const SizedBox(height: S.x3),
          // Wrap, not Row: at large text scales the goal label drops to its own
          // line rather than pushing the number off the card. A truncated
          // measurement is worse than a taller card.
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: S.x3,
            runSpacing: S.x1,
            children: [
              Text(current, style: F.n34.copyWith(color: p.ink)),
              Text(
                AppLocalizations.of(c)?.supplementGoalValue(target) ??
                    'Goal $target',
                style: F.cap.copyWith(color: p.ink3),
              ),
            ],
          ),
          const SizedBox(height: S.x3),
          _Bar(frac: frac, color: color),
          const SizedBox(height: S.x2),
          Row(
            children: [
              Icon(
                rateDown ? LucideIcons.trendingDown : LucideIcons.trendingUp,
                size: 14,
                color: ink,
              ),
              const SizedBox(width: S.x1),
              Flexible(
                child: Text(rate, style: F.cap.copyWith(color: ink)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A health observation that may deserve a clinician. Not gamification, not a
/// diagnosis — a statement of what was measured and what it might be worth.
class Observation extends StatelessWidget {
  final String headline, detail, advice;
  final VoidCallback? onTap;

  const Observation(
    this.headline,
    this.detail, {
    super.key,
    this.advice = '',
    this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = p.on(C.orange);
    return Pressable(
      onTap: onTap,
      semanticLabel:
          (AppLocalizations.of(
                    c,
                  )?.supplementObservationSemantic(headline, detail, advice) ??
                  'Health observation. $headline. $detail. $advice')
              .trim(),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(S.x4),
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: R.rLg,
          border: Border(left: BorderSide(color: ink, width: 3)),
          boxShadow: p.el(1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.stethoscope, size: 15, color: ink),
                const SizedBox(width: S.x2),
                Flexible(
                  child: Text(
                    uiText(c, 'HEALTH OBSERVATION'),
                    style: F.over.copyWith(color: ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: S.x3),
            Text(
              headline,
              style: F.body.copyWith(
                color: p.ink,
                fontWeight: FontWeight.w600,
                height: 1.45,
              ),
            ),
            const SizedBox(height: S.x2),
            Text(detail, style: F.cap.copyWith(color: p.ink2, height: 1.5)),
            if (advice.isNotEmpty) ...[
              const SizedBox(height: S.x2),
              Text(advice, style: F.cap.copyWith(color: p.ink3, height: 1.5)),
            ],
            if (onTap != null) ...[
              const SizedBox(height: S.x3),
              _Cta(uiText(c, 'View data'), ink),
            ],
          ],
        ),
      ),
    );
  }
}

/// Consistency: "18 of 24 days". It cannot reset to zero, so a missed day costs
/// a day rather than costing everything. The activity streak is a separate
/// widget; see ui2/README.md.
class Consistency extends StatelessWidget {
  final int have, of;
  final String label;
  final Color color;

  /// What the segments COUNT. Days for a habit, doses for a medication — the
  /// adherence card fed this a dose count while the widget printed "of N days"
  /// and drew one segment per day, so 10 of 14 doses read as 10 of 14 days.
  final String unit;

  const Consistency(this.have, this.of, this.label, this.color,
      {super.key, this.unit = 'days',
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final n = of <= 0 ? 0 : of;
    return Semantics(
      label:
          '${presentationText(AppLocalizations.of(c), '$have of $n $unit')}. $label',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: S.x1,
            children: [
              Text('$have', style: F.n24.copyWith(color: p.ink)),
              Text(
                consistencyOf(AppLocalizations.of(c), n, unit),
                style: F.cap.copyWith(color: p.ink3),
              ),
            ],
          ),
          const SizedBox(height: S.x2),
          Row(
            children: [
              for (var i = 0; i < n; i++)
                Expanded(
                  child: Container(
                    margin: EdgeInsets.only(right: i == n - 1 ? 0 : 2),
                    height: 6,
                    decoration: BoxDecoration(
                      color: i < have ? p.on(color) : p.track,
                      borderRadius: const BorderRadius.all(Radius.circular(2)),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: S.x2),
          Text(label, style: F.cap.copyWith(color: p.ink3)),
        ],
      ),
    );
  }
}

// ══════════════════ FORM INPUT ══════════════════

/// What a typed number actually was. THREE answers, not two.
///
/// Every form in the app folded "nothing typed" and "cannot read that" into
/// the same null and then saved: a weight typed as "78 kg" cleared the stored
/// weight, an energy typed as "1,200" turned a costed meal into an uncosted
/// occasion, and a lab value with its unit on it dropped the whole result —
/// each of them under a screen that closed as if it had saved.
///
/// Nothing here guesses. A decimal comma is read only where it cannot be a
/// thousands separator ("4,5"); "1,200" is 1.2 to half of Europe and 1200 to
/// the other half, so it is [bad] and the user is asked, never averaged into a
/// number they did not type. See [parseTypedNumber].
class Typed {
  const Typed._(this.value, this.bad);

  /// The parsed number, or null when the field was left blank.
  final double? value;

  /// Something was typed and it is not a number. Never save one of these.
  final bool bad;

  bool get blank => value == null && !bad;

  static Typed of(String text) {
    final s = text.trim();
    if (s.isEmpty) return const Typed._(null, false);
    final v = parseTypedNumber(s);
    return v == null ? const Typed._(null, true) : Typed._(v, false);
  }
}

/// Say what could not be read, naming the fields. One line, no ceremony —
/// the point is that the form stops instead of saving a hole.
void sayUnreadable(BuildContext c, List<String> fields) {
  if (fields.isEmpty) return;
  ScaffoldMessenger.of(c).showSnackBar(
    SnackBar(
      content: Text(
        fields.length == 1
            ? AppLocalizations.of(
                    c)?.supplementUnreadableField(fields.first) ??
                  '${fields.first} is not a number. Nothing was saved.'
            : AppLocalizations.of(
                    c,
                  )?.supplementUnreadableFields(fields.join(', ')) ??
                  '${fields.join(', ')} are not numbers. Nothing was saved.',
      ),
    ),
  );
}

/// Say which fields hold a number that cannot be a real body — a birth year
/// in the age box, feet.inches in an inches box. Same contract as
/// [sayUnreadable]: the form stops and nothing is saved.
void sayImplausible(BuildContext c, List<String> fields) {
  if (fields.isEmpty) return;
  final joined = fields.join(', ');
  ScaffoldMessenger.of(c).showSnackBar(
    SnackBar(
      content: Text(
        AppLocalizations.of(c)?.profileImplausibleFields(joined) ??
            'Check $joined: out of range, so nothing was saved.',
      ),
    ),
  );
}

/// The small ⓘ that keeps an explanation one tap away instead of on the page.
/// [body] opens in a sheet.
class InfoButton extends StatelessWidget {
  final String title, body;
  const InfoButton(this.title, this.body, {super.key});

  @override
  Widget build(BuildContext c) => Pressable(
        semanticLabel:
            AppLocalizations.of(c)?.infoAbout(title) ?? 'About: $title',
        onTap: () => showInfo(c, title: title, body: body),
        child: Icon(LucideIcons.info, size: 17, color: P.of(c).ink3),
      );
}

/// An explanation in a sheet. True only when [action] was pressed, so a caller
/// can require the text to be seen before something turns on.
Future<bool> showInfo(
  BuildContext c, {
  required String title,
  required String body,
  String? action,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: c,
    isScrollControlled: true,
    sheetAnimationStyle: sheetMotion(c),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(R.xxl)),
    ),
    builder: (s) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(S.x5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: F.head.copyWith(color: P.of(s).ink)),
            const SizedBox(height: S.x2),
            Text(body,
                style: F.body.copyWith(color: P.of(s).ink2, height: 1.5)),
            const SizedBox(height: S.x5),
            BigButton(
              action ?? AppLocalizations.of(s)?.coachChatgptGotIt ?? 'Got it',
              soft: action == null,
              onTap: () => Navigator.of(s).pop(action != null),
            ),
          ],
        ),
      ),
    ),
  );
  return ok ?? false;
}

/// The one destructive confirm. Names what goes and what stays, and there is
/// no undo behind any caller of it.
///
/// On-system rather than an `AlertDialog`: this package bans `fontSize:` and
/// `Colors.white` in its own tests and a Material dialog smuggles both in.
Future<bool> confirmRemove(
  BuildContext c, {
  required String title,
  required String body,
  String? remove,
  String? keep,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: c,
    isScrollControlled: true,
    sheetAnimationStyle: sheetMotion(c),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(R.xxl)),
    ),
    builder: (s) => SafeArea(
      child: SingleChildScrollView(
       child: Padding(
        padding: const EdgeInsets.all(S.x5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: F.head.copyWith(color: P.of(s).ink)),
            const SizedBox(height: S.x2),
            Text(body, style: F.cap.copyWith(color: P.of(s).ink2, height: 1.5),
              ),
            const SizedBox(height: S.x5),
            BigButton(
              remove != null
                  ? uiText(s, remove)
                  : AppLocalizations.of(s)?.voiceCuesRemove ?? 'Remove',
              danger: true,
              onTap: () => Navigator.of(s).pop(true),
            ),
            const SizedBox(height: S.x3),
            BigButton(
              keep != null
                  ? uiText(s, keep)
                  : AppLocalizations.of(s)?.confirmKeepIt ?? 'Keep it',
              soft: true,
              onTap: () => Navigator.of(s).pop(false),
            ),
          ],
        ),
       ),
      ),
    ),
  );
  return ok == true;
}

/// A few mutually exclusive choices as equal-width tiles on one row — the
/// sex picker in onboarding and in Edit profile. The outline says which is
/// picked; [Semantics.selected] says it to a screen reader.
/// Labels wrap inside their tile rather than pushing the row wider.
class ChoiceTiles<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T? selected;
  final ValueChanged<T> onPick;

  const ChoiceTiles({
    super.key,
    required this.options,
    required this.selected,
    required this.onPick,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget tile(int i) {
      final (key, label) = options[i];
      final on = key == selected;
      return Semantics(
        selected: on,
        child: Pressable(
          onTap: () {
            if (!on) tick();
            onPick(key);
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            alignment: Alignment.center,
            padding: const EdgeInsets.all(S.x2),
            decoration: p.tile(on),
            child: Text(label,
                textAlign: TextAlign.center,
                style: F.chip.copyWith(color: p.choiceInk(on))),
          ),
        ),
      );
    }

    return LayoutBuilder(builder: (c, k) {
      final width =
          (k.maxWidth - S.x2 * (options.length - 1)) / options.length - S.x4;
      // Large text: a word never breaks in the middle, so the tiles stack.
      if (options.any((o) => !textFits(c, o.$2, F.chip, width, lines: 9))) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: S.x2,
          children: [for (var i = 0; i < options.length; i++) tile(i)],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: S.x2,
          children: [
            for (var i = 0; i < options.length; i++) Expanded(child: tile(i)),
          ],
        ),
      );
    });
  }
}

// ══════════════════ CHROME ══════════════════

/// Contextual sub-navigation inside a domain. Never a bottom tab — the bottom
/// bar has five destinations and will not grow a sixth.
class SubTabs extends StatefulWidget {
  final List<String> items;
  final int index;
  final ValueChanged<int> onTap;

  /// Indices that are shown but not tappable — a device that physically cannot
  /// supply this metric (final-plan §6.3). Drawn, because an option that
  /// silently is not there is the thing users hunt for; untappable, because
  /// there is nothing behind it.
  final Set<int> disabled;

  const SubTabs(
    this.items,
    this.index,
    this.onTap, {
    super.key,
    this.disabled = const {},
  });

  @override
  State<SubTabs> createState() => _SubTabsState();
}

class _SubTabsState extends State<SubTabs> {
  final _keys = <int, GlobalKey>{};
  final _scroll = ScrollController();

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final selected = _keys[widget.index]?.currentContext?.findRenderObject();
      if (selected != null) {
        final viewport = RenderAbstractViewport.maybeOf(selected);
        if (viewport == null) return;
        final position = _scroll.position;
        final offset = viewport
            .getOffsetToReveal(selected, 0.4, axis: Axis.horizontal)
            .offset
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        // The trailing pad alone is no reason to scroll: a row that fits stays
        // at its start, or its first chip shows cut off.
        _scroll.jumpTo(position.maxScrollExtent <= S.x10 ? 0 : offset);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  // Chip widths follow the text scale; re-reveal only when it changes.
  TextScaler? _scaler;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = MediaQuery.textScalerOf(context);
    if (_scaler != null && _scaler != s) _reveal();
    _scaler = s;
  }

  // Parents rebuild the items list on every setState, so compare contents:
  // an identity check would snap the row back under the user's finger.
  @override
  void didUpdateWidget(SubTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index ||
        !listEquals(oldWidget.items, widget.items)) {
      _reveal();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final items = widget.items;
    // Up to four short ones are one control; more, or longer, scroll as chips.
    return items.length > 4
        ? _chips(p)
        : LayoutBuilder(builder: (c, k) {
            final cell = (k.maxWidth - 6) / items.length - S.x3;
            return items.any((s) => !textFits(c, s, F.chip, cell))
                ? _chips(p)
                : _joined(p);
          });
  }

  Widget _joined(P p) {
    final items = widget.items;
    final at = widget.index;
    return Container(
      height: MediaQuery.textScalerOf(context).scale(S.tap),
      // Clear of the header it mostly stands under.
      margin: const EdgeInsets.only(top: 5),
      // The tabs fill the height, so each is easy to hit; the shape is smaller.
      child: Stack(fit: StackFit.expand, children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: DecoratedBox(
              decoration: BoxDecoration(color: p.second, borderRadius: R.rPill)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
          child: AnimatedAlign(
            duration: motion(context, Motion.base),
            curve: Curves.easeOutCubic,
            alignment: AlignmentDirectional(
                items.length < 2 ? 0 : 2 * at / (items.length - 1) - 1, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / items.length,
              heightFactor: 1,
              child: DecoratedBox(decoration: p.lifted(slider: true)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: Row(children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: _tab(
                    i,
                    Text(items[i],
                        maxLines: 1,
                        style: F.chip.copyWith(color: _ink(p, i)))),
              ),
          ]),
        ),
      ]),
    );
  }

  Color _ink(P p, int i) => widget.disabled.contains(i)
      ? p.ink3
      : p.choiceInk(i == widget.index);

  /// The selected one differs only by how it looks, so a screen reader needs
  /// the flag to say which range or section is showing.
  Widget _tab(int i, Widget child, {Key? key}) {
    final off = widget.disabled.contains(i);
    return Semantics(
      selected: i == widget.index && !off,
      inMutuallyExclusiveGroup: true,
      child: Pressable(
        key: key,
        onTap: off
            ? null
            : () {
                if (i != widget.index) tick();
                widget.onTap(i);
              },
        // `Pressable` drops `Semantics(button: true)` when `onTap` is null, so
        // without this a screen reader announced a disabled tab exactly like a
        // working one.
        semanticLabel: off
            ? (AppLocalizations.of(context)
                    ?.supplementUnavailable(widget.items[i]) ??
                '${widget.items[i]}, unavailable')
            : null,
        child: child,
      ),
    );
  }

  Widget _chips(P p) {
    final items = widget.items;
    return SizedBox(
      height: MediaQuery.textScalerOf(context).scale(S.tap),
      // The fifth tab is off the edge on every phone we ship to — at 360 pt
      // it is entirely off-screen in both tab sets, and above 1.0x text every
      // set overflows even a 430 pt screen. ScrollHint draws nothing at all
      // while the row fits, and scales with how much is left to scroll.
      child: ScrollHint(
        pad: S.x10,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(right: S.x10),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(width: S.x2),
                _tab(
                  i,
                  key: _keys.putIfAbsent(i, () => GlobalKey()),
                  AnimatedContainer(
                    duration: motion(context, Motion.base),
                    constraints: const BoxConstraints(minWidth: S.tap),
                    padding: const EdgeInsets.symmetric(horizontal: S.x3),
                    alignment: Alignment.center,
                    // A disabled one has no pill at all, so it does not look
                    // like a button that ignores you.
                    decoration: widget.disabled.contains(i)
                        ? const BoxDecoration(borderRadius: R.rPill)
                        : p.choice(i == widget.index),
                    child: Text(items[i],
                        style: F.chip.copyWith(color: _ink(p, i))),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ScreenTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const ScreenTitle(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext c) {
    final text = Text(title, style: F.t1.copyWith(color: P.of(c).ink));
    return Padding(
      // No space of its own above or behind the buttons: with the page's
      // [S.x4] they stand where [TabHeader] puts them.
      padding: const EdgeInsets.fromLTRB(S.x1, 0, 0, S.x5),
      child: trailing != null && bigText(c)
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Align(
                  alignment: AlignmentDirectional.centerEnd, child: trailing),
              const SizedBox(height: S.x2),
              text,
            ])
          // A Wrap, so the buttons drop under a title that needs the line: a
          // long translation pushed 'Aktivit…' off beside two of them.
          : Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: S.x3,
              runSpacing: S.x1,
              children: [text, ?trailing],
            ),
    );
  }
}

/// The top of every tab: the day on the left, which opens the calendar when
/// there is another day to go to, and the controls on the right. Under it the
/// tab's own [line]: a greeting, or its name. One widget, so everything keeps
/// one place when the tab changes; the list under it must add no top padding
/// of its own.
///
/// The header keeps one height whatever it says, so a past day, a long name or
/// news about the band never moves the page. A line too long for the width
/// gives way to the first of [shorts] that fits, and shrinks last.
class TabHeader extends StatelessWidget {
  final String day;
  final VoidCallback? onTap;

  /// What a screen reader says for the day's button.
  final String? tapLabel;
  final Widget actions;
  final String line;

  /// [line] in fewer words, longest first.
  final List<String> shorts;

  /// One quiet line under [line], and what stands at the end of [line], under
  /// the [actions]. Large text gives each a line of its own.
  final Widget? status, end;

  /// False keeps the place of [status] and [end] without showing them: they
  /// are about now, and the day is not.
  final bool now;
  const TabHeader(this.day,
      {super.key,
      required this.line,
      required this.actions,
      this.onTap,
      this.tapLabel,
      this.shorts = const [],
      this.status,
      this.end,
      this.now = true});

  Widget _held(BuildContext c, TextStyle style, Widget child) => SizedBox(
        height: _lineOf(c, style),
        child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: child),
      );

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final big = bigText(c);
    final said = F.head.copyWith(color: p.ink2, fontWeight: FontWeight.w500);
    final Widget name = _held(
      c,
      F.t2,
      Row(mainAxisSize: MainAxisSize.min, children: [
        Text(day, maxLines: 1, style: F.t2.copyWith(color: p.ink)),
        if (onTap != null) ...[
          const SizedBox(width: 6),
          Icon(LucideIcons.chevronDown, size: 18, color: p.ink2),
        ],
      ]),
    );
    // The day, the controls and the line are read one by one.
    final actions = Semantics(
        container: true, explicitChildNodes: true, child: this.actions);
    final button = Semantics(
      container: true,
      header: true,
      child: onTap == null
          ? name
          : Pressable(
              onTap: onTap,
              semanticLabel: tapLabel,
              child: ExcludeSemantics(excluding: tapLabel != null, child: name)),
    );
    Widget? shown(Widget? child) => child == null
        ? null
        : Visibility(
            visible: now,
            maintainState: true,
            maintainAnimation: true,
            maintainSize: true,
            child: child);
    final status = shown(this.status), end = shown(this.end);
    final greeting = LayoutBuilder(
      builder: (c, box) => _held(
        c,
        F.head,
        Text(
            [line, ...shorts].firstWhere(
                (text) => textFits(c, text, said, box.maxWidth),
                orElse: () => shorts.lastOrNull ?? line),
            maxLines: 1,
            style: said),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(S.x1, S.x4, 0, S.x3),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Large text gives the day a line of its own. The buttons stay on top.
        if (big) ...[
          Align(alignment: AlignmentDirectional.centerEnd, child: actions),
          Align(alignment: AlignmentDirectional.centerStart, child: button),
        ] else
          Row(children: [
            Expanded(
                child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: button)),
            const SizedBox(width: S.x3),
            actions,
          ]),
        const SizedBox(height: 2),
        if (big || end == null)
          greeting
        else
          Row(children: [
            Expanded(child: greeting),
            const SizedBox(width: S.x3),
            end,
          ]),
        if (status != null) ...[const SizedBox(height: 2), status],
        if (big && end != null) ...[const SizedBox(height: S.x1), end],
      ]),
    );
  }
}

double _lineOf(BuildContext c, TextStyle s) =>
    MediaQuery.textScalerOf(c).scale(s.fontSize! * s.height!);

/// Whether [text] takes [lines] of [width] with every word whole, at this
/// reader's text size.
bool textFits(BuildContext c, String text, TextStyle style, double width,
    {int lines = 1}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: DefaultTextStyle.of(c).style.merge(style)),
    textDirection: Directionality.of(c),
    textScaler: MediaQuery.textScalerOf(c),
    maxLines: lines,
  )..layout(maxWidth: lines == 1 ? double.infinity : width);
  final fits = lines == 1
      ? painter.width <= width
      : !painter.didExceedMaxLines && painter.minIntrinsicWidth <= width;
  painter.dispose();
  return fits;
}

/// Something waits for an answer behind this control. The words are on the
/// control itself; this is only the mark.
class ReviewDot extends StatelessWidget {
  const ReviewDot({super.key});

  @override
  Widget build(BuildContext c) => Container(
        width: 8,
        height: 8,
        decoration:
            BoxDecoration(color: P.of(c).fill(C.red), shape: BoxShape.circle),
      );
}

/// A small labelled chip. Status, tag, category.
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  final bool wrap;

  const Pill(this.text, this.color, {super.key, this.icon, this.wrap = false});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return _pill(text, p.on(color), F.cap.copyWith(fontWeight: FontWeight.w600),
        BoxDecoration(color: p.wash(color), borderRadius: R.rPill),
        const EdgeInsets.symmetric(horizontal: S.x3, vertical: 5),
        icon: icon, wrap: wrap);
  }
}

Widget _pill(String text, Color ink, TextStyle style, Decoration box,
        EdgeInsets pad, {IconData? icon, bool wrap = false}) =>
    Container(
      padding: pad,
      decoration: box,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: ink),
            const SizedBox(width: S.x1),
          ],
          Flexible(
            child: Text(
              text,
              style: style.copyWith(color: ink),
              maxLines: wrap ? null : 1,
              overflow: wrap ? TextOverflow.visible : TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

/// A small chip that turns a choice on or off.
class PickPill extends StatelessWidget {
  final String text;
  final bool picked;
  final VoidCallback onTap;
  const PickPill(this.text,
      {super.key, required this.picked, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return MergeSemantics(
      child: Semantics(
        selected: picked,
        child: Pressable(
          onTap: () {
            tick();
            onTap();
          },
          child: _pill(text, p.choiceInk(picked), F.chip, p.choice(picked),
              const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              icon: picked ? LucideIcons.check : null),
        ),
      ),
    );
  }
}

/// The button of a page: as wide as the cards, or as its words inside one.
/// [soft] is the second choice; with [danger] its words are red. [danger] alone
/// is the last step before something is gone.
class BigButton extends StatelessWidget {
  final String label;
  final bool soft, danger;

  /// Shows a small spinner beside the label (work in progress).
  final bool busy;
  final VoidCallback? onTap;

  /// What a tap does while [onTap] is null because the page still misses
  /// something: show what. Without it a waiting button ignores the finger.
  final VoidCallback? missing;

  const BigButton(
    this.label, {
    super.key,
    this.soft = false,
    this.danger = false,
    this.busy = false,
    this.onTap,
    this.missing,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final off = onTap == null && !busy;
    final kind = soft
        ? ButtonKind.second
        : danger
            ? ButtonKind.danger
            : ButtonKind.main;
    final ink = soft && danger && !off
        ? p.removing
        : p.buttonInk(kind, off: off);
    final inCard = c.findAncestorWidgetOfExactType<Surface>() != null;
    return Align(
      heightFactor: 1,
      child: Pressable(
        onTap: switch ((onTap, missing)) {
          (final go?, _) => () {
              switch (kind) {
                case ButtonKind.main:
                  HapticFeedback.lightImpact();
                case ButtonKind.danger:
                  HapticFeedback.warningNotification();
                case ButtonKind.second:
              }
              go();
            },
          (_, final show?) when !busy => () {
              buzzNotYet();
              show();
            },
          _ => null,
        },
        child: Container(
          // Minimums, never a fixed size: large text needs a taller pill.
          constraints: inCard
              ? const BoxConstraints(minWidth: 112, minHeight: 42)
              : const BoxConstraints(minWidth: double.infinity, minHeight: 54),
          // The spinner takes its room from the sides, so nothing jumps.
          padding: EdgeInsets.symmetric(
              horizontal: busy ? S.x5 - 11 : S.x5, vertical: 9),
          decoration: p.button(kind, off: off),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy) ...[
                SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator.adaptive(
                      strokeWidth: 2,
                      // iOS colors its ticks with this one.
                      backgroundColor: onApple(c) ? ink : null,
                      valueColor: AlwaysStoppedAnimation(ink)),
                ),
                const SizedBox(width: S.x2),
              ],
              Flexible(
                child: Text(
                  label,
                  style: inCard
                      ? F.body.copyWith(color: ink, fontWeight: FontWeight.w600)
                      : F.head.copyWith(color: ink, fontWeight: FontWeight.w600),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a waiting [BigButton] still needs. [PointAtState.point] brings [child]
/// into view and shakes it once; with reduced motion it only comes into view.
///
/// `BigButton(..., missing: () => _key.currentState?.point())`
class PointAt extends StatefulWidget {
  final Widget child;
  const PointAt({required GlobalKey<PointAtState> super.key, required this.child});

  @override
  State<PointAt> createState() => PointAtState();
}

class PointAtState extends State<PointAt> with SingleTickerProviderStateMixin {
  late final _shake = AnimationController(vsync: this, duration: Motion.shake);

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  void point() {
    Scrollable.ensureVisible(context,
        alignment: .3, duration: motion(context, Motion.slow));
    if (Motion.enabled(context)) _shake.forward(from: 0);
  }

  @override
  Widget build(BuildContext c) => AnimatedBuilder(
        animation: _shake,
        // Three swings that die out; still at both ends.
        builder: (_, child) => Transform.translate(
            offset: Offset(
                math.sin(_shake.value * 6 * math.pi) * 6 * (1 - _shake.value),
                0),
            child: child),
        child: widget.child,
      );
}

/// The round face of a header button: back, close, add.
class RoundMark extends StatelessWidget {
  final IconData icon;
  final double size;
  const RoundMark(this.icon, {super.key, this.size = 21});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      width: S.tap,
      height: S.tap,
      decoration: p.lifted(),
      child: Icon(icon, size: size, color: p.ink),
    );
  }
}

/// Minus and plus in one capsule.
class StepPair extends StatelessWidget {
  final Widget less, more;
  const StepPair(this.less, this.more, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return DecoratedBox(
      decoration: p.button(ButtonKind.second),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        less,
        Container(width: 1, height: 16, color: p.ink.withValues(alpha: .12)),
        more,
      ]),
    );
  }
}

/// Details most people never need: one quiet line that opens in place.
class Disclosure extends StatefulWidget {
  final String label;
  final List<Widget> children;
  const Disclosure(this.label, this.children, {super.key});

  @override
  State<Disclosure> createState() => _DisclosureState();
}

class _DisclosureState extends State<Disclosure> {
  bool _open = false;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        expanded: _open,
        child: Pressable(
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: S.x3),
            child: Row(children: [
              Expanded(
                child:
                    Text(widget.label, style: F.body.copyWith(color: p.ink2)),
              ),
              Icon(_open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: 18, color: p.ink3),
            ]),
          ),
        ),
      ),
      if (_open) ...widget.children,
    ]);
  }
}

// ══════════════════ CHART FRAME ══════════════════
/// Everything a chart needs in order to be read: what it is, what it is
/// measured in, what the heights mean, what the colours mean, and what the
/// horizontal axis covers.
///
/// A painter draws a shape. The shape is only information once something says
/// `bpm` next to it and puts a `56` beside a gridline, and until this existed
/// lib/ui2 drew forty charts and printed neither. The rules it enforces:
///
///   • THE UNIT IS ALWAYS IN THE HEADER. Not in a caption under the card, not
///     implied by the metric name. [unit] is required, and there is no variant
///     without it.
///   • THE LABELS AND THE CURVE SHARE ONE [AxisSpec]. Pass the same instance to
///     [yAxis] and to the painter (`LineChart(d, colour, axis: spec)`). The
///     frame prints [AxisSpec.format] at each gridline and the painter maps
///     values through [AxisSpec.t], so they cannot disagree. A painter left to
///     auto-scale is a chart whose gridlines are decoration.
///   • ABSENCE IS NOT AN EMPTY AXIS. Pass [empty] — normally `const NoData()` —
///     when there is no series. The frame keeps the title and the unit and
///     drops the axis entirely, because an axis with nothing on it reads as a
///     measurement of zero.
///   • MORE THAN ONE COLOUR MEANS A [legend]. `Hypnogram.legend` and
///     `IntervalLadder.legend` are derived from the painters' own palettes — pass those rather than
///     retyping them, so a recolour can never orphan its key.
///
/// [xLabels] are laid out first-flush-left, last-flush-right and the rest
/// centred, on cells that line up with the data: with three labels they mark
/// the start, middle and end of what is actually drawn. They must describe the
/// range on screen — a fixed `['30 days ago', '15', 'Today']` under a
/// seven-day window is worse than no labels at all.
class ChartFrame extends StatelessWidget {
  final String title;
  final Object? section;

  /// False when the card's own headline already names the chart. The title and
  /// unit are still spoken.
  final bool header;

  /// `bpm`, `ms`, `min`, `°`. Drawn with the title.
  final String unit;

  /// The painter, normally a `CustomPaint(size: Size.infinite, painter: …)`.
  final Widget child;

  /// Plot height in logical pixels. Text scale does not stretch it; the tick
  /// labels thin themselves instead (see the note in `build`).
  final double height;

  final AxisSpec? yAxis;
  final List<String> xLabels;

  /// What [child] itself keeps beside its plot, such as a column of lane
  /// names: [xLabels] stay under the plot.
  final EdgeInsets xInsets;

  /// One label per bar: each sits under the middle of its slot. A line's end
  /// points are on the edges, and so are its end labels.
  final bool xSlots;

  /// The last label is today: drawn in ink over the quiet ones.
  final bool xToday;
  final List<(String, Color)> legend;
  final String? footnote;

  /// The series behind [child], for the SPOKEN version of the chart. A painter
  /// is a picture and a picture has no screen-reader form, so before this a
  /// fully-specified frame read out its title, its unit and then the three bare
  /// axis tick numbers — and not one value from the data.
  ///
  /// Pass the same list the painter draws. The frame says the latest value,
  /// the range and which way it moved; it never reads thirty numbers aloud.
  /// Empty means the chart genuinely has no series to summarise (a hypnogram,
  /// a route), and the legend and x range carry it instead.
  final List<double?> series;

  /// Non-null means THERE IS NO DATA: rendered in place of the plot, axis and
  /// x-labels. `const NoData()` is the house form.
  final Widget? empty;

  /// Vertical marks at 0…1 across the plot. NOT data — a mark says the days
  /// either side of it are not strictly comparable, and the only thing that can
  /// say WHY is [footnote], which is also the mark's only screen-reader form.
  /// Pass one without the other and the picture gains a line nobody can read.
  ///
  /// Drawn dotted, in the axis's own muted ink, so it can never be mistaken for
  /// a measured line. It does not take taps.
  final List<double> xMarks;

  /// Your usual range, drawn behind [child] on [yAxis] and spoken as part of
  /// the summary. Ignored without a [yAxis]: a band needs the scale it sits on.
  /// Build the axis with [UsualRange.axis] so the band is always on screen.
  final UsualRange? band;

  /// The band's ink. Defaults to a wash of the muted ink.
  final Color? bandColor;

  const ChartFrame({
    super.key,
    required this.title,
    this.header = true,
    this.section,
    required this.unit,
    required this.child,
    this.height = 120,
    this.yAxis,
    this.xLabels = const [],
    this.xInsets = EdgeInsets.zero,
    this.xSlots = false,
    this.xToday = false,
    this.legend = const [],
    this.footnote,
    this.empty,
    this.series = const [],
    this.xMarks = const [],
    this.band,
    this.bandColor,
  });

  /// Width and height of [s] as it will actually be laid out — including the
  /// user's text scale. Estimating this from a character count is how axis
  /// gutters end up clipping `7h 30m` at 2× on exactly the devices whose
  /// owners chose 2× because they need it.
  static Size _measure(String s, TextStyle st, TextScaler sc, TextDirection d) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: st),
      textDirection: d,
      textScaler: sc,
      maxLines: 1,
    )..layout();
    final size = tp.size;
    tp.dispose();
    return size;
  }

  /// The chart in a sentence: what it ends on, what it spanned, and which way
  /// it went. Null when there is nothing to say.
  ///
  /// A summary, deliberately — not a reading of the series. Thirty numbers read
  /// aloud is the same non-information as a picture, and a screen reader cannot
  /// skim. The shape and the extremes are what a sighted glance takes from it,
  /// so they are what this says.
  String? _spoken(BuildContext c) {
    final l = AppLocalizations.of(c);
    // No plot, nothing to summarise. The [empty] child says why in the
    // caller's own words and is left in the tree to say it — a 'No data' here
    // would be a second, blunter announcement of the same absence.
    if (empty != null) return null;
    final v = [
      for (final x in series)
        if (x != null && x.isFinite) x,
    ];
    if (v.isEmpty) return null;
    final fmt = yAxis?.format ?? axisFixedOrInt;
    var lo = v.first, hi = v.first;
    for (final x in v) {
      if (x < lo) lo = x;
      if (x > hi) hi = x;
    }
    final last = v.last;
    // No unit here: the sentence has already said "measured in $unit", and a
    // formatter like [axisHm] writes its own — which is how this read out
    // "Latest 7h 42m min".
    final parts = [
      l?.supplementChartLatest(presentationText(l, fmt(last))) ??
          'Latest ${fmt(last)}',
    ];
    if (v.length > 1) {
      if (hi > lo) {
        parts.add(
          l?.supplementChartRange(
                presentationText(l, fmt(lo)),
                presentationText(l, fmt(hi)),
              ) ??
              'ranging ${fmt(lo)} to ${fmt(hi)}',
        );
      }
      final delta = last - v.first;
      // A move smaller than a twentieth of the range is not a direction.
      final noise = (hi - lo) / 20;
      parts.add(
        delta.abs() <= noise
            ? l?.supplementChartSteady(v.length) ??
                  'roughly level across ${v.length} readings'
            : l?.supplementChartChange(
                    uiText(c, delta > 0 ? 'up' : 'down'),
                    presentationText(l, fmt(delta.abs())),
                    v.length,
                  ) ??
                  '${delta > 0 ? 'up' : 'down'} ${fmt(delta.abs())} '
                  'across ${v.length} readings',
      );
    }
    return parts.join(', ');
  }

  Widget _header(BuildContext c, P p, bool stacked) {
    final name = Text(
      title,
      style: F.cap.copyWith(color: p.ink, fontWeight: FontWeight.w600),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final measure = Text(
      uiText(c, unit),
      style: F.over.copyWith(color: p.ink3),
    );
    if (!stacked) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: name),
          const SizedBox(width: S.x2),
          measure,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [name, measure],
    );
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final scaler = MediaQuery.textScalerOf(c);
    final dir = Directionality.of(c);
    // ink3 is the muted token that is *solved* to 4.5:1 on every surface — the
    // axis is the smallest type on the card, so it gets the floor, not a
    // lighter grey chosen by eye.
    final tick = F.over.copyWith(color: p.ink3);

    final a = empty == null ? yAxis : null;
    var labels = const <String>[];
    var gutter = 0.0, lineH = 0.0;
    if (a != null) {
      lineH = _measure('0', tick, scaler, dir).height;
      // At 2× text a 120 pt plot fits three labels; a 60 pt one fits two. Thin
      // the LABELS rather than the axis — min and max are unchanged, so the
      // curve keeps the exact scale the caller pinned and the remaining
      // gridlines still sit on real values.
      final fits = (height / (lineH * 1.35)).floor();
      final n = a.ticks.clamp(2, fits < 2 ? 2 : fits);
      labels = [
        for (final v in AxisSpec(
          min: a.min,
          max: a.max,
          ticks: n,
          format: a.format,
        ).tickValues)
          a.format(v),
      ];
      for (final s in labels) {
        final w = _measure(s, tick, scaler, dir).width;
        if (w > gutter) gutter = w;
      }
    }
    final inset = a == null ? 0.0 : gutter + S.x2;

    return Semantics(
      container: true,
      // Keeps `child` as its own node. Without it a container merges every
      // descendant into itself, so an interactive child's label is swallowed
      // by the frame's sentence and the control is unreachable — the same
      // outcome `excludeSemantics` had, by a different route.
      explicitChildNodes: true,
      // NOT `excludeSemantics: true`. That suppressed the bare axis ticks and
      // the doubled header — which was the point — but it deletes EVERY
      // descendant semantics node, and `child` is a descendant. On the sleep
      // screen the child is the `Scrubber`, so the one interactive control in
      // the chart vanished from the accessibility tree entirely. The
      // decoration is excluded piece by piece below instead, and `child` is
      // left reachable.
      label: [
        title,
        AppLocalizations.of(c)?.supplementMeasuredIn(uiText(c, unit)) ??
            'measured in $unit',
        // A keyed chart is masked by its section: what the plot hides, the
        // summary does not read out.
        if (!(section != null && Shown.waiting(c, section!))) ...[
        ?_spoken(c),
        if (band != null && a != null)
          usualRangeText(
            AppLocalizations.of(c),
            presentationText(AppLocalizations.of(c), a.format(band!.lo)),
            presentationText(AppLocalizations.of(c), a.format(band!.hi)),
            '',
          ),
        if (xLabels.length > 1)
          AppLocalizations.of(
                c,
              )?.supplementChartFromTo(xLabels.first, xLabels.last) ??
              'from ${xLabels.first} to ${xLabels.last}',
        if (legend.isNotEmpty)
          AppLocalizations.of(c)?.supplementChartLegend(
                [for (final (l, _) in legend) l].join(', '),
              ) ??
              'Key: ${[for (final (l, _) in legend) l].join(', ')}',
        ?footnote,
        ],
      ].join('. '),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── header: what it is, and what it is measured in ──
          // Title and unit share a line until the text scale makes that a
          // choice between truncating the title and dropping the unit — at
          // which point the unit moves under it. Neither is ever dropped.
          if (header) ...[
            ExcludeSemantics(child: _header(c, p, scaler.scale(1) > 1.3)),
            const SizedBox(height: S.x3),
          ],

          Slow(section: section,
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // ── plot, or the honest absence of one ──
          if (empty != null)
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: height),
              child: Center(child: empty),
            )
          else
            SizedBox(
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (a != null) ...[
                    // Tick numbers, spoken already as part of the frame's sentence.
                    ExcludeSemantics(
                      child: SizedBox(
                        width: gutter,
                        child: Stack(
                          children: [
                            for (var i = 0; i < labels.length; i++)
                              Positioned(
                                left: 0,
                                right: 0,
                                // Centred on its gridline, then clamped inside the
                                // plot so the top and bottom labels are not half cut.
                                top:
                                    (i / (labels.length - 1) * height -
                                            lineH / 2)
                                        .clamp(
                                          0.0,
                                          (height - lineH).clamp(0.0, height,
                                                ),
                                        ),
                                child: Text(
                                  labels[i],
                                  style: tick,
                                  textAlign: TextAlign.right,
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: S.x2),
                  ],
                  Expanded(
                    child: Stack(
                      children: [
                        if (a != null)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _Gridlines(labels.length, p.line),
                            ),
                          ),
                        if (band != null && a != null)
                          Positioned.fill(
                            child: BandLayer(
                              band!,
                              a,
                              bandColor ?? p.wash(p.ink3),
                            ),
                          ),
                        Positioned.fill(child: child),
                        // Above the curve, because a fill would swallow it —
                        // and it never absorbs a pointer, so the scrub
                        // underneath still works.
                        if (xMarks.isNotEmpty)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _XMarks(xMarks, p.ink3),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

          // ── x axis ──
          if (empty == null && xLabels.isNotEmpty)
            ExcludeSemantics(
              child: Padding(
                padding:
                    xInsets + EdgeInsets.only(top: S.x1, left: inset),
                child: Row(
                  children: [
                    for (var i = 0; i < xLabels.length; i++)
                      Expanded(
                        child: Text(
                          xLabels[i],
                          style: xToday && i == xLabels.length - 1
                              ? tick.copyWith(
                                  color: p.ink, fontWeight: FontWeight.w700)
                              : tick,
                          textAlign: xSlots
                              ? TextAlign.center
                              : i == 0
                              ? TextAlign.start
                              : i == xLabels.length - 1
                              ? TextAlign.end
                              : TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            ),

          // ── legend ──
          // The band gets a visible key of its own; it is spoken once
          // already, in the frame's label above.
          if (legend.isNotEmpty || (band != null && a != null))
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: S.x3),
                child: Wrap(
                  spacing: S.x3,
                  runSpacing: S.x1,
                  children: [
                    for (final (label, colour) in legend)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colour,
                              // The swatch is the mark's real colour so the two match,
                              // and a pale mark still needs an edge to be findable.
                              border: Border.all(color: p.line, width: .5,
                                    ),
                            ),
                          ),
                          const SizedBox(width: S.x1),
                          // Flexible, because `Wrap` hands each item the frame's full
                          // width and no more: a key like "Breathing (br/min)" is wider
                          // than a 390 pt card at 2× text and overflowed the item
                          // rather than wrapping inside it.
                          Flexible(child: Text(label, style: tick)),
                        ],
                      ),
                    if (band != null && a != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 14,
                            height: 9,
                            decoration: BoxDecoration(
                              color: bandColor ?? p.wash(p.ink3),
                              borderRadius: R.rSm,
                              border: Border.all(color: p.line, width: .5,
                                    ),
                            ),
                          ),
                          const SizedBox(width: S.x1),
                          Flexible(
                            child: Text(
                              usualRangeText(
                                AppLocalizations.of(c),
                                presentationText(
                                    AppLocalizations.of(c), a.format(band!.lo),
                                      ),
                                presentationText(
                                    AppLocalizations.of(c), a.format(band!.hi),
                                      ),
                                '',
                              ),
                              style: tick,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),

          if (footnote != null)
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: S.x2),
                child: Text(footnote!, style: F.cap.copyWith(color: p.ink3),
                      ),
              ),
            ),
          ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The horizontal rules behind a plot, at the same fractions [ChartFrame]
/// prints its labels — one count, passed to both, so they cannot drift.
class _Gridlines extends CustomPainter implements GuideDecoration {
  final int n;
  final Color color;
  const _Gridlines(this.n, this.color);

  @override
  void paint(Canvas cv, Size s) {
    if (n < 2 || s.height <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var i = 0; i < n; i++) {
      // Inset half a stroke so the first and last rules are drawn, not clipped.
      final y = (i / (n - 1) * s.height).clamp(.5, s.height - .5);
      cv.drawLine(Offset(0, y), Offset(s.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _Gridlines o) => o.n != n || o.color != color;
}

/// A break in the x direction — where the days on one side were not produced
/// the same way as the days on the other. Dotted and hairline-thin: provenance
/// is worth seeing and is not worth alarming anybody about.
class _XMarks extends CustomPainter implements GuideDecoration {
  final List<double> at;
  final Color color;
  const _XMarks(this.at, this.color);

  @override
  void paint(Canvas cv, Size s) {
    if (s.width <= 0 || s.height <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (final f in at) {
      final x = (f.clamp(0.0, 1.0) * s.width).clamp(.5, s.width - .5);
      for (var y = 0.0; y < s.height; y += 6) {
        final end = y + 3 > s.height ? s.height : y + 3;
        cv.drawLine(Offset(x, y), Offset(x, end), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _XMarks o) => o.color != color || o.at != at;
}

/// The body of an empty [ChartFrame]. Says what is missing in words.
///
/// This is not a replacement for [StatusCard] — a metric that has no value
/// still renders one, with its why and its fix. This is the smaller case: the
/// number exists, the SERIES behind the picture does not.
class NoData extends StatelessWidget {
  final String? message;
  const NoData({super.key, this.message});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.chartLine, size: 15, color: p.ink3),
        const SizedBox(width: S.x2),
        Flexible(
          child: Text(
            message ?? AppLocalizations.of(c)?.chartNoDataYet ?? 'No data yet',
            style: F.cap.copyWith(color: p.ink3),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

/// The pushed-screen header. Back → title → one optional action.
class NavBar extends StatelessWidget {
  final String title;
  final String sub;
  final Widget? trailing;
  final VoidCallback? onBack;

  /// Width of the trailing slot. Only [ActivitySummary] widens it, to fit a
  /// share icon beside an edit-type one — every other caller keeps the
  /// one-icon default.
  final double trailingWidth;

  const NavBar(
    this.title, {
    super.key,
    this.sub = '',
    this.trailing,
    this.onBack,
    this.trailingWidth = S.tap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        children: [
          // As wide as the other end, so the title stays in the middle.
          SizedBox(
            width: math.max(S.tap, trailingWidth),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Pressable(
                onTap: onBack ?? () => Navigator.maybePop(c),
                semanticLabel:
                    AppLocalizations.of(c)?.supplementNavBack ?? 'Back',
                child: onApple(c)
                    ? const RoundMark(LucideIcons.chevronLeft600)
                    : Icon(LucideIcons.arrowLeft, size: 24, color: p.ink),
              ),
            ),
          ),
          Expanded(
            child: Padding(
              // Room under a title that outgrows the bar at large text.
              padding: const EdgeInsets.symmetric(vertical: S.x1),
              child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  style: F.head.copyWith(color: p.ink),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    style: F.over.copyWith(color: p.ink3),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            )),
          ),
          SizedBox(
            width: trailingWidth,
            child: Align(alignment: Alignment.centerRight, child: trailing),
          ),
        ],
      ),
    );
  }
}
