import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';

// English was the only language that called a meal an "eating occasion".
void main() {
  test('the food pages say meal', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final said = [
      en.logFoodTitle,
      en.nutritionLogOccasionFix,
      en.nutritionOccasionsSection,
      en.nutritionFloorBody(1, 3),
      en.nutritionAddNumbersFix,
      en.nutritionDayCountsRule,
      en.nutritionFloorAverageBody('protein'),
      en.nutritionDayCountsRuleFull(7),
      en.nutritionOccasionsUnit(2),
      en.nutritionOccasionsCount(1),
      en.nutritionEveryDayNoFigure('PROTEIN'),
    ];
    for (final s in said) {
      expect(s.toLowerCase(), isNot(contains('occasion')));
    }
  });
}
