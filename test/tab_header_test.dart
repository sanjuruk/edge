// One header on all four tabs: the coach and the profile stay put when the tab
// changes, and a sync starting or ending moves nothing under it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

import 'support/guide_r2_scenes.dart' show r2OpenDb;
import 'support/live_guide_harness.dart';
import 'support/loading_tabs_repo.dart';

class _BusyApp extends LoadingTabsApp {
  bool _syncing = false;
  @override
  bool get isPaired => true;
  @override
  bool get syncingNow => _syncing;
  void set(bool v) {
    _syncing = v;
    notifyListeners();
  }
}

void main() {
  setUpAll(() => r2OpenDb('tab_header_test.db'));

  testWidgets('the profile button has one place on all four tabs', (t) async {
    tolerateKnownNextOverflows();
    final app = await pumpLiveGuideApp(t);
    await settleLiveGuide(t);
    final button = find.byType(ProfileButton).hitTestable();
    final home = t.getRect(button);
    for (final tab in ['Sleep', 'Activity', 'Health']) {
      await t.tap(find.text(tab).last);
      await settleLiveGuide(t);
      expect(t.getRect(button), home, reason: tab);
    }
    app.dispose();
  });

  testWidgets('a sync says so in the header and moves nothing', (t) async {
    final app = _BusyApp();
    await mountLoadingTab(t, LoadingTabsRepo(), const HomeScreen(hour: 9),
        providedApp: app);
    final rings = find.byKey(const ValueKey('home-rings'));
    final before = t.getRect(rings);
    app.set(true);
    await t.pump();
    expect(find.text('Syncing with your band'), findsOneWidget);
    expect(t.getRect(rings), before);
    app.set(false);
    await t.pump();
    expect(find.text('Syncing with your band'), findsNothing);
    expect(t.getRect(rings), before);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('large text keeps the whole name and the buttons', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(3.1)),
        child: Scaffold(
          body: Builder(
            builder: (c) => const TabHeader('Monday, 28 December',
                actions: SizedBox(width: 160, height: 44)),
          ),
        ),
      ),
    ));
    expect(t.takeException(), isNull);
    final text = t.widget<Text>(find.text('Monday, 28 December'));
    expect(text.maxLines, isNull);
  });
}
