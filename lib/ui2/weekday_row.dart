import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'screens/home_screen.dart' show weekdayShortName;
import 'ui2.dart';

/// Seven round weekday buttons on one row, as in a phone's own alarm. Days are
/// `DateTime.weekday` values, 1 = Monday.
class WeekdayRow extends StatelessWidget {
  final Set<int> picked;
  final ValueChanged<int> onTap;

  const WeekdayRow(
      {super.key,
      required this.picked,
      required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final names = [for (var d = 1; d <= 7; d++) weekdayShortName(d, l)];
    // Chinese names all start with the same character; the last tells them
    // apart.
    final sameStart = {for (final n in names) n.characters.first}.length == 1;
    return Row(children: [
      for (var d = 1; d <= 7; d++)
        Expanded(
          child: Center(
            child: Semantics(
              selected: picked.contains(d),
              child: Pressable(
                semanticLabel: names[d - 1],
                onTap: () {
                  tick();
                  onTap(d);
                },
                child: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: p.choice(picked.contains(d)),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    // The button already says the whole name.
                    child: ExcludeSemantics(
                        child: Text(
                      sameStart
                          ? names[d - 1].characters.last
                          : names[d - 1].characters.first,
                      style: F.chip
                          .copyWith(color: p.choiceInk(picked.contains(d))),
                    )),
                  ),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}
