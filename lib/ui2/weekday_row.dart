import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'screens/home_screen.dart' show weekdayShortName;
import 'ui2.dart';

/// Seven round weekday buttons on one row, as in a phone's own alarm. Days are
/// `DateTime.weekday` values, 1 = Monday.
class WeekdayRow extends StatelessWidget {
  final Set<int> picked;
  final Color color;
  final ValueChanged<int> onTap;

  const WeekdayRow(
      {super.key,
      required this.picked,
      required this.color,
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
                onTap: () => onTap(d),
                child: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: picked.contains(d)
                        ? p.glass(color).fill[1]
                        : p.card2,
                    border: Border.all(
                        color: picked.contains(d)
                            ? p.glass(color).rim
                            : p.card2),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    // The button already says the whole name.
                    child: ExcludeSemantics(
                        child: Text(
                      sameStart
                          ? names[d - 1].characters.last
                          : names[d - 1].characters.first,
                      style: F.cap.copyWith(
                        color: picked.contains(d)
                            ? p.glass(color).ink
                            : p.ink2,
                        fontWeight: FontWeight.w600,
                      ),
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
