// The illness watch as a card that can be slid away. Today and Health both show
// it, so what was dismissed is kept once, here, for both.

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import '../../l10n/app_localizations.dart';
import '../../state/prefs.dart';
import '../ui2.dart';

/// The entry of the watch on screen: its [state], the [night] it is about, and
/// [since], the first night of the run that night belongs to.
class BodyWatch {
  final String? state, night, since;
  const BodyWatch({this.state, this.night, this.since});

  /// Off the cross-day bundle's `illness` entry.
  BodyWatch.of(Object? raw)
      : state = raw is Map ? raw['state']?.toString() : null,
        night = raw is Map ? raw['date']?.toString() : null,
        since = raw is Map ? raw['since']?.toString() : null;

  /// The `night|state` dismissed in this run of the app. Held here too: both
  /// tabs must lose the card at once, also where nothing can be stored.
  static final dismissal = ValueNotifier<String?>(null);

  /// Whether it stays away after it was slid off. It returns for a new run, or
  /// when the same run turns red; another raised night of the same run does not
  /// bring it back.
  bool get dismissed {
    final [at, ...rest] =
        (dismissal.value ?? Prefs.getString(Prefs.watchDismissed, ''))
            .split('|');
    if (at.isEmpty) return false;
    final since = this.since;
    if (since != null && since.compareTo(at) > 0) return false;
    return state != 'red' || rest.firstOrNull == 'red';
  }

  void dismiss() {
    tick();
    final said = '$night|$state';
    Prefs.setString(Prefs.watchDismissed, said);
    dismissal.value = said;
  }
}

/// [card], gone from every tab after a slide to either side. The observations
/// list keeps the record.
class SlideAway extends StatelessWidget {
  final BodyWatch watch;
  final Widget card;

  /// Something else takes the card's place. The gap is then left to the page,
  /// which moves once to the new height instead of closing and opening again.
  final bool replaced;
  const SlideAway(this.watch, this.card, {super.key, this.replaced = false});

  @override
  Widget build(BuildContext c) =>
      // A slide is out of reach for a screen reader, so it is an action there.
      MergeSemantics(
        child: Semantics(
          customSemanticsActions: {
            CustomSemanticsAction(
                label: AppLocalizations.of(c)?.roughNightDismiss ??
                    'Dismiss'): watch.dismiss,
          },
          child: Dismissible(
            key: ValueKey('watch-${watch.night}-${watch.state}'),
            movementDuration: motion(c, Motion.base),
            resizeDuration: replaced ? null : motion(c, Motion.slow),
            onDismissed: (_) => watch.dismiss(),
            child: card,
          ),
        ),
      );
}
