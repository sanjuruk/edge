import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';

// gen-l10n does not expand `#` inside a plural, so a `#` would print literally.
void main() {
  for (final loc in AppLocalizations.supportedLocales) {
    test('${loc.languageCode}: plural strings print the number', () async {
      final l = await AppLocalizations.delegate.load(Locale(loc.languageCode));
      for (final n in [0, 1, 2, 5, 21]) {
        final next = l.awardsNextIn('Fire', n);
        expect(next.contains('#'), isFalse, reason: next);
        expect(next.contains('$n'), isTrue, reason: '$loc $n -> $next');
        for (final count in [l.awardsThisWeek(n), l.welcomeWorkoutsCount(n)]) {
          expect(count.contains('#'), isFalse, reason: count);
          expect(count.contains('$n'), isTrue, reason: '$loc $n -> $count');
        }
      }
      expect(l.awardsUnit(2).isNotEmpty, isTrue);
      expect(l.streakTierPhoenix.isNotEmpty, isTrue);
    });
  }
}
