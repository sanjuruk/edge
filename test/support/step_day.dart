import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/metric_detail.dart' show DayNav;

/// Goes to the stored day before the one on screen, or with [by] -1 to the one
/// after it. The calendar itself is tested in day_calendar_test.dart.
void stepDay(WidgetTester t, [int by = 1]) {
  final nav = t.widget<DayNav>(find.byType(DayNav));
  nav.onDay(nav.days[nav.days.indexOf(nav.day!) + by]);
}
