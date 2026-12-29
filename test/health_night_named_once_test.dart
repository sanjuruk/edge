// Health on a day without its own night shows the last stored one. It names
// that night once, above the rows, and not again on every row.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/screens/health_screen.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart' show prettyDay;
import 'package:openstrap_edge/ui2/ui2.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
  });

  Future<void> pump(WidgetTester t, String night, String day) async {
    final app = AppState.forTesting();
    addTearDown(app.dispose);
    t.view.physicalSize = const Size(400 * 3, 4000 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: ChangeNotifierProvider<AppState>.value(
        value: app,
        child: Scaffold(
          body: HealthScreen(
            data: HealthData(today: {
              'sleep': {'duration_min': 420},
              'status': {
                'showing_prior_overnight': true,
                'overnight_day': night,
              },
            }),
            vitals: VitalsData(
              day: day,
              wear: const {'worn_min': 600, 'coverage_pct': 90},
              timeline: const {
                'highs': {
                  'low_hr': {'v': 50},
                  'peak_hr': {'v': 97},
                },
              },
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 10; i++) {
      await t.pump();
    }
  }

  final now = DateTime.now();
  final night = dayLabelOf(DateTime(now.year, now.month, now.day - 2));

  testWidgets('an older night is named once', (t) async {
    await pump(t, night, night);
    expect(find.textContaining(prettyDay(night)), findsOneWidget);
    expect(find.text('90% of the day'), findsOneWidget);
  });

  testWidgets('rows from another day than the night still name theirs',
      (t) async {
    final other = dayLabelOf(DateTime(now.year, now.month, now.day - 1));
    await pump(t, night, other);
    expect(find.textContaining(prettyDay(night)), findsOneWidget);
    expect(find.textContaining(prettyDay(other)), findsWidgets);
  });
}
