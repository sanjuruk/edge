// The three-tab shell.
//
// Today · Activity · Health. Sleep is a ring on Today, and opens from it.
// Stable: the contents personalise, the mental map does not. The bar has no
// color of its own: color belongs to the data. On iOS 26 and later it is the
// system's glass bar with the page scrolling under it, elsewhere a solid one. Profile is not a tab; every tab's header carries the avatar into it.
//
// There is no fourth tab, and the type system is what says so — [ShellDomain]
// is a closed enum and [AppShell] takes a builder keyed by it, so "just add a
// tab for X" is a change to this file with a reviewer attached, not something
// a screen can do on its own. Anything that feels like another destination is
// a section or a pushed screen inside the domain that owns it.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../l10n/app_localizations.dart';
import 'glass_bar.dart';
import 'grammar.dart';
import 'skeleton/async_section.dart' show QuietOpening;
import 'theme.dart';

/// The three primary destinations, in bar order.
enum ShellDomain {
  today('Today', LucideIcons.house, 'house'),
  activity('Activity', LucideIcons.dumbbell, 'dumbbell'),
  health('Health', LucideIcons.heart, 'heart');

  const ShellDomain(this.label, this.icon, this.symbol);

  final String label;
  final IconData icon;

  /// The same picture from the system's own set, for the glass bar.
  final String symbol;

  /// [label] in the user's language. Own keys rather than the screen titles,
  /// so two tabs can never end up with the same translated word.
  String title(BuildContext c) {
    final l = AppLocalizations.of(c);
    return switch (this) {
          ShellDomain.today => l?.tabToday,
          ShellDomain.activity => l?.tabActivity,
          ShellDomain.health => l?.tabHealth,
        } ??
        label;
  }
}

class AppShell extends StatefulWidget {
  /// Builds the body of one domain. Called lazily — a tab is not built until
  /// it is first selected, then kept alive by the [IndexedStack].
  final Widget Function(BuildContext context, ShellDomain domain) builder;

  final ShellDomain initial;

  /// Notified on every tab change, including a re-tap of the current tab
  /// (which domains conventionally use to scroll to top) and a return via Back.
  final void Function(ShellDomain domain)? onSelect;

  /// Pinned between the domain and the tab bar, above every tab. This is not
  /// a general slot — it exists for state that is RUNNING and is not on
  /// screen, which today means a minimised workout. A domain's own content
  /// belongs inside the domain.
  final Widget? banner;

  /// External selection control. When provided, the shell follows changes to
  /// it and switches tabs WITHOUT being recreated, so a programmatic jump
  /// (a notification deep link) keeps every visited tab's state — scroll
  /// position included — alive in the [IndexedStack].
  final ValueNotifier<ShellDomain>? selection;

  /// Tabs with something waiting for an answer: a dot, and the words a screen
  /// reader says for it.
  final Map<ShellDomain, String> waiting;

  /// Draw the system's glass bar over the page ([GlassBar.available]). Off for
  /// a guide, whose dimming and highlight the system's bar cannot take part in.
  final bool glass;

  /// The coach's round button beside the tabs, given the tab on screen. It
  /// opens a page over the shell and is not a tab. Null for none.
  final ({String label, void Function(ShellDomain from) onTap})? ask;

  const AppShell({
    super.key,
    required this.builder,
    this.initial = ShellDomain.today,
    this.onSelect,
    this.banner,
    this.selection,
    this.waiting = const {},
    this.glass = false,
    this.ask,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late ShellDomain _current = widget.initial;
  late final Set<ShellDomain> _built = {widget.initial};
  // Tabs are kept alive, not pushed onto the Navigator. Keep their history
  // here so Android Back can return to the previous tab. A restored tab or
  // cold-launch deep link has Today as its way back into the app.
  late final List<ShellDomain> _history = [
    if (widget.initial != ShellDomain.today) ShellDomain.today,
  ];

  final _chosenDay = ValueNotifier<String?>(null);

  /// The tabs that have a step of their own to take back. See [TabBack].
  final _within = <ShellDomain, VoidCallback>{};

  void _setWithin(ShellDomain d, VoidCallback back, bool on) {
    if (!mounted || (_within[d] == back) == on) return;
    setState(() => on ? _within[d] = back : _within.remove(d));
  }

  /// One per tab: they are all alive at once, and the route's own controller
  /// would move every one of them.
  late final Map<ShellDomain, ScrollController> _scroll = {
    for (final d in ShellDomain.values) d: ScrollController(),
  };

  @override
  void initState() {
    super.initState();
    widget.selection?.addListener(_followSelection);
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selection != oldWidget.selection) {
      oldWidget.selection?.removeListener(_followSelection);
      widget.selection?.addListener(_followSelection);
      // Reconcile with the new notifier's current value. didUpdateWidget
      // runs during the build phase, so the onSelect callback is deferred
      // to after the frame — it may setState on the parent.
      final s = widget.selection;
      if (s != null && s.value != _current) {
        final d = s.value;
        _select(d, notify: false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          // Discard the callback if the shell was unmounted, the notifier
          // was swapped, or the selection moved on since scheduling —
          // reporting the stale domain would write it back via onSelect.
          if (mounted && widget.selection == s && s.value == d) {
            widget.onSelect?.call(d);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    widget.selection?.removeListener(_followSelection);
    _chosenDay.dispose();
    for (final s in _scroll.values) {
      s.dispose();
    }
    super.dispose();
  }

  void _followSelection() {
    final s = widget.selection;
    if (s == null) return;
    if (s.value != _current) _select(s.value);
  }

  void _select(ShellDomain d, {bool notify = true}) {
    setState(() {
      // Each tab at most once, most recent last, so switching back and forth
      // between two tabs does not add a Back press per switch. Today stays in
      // as the way back into the app even while it is the tab on screen.
      if (d != _current) {
        _history.remove(_current);
        // Leaving Today puts it back at the bottom, never on top: it is the
        // last stop before Back leaves the app.
        if (_current == ShellDomain.today) {
          _history.insert(0, _current);
        } else {
          _history.add(_current);
        }
        if (d != ShellDomain.today) _history.remove(d);
      }
      _current = d;
      _built.add(d);
    });
    if (notify) widget.onSelect?.call(d);
  }

  void _tap(ShellDomain d) {
    if (d != _current) {
      tick();
    } else {
      _toTop(d);
    }
    _select(d);
  }

  /// A tap on the tab already on screen goes back to its top, as both systems'
  /// own apps do.
  void _toTop(ShellDomain d) {
    final s = _scroll[d]!;
    for (final at in s.positions) {
      if (at.pixels <= at.minScrollExtent) continue;
      if (Motion.enabled(context)) {
        at.animateTo(at.minScrollExtent,
            duration: Motion.toTop, curve: Curves.easeOutCubic);
      } else {
        at.jumpTo(at.minScrollExtent);
      }
    }
  }

  void _back() {
    if (_within[_current] case final back?) return back();
    if (_history.isEmpty) return;
    setState(() {
      _current = _history.removeLast();
      _built.add(_current);
    });
    widget.onSelect?.call(_current);
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    Widget page(ShellDomain d) => Builder(builder: (c) => widget.builder(c, d));
    final ask = switch (widget.ask) {
      null => null,
      final a => (
          label: a.label,
          onTap: () {
            tick();
            a.onTap(_current);
          }
        ),
    };
    return PopScope<Object?>(
      canPop: _history.isEmpty && _within[_current] == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      // Also above the Scaffold, which is what answers a tap on the iPhone's
      // status bar: the tab on screen goes to its top, not the hidden ones.
      child: ChosenDay(_chosenDay, child: PrimaryScrollController(
        controller: _scroll[_current]!,
        child: Scaffold(
        backgroundColor: p.bg,
        // The glass needs the page under it. The body's bottom padding is then
        // the bar's height, which [tabPad] adds to each tab's list.
        extendBody: widget.glass,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: IndexedStack(
                  index: _current.index,
                  children: [
                    // An unvisited tab is an empty box, not a built screen — the
                    // old shell built all forty screens' worth of state on launch.
                    for (final d in ShellDomain.values)
                      if (_built.contains(d))
                        PrimaryScrollController(
                          controller: _scroll[d]!,
                          // Every platform, not only the phones' default set.
                          automaticallyInheritForPlatforms:
                              TargetPlatform.values.toSet(),
                          child: _TabBackHost(
                            (back, on) => _setWithin(d, back, on),
                            // The launch tab keeps its own placeholders: nothing
                            // is on screen before it. Another tab opens quietly.
                            child: d == ShellDomain.values.first
                                ? page(d)
                                : QuietOpening(child: page(d)),
                          ),
                        )
                      else
                        const SizedBox.shrink(),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.banner case final banner?)
            widget.glass
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x2),
                    // Floating over the page, so it needs an edge of its own.
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            borderRadius: R.rXl, boxShadow: p.el(5)),
                        child: ClipRRect(borderRadius: R.rXl, child: banner)))
                : banner,
          if (widget.glass)
            GlassTabBar(
              tabs: [
                for (final d in ShellDomain.values)
                  GlassTab(d.symbol, d.title(c), waiting: widget.waiting[d]),
              ],
              selected: _current.index,
              onTap: (i) => _tap(ShellDomain.values[i]),
              ask: ask,
            )
          else
            _TabBar(
                current: _current,
                onTap: _tap,
                waiting: widget.waiting,
                ask: ask),
        ]),
      ))),
    );
  }
}

/// The day picked in the header, one for every tab that has the calendar: null
/// is today, whatever the date. It lives as long as the shell, so the app
/// always opens on today.
class ChosenDay extends InheritedWidget {
  final ValueNotifier<String?> day;
  const ChosenDay(this.day, {super.key, required super.child});

  /// Null outside the shell, where a screen keeps its day to itself.
  static ValueNotifier<String?>? of(BuildContext c) =>
      c.getInheritedWidgetOfExactType<ChosenDay>()?.day;

  @override
  bool updateShouldNotify(ChosenDay old) => false;
}

class _TabBackHost extends InheritedWidget {
  final void Function(VoidCallback back, bool on) set;
  const _TabBackHost(this.set, {required super.child});

  // The shell's own closure: a new one does the same.
  @override
  bool updateShouldNotify(_TabBackHost old) => false;
}

/// What the system's Back does on this tab before it leaves the tab, such as a
/// past day going back to today. Null for nothing. Not a [PopScope]: every tab
/// is alive in one route, and the hidden ones would answer too.
class TabBack extends StatefulWidget {
  final VoidCallback? onBack;
  final Widget child;
  const TabBack({super.key, required this.onBack, required this.child});

  @override
  State<TabBack> createState() => _TabBackState();
}

class _TabBackState extends State<TabBack> {
  _TabBackHost? _host;

  void _back() => widget.onBack?.call();

  /// After the frame: the shell above is being built during this one.
  void _tell(bool on) {
    final host = _host;
    if (host == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => host.set(_back, on));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _host = context.dependOnInheritedWidgetOfExactType<_TabBackHost>();
    if (widget.onBack != null) _tell(true);
  }

  @override
  void didUpdateWidget(TabBack old) {
    super.didUpdateWidget(old);
    if ((old.onBack == null) != (widget.onBack == null)) {
      _tell(widget.onBack != null);
    }
  }

  @override
  void dispose() {
    if (widget.onBack != null) _tell(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _TabBar extends StatelessWidget {
  final ShellDomain current;
  final ValueChanged<ShellDomain> onTap;

  final Map<ShellDomain, String> waiting;
  final ShellAsk? ask;

  const _TabBar(
      {required this.current,
      required this.onTap,
      required this.waiting,
      this.ask});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: SafeArea(
        top: false,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final d in ShellDomain.values)
                Expanded(
                  child: _Tab(
                    domain: d,
                    on: d == current,
                    waiting: waiting[d],
                    onTap: () => onTap(d),
                  ),
                ),
              if (ask case final ask?)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                      start: S.x1, end: S.x4),
                  child: Center(
                    child: Pressable(
                      onTap: ask.onTap,
                      semanticLabel: ask.label,
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                            color: p.card2, shape: BoxShape.circle),
                        child: Icon(LucideIcons.sparkle,
                            size: 22, color: p.on(C.purple)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final ShellDomain domain;
  final bool on;
  final String? waiting;
  final VoidCallback onTap;

  const _Tab(
      {required this.domain, required this.on, this.waiting, required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = on ? p.ink : p.ink3;
    final label = domain.title(c);
    return Semantics(
      selected: on,
      child: Pressable(
        onTap: onTap,
        semanticLabel: waiting == null ? label : '$label, $waiting',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
            AnimatedContainer(
              duration: motion(c, Motion.base),
              padding: EdgeInsets.symmetric(
                horizontal: on ? S.x3 : 0,
                vertical: S.x1,
              ),
              decoration: BoxDecoration(
                color: on ? p.card2 : const Color(0x00000000),
                borderRadius: R.rPill,
              ),
              child: Stack(clipBehavior: Clip.none, children: [
                Icon(domain.icon, size: 20, color: ink),
                if (waiting != null)
                  const PositionedDirectional(
                      top: -2, end: -5, child: ReviewDot()),
              ]),
            ),
              const SizedBox(height: 3),
              // A third of the bar is all a name has: at the largest text
              // sizes it shrinks to fit rather than breaking mid-word.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: F.over.copyWith(
                    color: ink,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
